import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Diagnostic checks for Windows runtime issues (Defender Controlled Folder
/// Access, quarantine removing engine files, admin elevation changing AppData,
/// unreadable database/identity keys). Never reads or logs key contents or OS
/// usernames.
abstract final class WindowsEnvironmentCheck {
  static Future<List<String>> run() async {
    if (!Platform.isWindows) return const [];

    return runWithProbes(
      isAdmin: _isUserAnAdmin,
      supportDir: () async => (await getApplicationSupportDirectory()).path,
      downloadsDir: () async => (await getDownloadsDirectory())?.path,
      homeDir: () => Platform.environment['USERPROFILE'],
      exeDir: () => File(Platform.resolvedExecutable).parent.path,
      probeWritable: _probeWritable,
      statFile: _statFile,
    );
  }

  @visibleForTesting
  static Future<List<String>> runWithProbes({
    required bool Function() isAdmin,
    required Future<String?> Function() supportDir,
    required Future<String?> Function() downloadsDir,
    required String? Function() homeDir,
    required String Function() exeDir,
    required Future<String> Function(String dir) probeWritable,
    required Future<String> Function(String path) statFile,
  }) async {
    final issues = <String>[];
    final lines = <String>[];

    bool? admin;
    try {
      admin = isAdmin();
    } on Object {
      admin = null;
    }
    lines.add('Admin: ${admin == null ? '?' : (admin ? 'yes' : 'no')}');
    if (admin == true) {
      issues.add('running elevated (AppData/DPAPI may differ from normal user)');
    }

    Future<void> checkDir(String label, Future<String?> Function() getter) async {
      String? dir;
      try {
        dir = await getter();
      } on Object catch (e) {
        final msg = 'error: ${e.runtimeType}';
        lines.add('$label writable: $msg');
        issues.add('$label unavailable ($msg)');
        return;
      }
      if (dir == null || dir.isEmpty) {
        lines.add('$label writable: missing');
        issues.add('$label missing');
        return;
      }
      final status = await probeWritable(dir);
      lines.add('$label writable: $status');
      if (status != 'ok') {
        issues.add('$label not writable ($status)');
      }
    }

    String? support;
    try {
      support = await supportDir();
    } on Object {
      support = null;
    }
    await checkDir('App data', () async => support);
    await checkDir('Downloads', downloadsDir);
    await checkDir('Home', () async => homeDir());

    final binaryDir = exeDir();
    for (final fileName in const ['trusttunnel_client.exe', 'wintun.dll']) {
      final status = await statFile(p.join(binaryDir, fileName));
      lines.add('$fileName: $status');
      if (status == 'missing' || status.startsWith('error:')) {
        issues.add('$fileName $status');
      }
    }

    if (support != null && support.isNotEmpty) {
      for (final fileName in const ['vpn_oss_db.sqlite', 'vpn_oss_db.sqlite.key', 'device_identity']) {
        final status = await statFile(p.join(support, fileName));
        lines.add('$fileName: $status');
        if (status == 'missing' || status.startsWith('error:')) {
          issues.add('$fileName $status');
        }
      }
    }

    if (issues.isEmpty) {
      lines.add('ENV OK');
    } else {
      lines.add('ENV ISSUES: ${issues.join('; ')}');
    }

    return lines;
  }

  static bool _isUserAnAdmin() {
    final shell32 = DynamicLibrary.open('shell32.dll');
    final fn = shell32.lookupFunction<Int32 Function(), int Function()>('IsUserAnAdmin');
    return fn() != 0;
  }

  static Future<String> _probeWritable(String dirPath) async {
    final dir = Directory(dirPath);
    if (!await dir.exists()) return 'missing';
    final probe = File(p.join(dirPath, '.cattunnel-write-probe-${DateTime.now().microsecondsSinceEpoch}'));
    try {
      await probe.writeAsString('ok', flush: true);
      await probe.delete();
      return 'ok';
    } on FileSystemException catch (e) {
      return 'error: ${e.message}';
    } on Object catch (e) {
      return 'error: ${e.runtimeType}';
    }
  }

  static Future<String> _statFile(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return 'missing';
      final size = await file.length();
      if (size >= 1024) {
        return 'ok (${(size / 1024).round()} KB)';
      }
      return 'ok ($size B)';
    } on FileSystemException catch (e) {
      return 'error: ${e.message}';
    } on Object catch (e) {
      return 'error: ${e.runtimeType}';
    }
  }
}
