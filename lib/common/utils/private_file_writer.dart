import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Writes [bytes] to [target] via a temporary file in the same directory.
///
/// On Linux and macOS the empty temporary file receives mode `0600` before any
/// secret bytes are written; a failed `chmod` deletes the temporary file and
/// throws [FileSystemException].
///
/// With [keepExisting] a [target] that appeared meanwhile is left as it is and
/// the result is false: it is checked last, right before the rename.
Future<bool> writePrivateFileAtomically(File target, Uint8List bytes, {bool keepExisting = false}) async {
  final suffix = List<int>.generate(8, (_) => Random.secure().nextInt(256))
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  final tmp = File('${target.path}.$suffix.tmp');
  try {
    await tmp.create(exclusive: true);
    if (Platform.isLinux || Platform.isMacOS) {
      final result = await Process.run('chmod', ['600', tmp.path]);
      if (result.exitCode != 0) {
        throw FileSystemException(
          'chmod 600 failed: ${result.stderr}',
          tmp.path,
        );
      }
    }
    await tmp.writeAsBytes(bytes, flush: true);
    if (keepExisting && await target.exists()) {
      await tmp.delete();

      return false;
    }
    await tmp.rename(target.path);

    return true;
  } on Object {
    if (await tmp.exists()) {
      await tmp.delete();
    }
    rethrow;
  }
}
