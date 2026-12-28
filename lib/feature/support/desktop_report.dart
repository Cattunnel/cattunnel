import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// OS boundaries are injectable so tests never touch user files or clipboard.
class DesktopReport {
  DesktopReport({
    Future<String?> Function()? downloads,
    String? Function()? home,
    String? Function()? temp,
    Future<bool> Function(String)? exists,
    Future<void> Function(String, String)? write,
    Future<void> Function(String)? copy,
  }) : _downloads = downloads ?? (() async => (await getDownloadsDirectory())?.path),
       _home = home ?? (() => Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME']),
       _temp = temp ?? (() => Directory.systemTemp.path),
       _exists = exists ?? ((path) => Directory(path).exists()),
       _write =
           write ??
           ((path, text) async {
             await File(path).writeAsString(text, flush: true);
           }),
       _copy = copy ?? ((text) => Clipboard.setData(ClipboardData(text: text)));

  final Future<String?> Function() _downloads;
  final String? Function() _home;
  final String? Function() _temp;
  final Future<bool> Function(String) _exists;
  final Future<void> Function(String, String) _write;
  final Future<void> Function(String) _copy;

  Future<String> save(String text, {DateTime? now}) async {
    final candidates = <String>[];
    try {
      final downloads = await _downloads();
      if (downloads != null && downloads.isNotEmpty) candidates.add(downloads);
    } on Object {
      // Some desktop providers do not implement Downloads.
    }
    final home = _home();
    if (home != null && home.isNotEmpty) candidates.add(home);
    final temp = _temp();
    if (temp != null && temp.isNotEmpty) candidates.add(temp);

    final stamp = (now ?? DateTime.now()).toIso8601String().replaceAll(':', '-');
    Object? lastError;
    String? savedPath;
    for (final directory in candidates.toSet()) {
      if (!await _exists(directory)) continue;
      final path = '$directory${Platform.pathSeparator}cattunnel-report-$stamp.txt';
      try {
        await _write(path, text);
        savedPath = path;
        break;
      } on Object catch (e) {
        // Controlled Folder Access or permissions may block Downloads/Home;
        // try the next writable directory before giving up.
        lastError = e;
      }
    }
    if (savedPath == null) {
      if (lastError != null) throw lastError;
      throw StateError('No report directory');
    }
    await _copy(text);
    return savedPath;
  }

  static Future<void> openFolder(String path) async {
    final folder = File(path).parent.path;
    if (Platform.isWindows) {
      // explorer.exe exits with 1 even when the folder opened, so its code says nothing.
      await Process.start('explorer.exe', [folder], mode: ProcessStartMode.detached);
      return;
    }
    final result = await Process.run('xdg-open', [folder]);
    if (result.exitCode != 0) throw StateError('Folder opener failed');
  }
}
