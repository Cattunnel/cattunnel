import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/feature/support/desktop_report.dart';
import 'package:trusttunnel/feature/support/windows_environment_check.dart';

void main() {
  test('DesktopReport falls back to home/temp when Downloads write fails (e.g. Controlled Folder Access)', () async {
    final written = <String, String>{};
    String? copied;
    final report = DesktopReport(
      downloads: () async => r'C:\Users\Test\Downloads',
      home: () => r'C:\Users\Test',
      temp: () => r'C:\Temp',
      exists: (_) async => true,
      write: (path, text) async {
        if (path.contains('Downloads')) {
          throw const FileSystemException('Access is denied');
        }
        written[path] = text;
      },
      copy: (text) async => copied = text,
    );

    final path = await report.save('hello', now: DateTime(2026, 12, 18, 12));
    expect(path, contains(r'C:\Users\Test'));
    expect(path, isNot(contains('Downloads')));
    expect(written[path], 'hello');
    expect(copied, 'hello');
  });

  test('DesktopReport falls back to temp when both Downloads and home fail', () async {
    final written = <String, String>{};
    final report = DesktopReport(
      downloads: () async => r'C:\Users\Test\Downloads',
      home: () => r'C:\Users\Test',
      temp: () => r'C:\Temp',
      exists: (_) async => true,
      write: (path, text) async {
        if (!path.startsWith(r'C:\Temp')) {
          throw const FileSystemException('Access is denied');
        }
        written[path] = text;
      },
      copy: (_) async {},
    );

    final path = await report.save('fallback', now: DateTime(2026, 12, 18, 12));
    expect(path, startsWith(r'C:\Temp'));
    expect(written[path], 'fallback');
  });

  test('WindowsEnvironmentCheck reports elevation, blocked dirs, missing engine binary and missing key without leaking secrets', () async {
    final result = await WindowsEnvironmentCheck.runWithProbes(
      isAdmin: () => true,
      supportDir: () async => r'C:\Users\alice\AppData\Roaming\CatTunnel',
      downloadsDir: () async => r'C:\Users\alice\Downloads',
      homeDir: () => r'C:\Users\alice',
      exeDir: () => r'C:\Program Files\CatTunnel',
      probeWritable: (dir) async => dir.contains('AppData') ? 'error: Access is denied' : 'ok',
      statFile: (path) async {
        if (path.endsWith('trusttunnel_client.exe')) return 'missing';
        if (path.endsWith('wintun.dll')) return 'ok (420 KB)';
        if (path.endsWith('vpn_oss_db.sqlite')) return 'ok (64 KB)';
        if (path.endsWith('vpn_oss_db.sqlite.key')) return 'missing';
        if (path.endsWith('device_identity')) return 'ok (210 B)';
        return 'missing';
      },
    );

    final text = result.join('\n');
    expect(text, contains('Admin: yes'));
    expect(text, contains('App data writable: error: Access is denied'));
    expect(text, contains('Downloads writable: ok'));
    expect(text, contains('trusttunnel_client.exe: missing'));
    expect(text, contains('vpn_oss_db.sqlite.key: missing'));
    expect(text, contains('ENV ISSUES:'));
    // Must not leak OS username in paths.
    expect(text, isNot(contains('alice')));
  });

  test('WindowsEnvironmentCheck reports ENV OK when all probes pass', () async {
    final result = await WindowsEnvironmentCheck.runWithProbes(
      isAdmin: () => false,
      supportDir: () async => r'C:\Users\bob\AppData\Roaming\CatTunnel',
      downloadsDir: () async => r'C:\Users\bob\Downloads',
      homeDir: () => r'C:\Users\bob',
      exeDir: () => r'C:\Program Files\CatTunnel',
      probeWritable: (_) async => 'ok',
      statFile: (_) async => 'ok (10 KB)',
    );

    final text = result.join('\n');
    expect(text, contains('Admin: no'));
    expect(text, contains('ENV OK'));
    expect(text, isNot(contains('ENV ISSUES:')));
  });

  test('DesktopReport does not write duplicate fallback file when clipboard copy fails', () async {
    final writtenPaths = <String>[];
    final report = DesktopReport(
      downloads: () async => r'C:\Users\Test\Downloads',
      home: () => r'C:\Users\Test',
      temp: () => r'C:\Temp',
      exists: (_) async => true,
      write: (path, text) async {
        writtenPaths.add(path);
      },
      copy: (_) async => throw StateError('clipboard failed'),
    );

    await expectLater(
      report.save('hello', now: DateTime(2026, 12, 18, 12)),
      throwsStateError,
    );
    expect(writtenPaths, hasLength(1));
    expect(writtenPaths.single, contains('Downloads'));
  });
}
