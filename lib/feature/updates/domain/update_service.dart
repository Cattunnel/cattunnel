import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/utils/direct_request_retry.dart';
import 'package:trusttunnel/common/utils/limited_http.dart';
import 'package:trusttunnel/common/utils/tunnel_http_client.dart';
import 'package:trusttunnel/feature/updates/domain/app_update.dart';

/// Where latest.json lives, given at build time only:
///   `--dart-define=UPDATE_URL=https://…/latest.json`
/// Never hardcoded, so the source doesn't name our servers. Without it (or
/// with a non-https value) the whole update feature is off.
const _updateUrl = String.fromEnvironment('UPDATE_URL');

/// Ed25519 public key (base64, 32 bytes) that signs latest.json, also given
/// at build time: `--dart-define=UPDATE_PUBKEY=…` (tools/sign_latest_json.sh
/// prints it). Without a valid key updates are off - an unsigned
/// latest.json is never trusted.
const _updatePublicKey = String.fromEnvironment('UPDATE_PUBKEY');

/// In-app updates: read latest.json, check its signature (`latest.json.sig`
/// next to it), compare its `build` with ours, download the file into
/// cache/updates/ and let UpdatePlatform check the hash and install it.
///
/// Android takes the APK from latest.json. Windows reads its own
/// `latest-windows.json` (same format and key, `apks.windows-x64` = the
/// installer), so the phones' file stays as it is.
class UpdateService {
  static const _newestSeenKey = 'update_newest_build_seen';
  static const _lastCheckKey = 'update_last_check_ms';
  static const _autoCheckEvery = Duration(hours: 20);
  static const _checkTimeout = Duration(seconds: 10);
  static String get _fileName => Platform.isWindows ? 'CatTunnel-Setup.exe' : 'cattunnel-update.apk';

  static String get _manifestUrl =>
      Platform.isWindows ? _updateUrl.replaceFirst(RegExp(r'\.json$'), '-windows.json') : _updateUrl;

  const UpdateService._();

  static bool get enabled =>
      (Platform.isAndroid || Platform.isWindows) && Uri.tryParse(_updateUrl)?.scheme == 'https' && _publicKey != null;

  static final List<int>? _publicKey = () {
    try {
      final key = base64.decode(_updatePublicKey);

      return key.length == 32 ? key : null;
    } on FormatException {
      return null;
    }
  }();

