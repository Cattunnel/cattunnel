import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/common/utils/private_file_writer.dart';

void main() {
  test('writePrivateFileAtomically writes file with mode 0600 on Linux/macOS', () async {
    final dir = await Directory.systemTemp.createTemp('private_writer_test_');
    addTearDown(() => dir.delete(recursive: true));
    final target = File('${dir.path}/secret.key');
    final bytes = Uint8List.fromList([1, 2, 3, 4, 5]);

    await writePrivateFileAtomically(target, bytes);

    expect(await target.readAsBytes(), bytes);
    if (Platform.isLinux || Platform.isMacOS) {
      final stat = await Process.run('stat', ['-c', '%a', target.path]);
      expect(stat.exitCode, 0);
      expect('${stat.stdout}'.trim(), '600');
    }
    final entries = await dir.list().toList();
    expect(entries.length, 1);
  });

  test('keepExisting leaves a file made meanwhile and removes the temporary one', () async {
    final dir = await Directory.systemTemp.createTemp('private_writer_test_');
    addTearDown(() => dir.delete(recursive: true));
    final target = File('${dir.path}/secret.key');
    await target.writeAsBytes([9, 9]);

    final written = await writePrivateFileAtomically(target, Uint8List.fromList([1, 2]), keepExisting: true);

    expect(written, isFalse);
    expect(await target.readAsBytes(), [9, 9]);
    expect(await dir.list().length, 1);
  });
}