  /// The automatic check on launch runs at most about once a day.
  static Future<bool> autoCheckDue() async {
    if (!enabled) return false;
    final preferences = await SharedPreferences.getInstance();
    final last = preferences.getInt(_lastCheckKey);

    return last == null || DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(last)) >= _autoCheckEvery;
  }

  /// A newer release, or null when we're up to date. Throws on network or
  /// format errors - the caller decides whether to say so (manual check) or
  /// stay quiet (automatic one).
  static Future<AppUpdate?> check() async {
    final ((status, body), (sigStatus, sig)) = await (
      _readManifest(Uri.parse(_manifestUrl), 256 * 1024),
      _readManifest(Uri.parse('$_manifestUrl.sig'), 4 * 1024),
    ).wait;
    if (status != 200) throw HttpException('latest.json: HTTP $status');
    if (sigStatus != 200) throw HttpException('latest.json.sig: HTTP $sigStatus');
    await _verify(body, utf8.decode(sig, allowMalformed: true));

    final update = AppUpdate.fromJson(jsonDecode(utf8.decode(body)));
    final current = int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;

    final preferences = await SharedPreferences.getInstance();
    // A replayed old manifest (audit 13.10 item 7) - signed, but stale: past
    // its "expires", or older than the newest one this phone has seen. It
    // would hide a newer release, so it is an error, not "up to date".
    final expires = update.expires;
    if (expires != null && DateTime.now().toUtc().isAfter(expires)) {
      throw const FormatException('latest.json: expired - the update server serves an old manifest');
    }
    final newestSeen = preferences.getInt(_newestSeenKey) ?? 0;
    if (update.build < newestSeen) {
      throw const FormatException('latest.json: older than one already seen - an old manifest replayed');
    }
    await preferences.setInt(_newestSeenKey, update.build);
    await preferences.setInt(_lastCheckKey, DateTime.now().millisecondsSinceEpoch);

    return update.build > current ? update : null;
  }

  static Future<(int, Uint8List)> _readManifest(Uri uri, int maxBytes) => retryDirectRead(() async {
    final result = await getLimited(uri, maxBytes: maxBytes, timeout: _checkTimeout);
    if (result.$1 == 408 || result.$1 == 429 || result.$1 >= 500) {
      throw HttpException('Update server: HTTP ${result.$1}');
    }
    return result;
  }, retryable: (error) => error is HttpException);

  /// Throws [FormatException] unless [signature] is our key's signature of
  /// exactly these bytes.
  static Future<void> _verify(List<int> body, String signature) async {
    if (!await signatureValid(body, signature, _publicKey!)) {
      throw const FormatException('latest.json: bad signature');
    }
  }

  /// Whether [signature] (base64, as tools/sign_latest_json.sh writes it) is
  /// an Ed25519 signature of [body] by [publicKey].
  @visibleForTesting
  static Future<bool> signatureValid(List<int> body, String signature, List<int> publicKey) async {
    final List<int> bytes;
    try {
      bytes = base64.decode(signature.trim());
    } on FormatException {
      return false;
    }
    if (bytes.length != 64) return false;

    return Ed25519().verify(
      body,
      signature: Signature(bytes, publicKey: SimplePublicKey(publicKey, type: KeyPairType.ed25519)),
    );
  }

  /// Only completed, newer installers younger than an hour survive a restart.
  /// Legacy downloads have no build metadata, so cannot be reused safely.
  static Future<void> cleanupCache({Directory? temporaryDirectory, int? installedBuild, DateTime? now}) async {
    final temp = temporaryDirectory ?? await getTemporaryDirectory();
    final current = installedBuild ?? int.parse((await PackageInfo.fromPlatform()).buildNumber);
    final at = now ?? DateTime.now();
    final dir = Directory('${temp.path}/updates');
    if (await dir.exists()) {
      var keep = false;
      try {
        final metadata = jsonDecode(await File('${dir.path}/build.json').readAsString()) as Map;
        final build = metadata['build'];
        for (final name in ['cattunnel-update.apk', 'CatTunnel-Setup.exe']) {
          final file = File('${dir.path}/$name');
          if (!await file.exists()) continue;
          final age = at.difference(await file.lastModified());
          if (build is int && build > current && !age.isNegative && age < const Duration(hours: 1)) keep = true;
        }
      } on Object {
        // Interrupted and pre-metadata downloads are stale.
      }
      if (!keep) await dir.delete(recursive: true);
    }
    await cleanupSharedArchives(temp, now: at);
  }

  /// Keep the latest share readable by its recipient; remove only old app ZIPs.
  static Future<void> cleanupSharedArchives(Directory temp, {DateTime? now}) async {
    final at = now ?? DateTime.now();
    final pattern = RegExp(r'^trusttunnel_[a-z]+_logs_\d{8}T\d{6}\.zip$');
    await for (final entity in temp.list(followLinks: false)) {
      if (entity is! File || !pattern.hasMatch(entity.uri.pathSegments.last)) continue;
      try {
        if (at.difference(await entity.lastModified()) >= const Duration(hours: 1)) await entity.delete();
      } on FileSystemException {
        // A recipient or another window may have removed the file already.
      }
    }
  }

  /// Downloads [apk] into cache/updates/ (replacing an older download) and
  /// returns the file. [onProgress] gets 0..1, or null while the size is
  /// unknown.
  static Future<File> download(
    AppUpdateApk apk, {
    required int build,
    required ValueChanged<double?> onProgress,
  }) async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/updates');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final file = File('${dir.path}/$_fileName');

    final client = TunnelHttpRouter.createClient();
    try {
      final response = await client.send(http.Request('GET', apk.url)).timeout(_checkTimeout);
      if (response.statusCode != 200) throw HttpException('APK: HTTP ${response.statusCode}');

      final total = response.contentLength;
      // Ours are 50-85 MB; past this it's not our APK and would only fill the disk.
      const maxBytes = 400 * 1024 * 1024;
      if (total != null && total > maxBytes) throw const ResponseTooLargeException(maxBytes);
      var received = 0;
      final sink = file.openWrite();
      try {
        await for (final chunk in response.stream.timeout(const Duration(seconds: 30))) {
          received += chunk.length;
          if (received > maxBytes) throw const ResponseTooLargeException(maxBytes);
          sink.add(chunk);
          onProgress(total == null || total == 0 ? null : received / total);
        }
      } finally {
        await sink.close();
      }
      await File('${dir.path}/build.json').writeAsString(jsonEncode({'build': build}));
    } catch (_) {
      if (await dir.exists()) await dir.delete(recursive: true);
      rethrow;
    } finally {
      client.close();
    }

    return file;
  }
}
