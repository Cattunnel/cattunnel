import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dage/dage.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/utils/age_armor.dart';
import 'package:trusttunnel/common/utils/deep_link_uri_normalizer.dart';
import 'package:trusttunnel/common/utils/direct_request_retry.dart';
import 'package:trusttunnel/common/utils/limited_http.dart';
import 'package:trusttunnel/common/utils/mirror_addresses.dart';
import 'package:trusttunnel/common/utils/routing_profile_utils.dart';
import 'package:trusttunnel/common/utils/tunnel_http_client.dart';
import 'package:trusttunnel/data/datasources/server_datasource.dart';
import 'package:trusttunnel/data/datasources/subscription_datasource.dart';
import 'package:trusttunnel/data/domain/device_identity.dart';
import 'package:trusttunnel/data/domain/subscription_poll_log.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/subscription_data.dart';
import 'package:trusttunnel/data/model/subscription_poll.dart';

class SubscriptionFetchException implements Exception {
  final String message;

  /// HTTP status of the subscription server's reply, when it replied at all.
  final int? statusCode;

  const SubscriptionFetchException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// {@template subscription_sync_service}
/// Fetches a subscription's server list and reconciles it into the local
/// database.
///
/// The subscription body format is a newline-separated list of `tt://`
/// links (same encoding used for a single-server export/import), so
/// refreshing a subscription reuses [ServerDataSource.getServerByBase64]
/// per line rather than a bespoke parser.
///
/// The body may also carry one `#mirrors <url> <url> ...` line: the
/// server's current list of mirror URLs for this subscription, in the order
/// they should be tried. It replaces the stored list, so mirrors can be
/// added, reordered or dropped server-side. Builds that predate mirrors
/// skip the line like any other non-`tt://` line.
/// {@endtemplate}
class SubscriptionSyncService {
  static const _mirrorsDirective = '#mirrors';

  /// Per-mirror limit for connecting + TLS + response headers. Kept short on
  /// purpose: a blocked address usually hangs silently (the DPI drops the
  /// ClientHello instead of resetting), and every second here is a second
  /// before the next mirror gets a chance.
  static const _mirrorConnectTimeout = Duration(seconds: 7);

  /// Reading the body once the mirror has answered.
  static const _bodyTimeout = Duration(seconds: 20);

  /// Ours are a few KB; anything this big isn't a subscription.
  static const _maxBodyBytes = 4 * 1024 * 1024;

  final SubscriptionDataSource _subscriptionDataSource;
  final ServerDataSource _serverDataSource;
  final SharedPreferences? _pins;

  /// What the last mirror poll of each subscription was. Only records and
  /// shows what [_fetch] already does; it does not change the mirror order,
  /// the timeouts or the number of requests.
  final SubscriptionPollLog? _pollLog;

  /// Called with the id of a server whose subscription just turned
  /// anti-DPI on: what the automation learnt about it before says nothing
  /// now, so it forgets it.
  final Future<void> Function(String serverId)? _onAntiDpiEnabled;

  /// "Skip TLS verification" pins: host -> base64 DER of the certificate it
  /// showed the first time (trust on first use, audit 13.10 item 6).
  static const _pinsKey = 'subscription_tofu_pins';

  SubscriptionSyncService({
    required SubscriptionDataSource subscriptionDataSource,
    required ServerDataSource serverDataSource,
    SharedPreferences? pinStore,
    Future<void> Function(String serverId)? onAntiDpiEnabled,
    SubscriptionPollLog? pollLog,
  }) : _subscriptionDataSource = subscriptionDataSource,
       _serverDataSource = serverDataSource,
       _pins = pinStore,
       _onAntiDpiEnabled = onAntiDpiEnabled,
       _pollLog = pollLog;

  /// {@macro subscription_sync_service}
  Future<void> refresh(SubscriptionData subscription) async {
    final id = subscription.id;

    if (id == null) {
      throw ArgumentError('Cannot refresh a subscription that has not been saved yet');
    }

    final pollLog = _pollLog;
    pollLog?.beginPoll(subscriptionId: id, subscriptionName: subscription.name);

    try {
      final bytes = await _fetch(subscription, pollId: id);
      final String body;
      try {
        body = await _decode(bytes, subscription);
      } catch (_) {
        // The mirror answered, but the body did not open: that is the
        // outcome of the last attempt, not a plain 200.
        pollLog?.markDecryptionFailed(id);
        rethrow;
      }
      final servers = await _parse(body);
      final before = {
        for (final server in await _serverDataSource.getAllServers()) server.id: server.serverData.antiDpi,
      };

      // An empty result would make the sync below delete every server of this
      // subscription except the selected one. Far more likely a broken response
      // (server-side error, a link format [_parse] silently skipped) than a
      // real "you have no servers" - keep what we have instead.
      if (servers.isEmpty) {
        throw const SubscriptionFetchException('Subscription returned no usable servers');
      }

      await _subscriptionDataSource.syncServersForSubscription(id: id, servers: servers);
      await _forgetTurnedOnAntiDpi(before);

      final mirrors = _parseMirrors(body);
      if (mirrors.isNotEmpty && SubscriptionData.joinUrls(mirrors) != SubscriptionData.joinUrls(subscription.urls)) {
        await _subscriptionDataSource.updateSubscription(
          id: id,
          request: subscription.copyWith(url: SubscriptionData.joinUrls(mirrors)),
        );
      }

      await _subscriptionDataSource.markRefreshed(id: id, at: DateTime.now());
    } catch (_) {
      await pollLog?.finishPoll(id, succeeded: false);
      rethrow;
    }

    await pollLog?.finishPoll(id, succeeded: true);
  }

  /// A server whose subscription turned anti-DPI on: the automation memory
  /// about it (a technique that worked, "the plain connection is cut")
  /// belongs to the old setup, not to this one.
  Future<void> _forgetTurnedOnAntiDpi(Map<String, bool> before) async {
    final on = _onAntiDpiEnabled;
    if (on == null) return;
    for (final id in turnedOnAntiDpi(before, await _serverDataSource.getAllServers())) {
      await on(id);
    }
  }

  /// Fetch before writing: a failed request leaves the override and key intact.
  Future<void> restoreServer(Server server) async {
    final subscriptionId = server.serverData.subscriptionId;
    final subscriptions = await _subscriptionDataSource.getAllSubscriptions();
    final subscription = subscriptions.firstWhere((s) => s.id == subscriptionId);
    final incoming = await _parse(await _decode(await _fetch(subscription), subscription));
    final data = incoming.firstWhere((s) => s.name == server.serverData.name);
    await _serverDataSource.setNewServer(
      id: server.id,
      request: data.copyWith(
        routingProfileId: server.serverData.routingProfileId,
        selected: server.serverData.selected,
        subscriptionOverride: false,
        // The NineLives switch is local, like the override itself.
        xhttpEncryptionEnabled: server.serverData.xhttpEncryptionEnabled,
      ),
    );
  }

  /// The servers whose subscription turned anti-DPI on (false -> true).
  /// Subscription changes can enable or disable the setting.
  @visibleForTesting
  static List<String> turnedOnAntiDpi(Map<String, bool> before, List<Server> after) => [
    for (final server in after)
      if (before[server.id] == false && server.serverData.antiDpi) server.id,
  ];

  /// Tries the subscription's mirrors in their fixed order; the first one
  /// that answers 200 wins.
  ///
  /// [pollId] only records what happens into [_pollLog] - the loop itself is
  /// unchanged.
  Future<Uint8List> _fetch(SubscriptionData subscription, {String? pollId}) async {
    final urls = subscription.urls;
    if (urls.isEmpty) {
      throw const SubscriptionFetchException('Subscription URL is empty');
    }

    SubscriptionFetchException? answered;
    Object? lastError;

    for (final url in urls) {
      final host = SubscriptionPoll.hostOf(url);
      if (pollId != null) _pollLog?.startAttempt(pollId, host);
      final watch = Stopwatch()..start();
      try {
        final bytes = await _fetchOne(url, skipVerification: subscription.skipVerification);
        watch.stop();
        if (pollId != null) {
          _pollLog?.recordAttempt(
            pollId,
            SubscriptionPollAttempt(
              host: host,
              durationMs: watch.elapsedMilliseconds,
              outcome: SubscriptionPollOutcome.ok,
              statusCode: 200,
            ),
          );
        }

        return bytes;
      } on SubscriptionFetchException catch (e) {
        // A mirror that actually replied (e.g. 404 - token revoked) says
        // more than one that timed out, so that's what gets reported.
        if (e.statusCode != null) {
          answered ??= e;
        }
        lastError = e;
        watch.stop();
        if (pollId != null) _pollLog?.recordAttempt(pollId, _attemptFrom(host, watch, e));
      } catch (e) {
        lastError = e;
        watch.stop();
        if (pollId != null) _pollLog?.recordAttempt(pollId, _attemptFrom(host, watch, e));
      }
    }

    if (answered != null) {
      throw answered;
    }
    if (lastError is SubscriptionFetchException) {
      throw lastError;
    }
    throw SubscriptionFetchException('Subscription unreachable: $lastError');
  }

  static SubscriptionPollAttempt _attemptFrom(String host, Stopwatch watch, Object error) {
    if (error is SubscriptionFetchException) {
      return SubscriptionPollAttempt(
        host: host,
        durationMs: watch.elapsedMilliseconds,
        outcome: error.statusCode == null ? SubscriptionPollOutcome.other : SubscriptionPollOutcome.http,
        statusCode: error.statusCode,
      );
    }
    if (error is TimeoutException) {
      return SubscriptionPollAttempt(
        host: host,
        durationMs: watch.elapsedMilliseconds,
        outcome: SubscriptionPollOutcome.timeout,
      );
    }
    if (error is HandshakeException || error is TlsException) {
      return SubscriptionPollAttempt(
        host: host,
        durationMs: watch.elapsedMilliseconds,
        outcome: SubscriptionPollOutcome.tls,
      );
    }
    if (error is SocketException) {
      return SubscriptionPollAttempt(
        host: host,
        durationMs: watch.elapsedMilliseconds,
        outcome: SubscriptionPollOutcome.noNetwork,
      );
    }

    return SubscriptionPollAttempt(
      host: host,
      durationMs: watch.elapsedMilliseconds,
      outcome: SubscriptionPollOutcome.other,
    );
  }

  Future<Uint8List> _fetchOne(String url, {required bool skipVerification}) => retryDirectRead(
    () => _fetchOneAttempt(url, skipVerification: skipVerification),
    retryable: (error) =>
        error is SubscriptionFetchException &&
        (error.statusCode == 408 || error.statusCode == 429 || (error.statusCode ?? 0) >= 500),
  );

  Future<Uint8List> _fetchOneAttempt(String url, {required bool skipVerification}) async {
    // The response carries VPN credentials - never over cleartext, even for
    // an http:// subscription saved before this was enforced in the UI.
    // (Dart's HttpClient doesn't honor Android's cleartext policy.)
    if (Uri.tryParse(url)?.scheme != 'https') {
      throw const SubscriptionFetchException('Subscription URL must use https://');
    }

    final client = _buildClient(skipVerification: skipVerification);

    try {
      // No redirects: a 3xx could otherwise hop the request (and later the
      // credentials) over to plain http or another host.
      final request = http.Request('GET', Uri.parse(url))..followRedirects = false;
      // Ключ устройства и его признаки: сервер по ним знает, кто пришёл, и
      // выдаёт подписку с логином и паролем этого устройства.
      request.headers.addAll(await _deviceHeaders());
      final response = await client.send(request).timeout(_mirrorConnectTimeout);

      if (response.statusCode != 200) {
        throw SubscriptionFetchException(
          'Subscription server returned HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
      }

      return await readLimited(response, _maxBodyBytes).timeout(_bodyTimeout);
    } finally {
      client.close();
    }
  }

  /// The `#mirrors` line of [body], https URLs only; empty if absent.
  List<String> _parseMirrors(String body) {
    for (final raw in body.split('\n')) {
      final line = raw.trim();
      if (!line.startsWith(_mirrorsDirective)) {
        continue;
      }

      return SubscriptionData.splitUrls(
        line.substring(_mirrorsDirective.length),
      ).where((url) => Uri.tryParse(url)?.scheme == 'https' && Uri.parse(url).host.isNotEmpty).toList();
    }

    return const [];
  }

  /// Decodes the raw response into the newline-separated `tt://` link text.
  ///
  /// If [SubscriptionData.agePrivateKey] is set, [bytes] are treated as an
  /// age-encrypted (age-encryption.org/v1) payload and decrypted with that
  /// X25519 identity first - so a passive observer or active DPI probe of
  /// the subscription URL sees only opaque ciphertext, never the server
  /// list. Both the binary and the ASCII-armored age formats are accepted.
  Future<String> _decode(Uint8List bytes, SubscriptionData subscription) async {
    // Сначала ключ устройства: под ним сервер шифрует ответ, когда ключ
    // устройства прислали. Иначе - старый ключ пользователя.
    String? agePrivateKey;
    try {
      agePrivateKey = (await DeviceIdentity.load()).privateKey;
    } catch (e) {
      debugPrint('SubscriptionSyncService: the device key is not available: $e');
    }
    agePrivateKey ??= subscription.agePrivateKey;
    if (agePrivateKey == null || agePrivateKey.isEmpty) {
      return utf8.decode(bytes);
    }

    try {
      final identity = AgeIdentity.fromBech32(agePrivateKey.trim());
      final keyPair = await AgePlugin.convertIdentityToKeyPair(identity);

      final binary = AgeArmor.isArmored(bytes) ? AgeArmor.decode(bytes) : bytes;
      final chunks = await decrypt(Stream.value(binary), [keyPair]).toList();
      final decrypted = chunks.expand((chunk) => chunk).toList();

      return utf8.decode(decrypted);
    } on SubscriptionFetchException {
      rethrow;
    } catch (_) {
      throw const SubscriptionFetchException('Failed to decrypt subscription - check the age key');
    }
  }

  /// Обмен одноразового кода на постоянную подписку.
  ///
  /// Код живёт несколько минут и сгорает после обмена. Возвращает подписку с
  /// постоянным адресом (и зеркалами) - её уже можно сохранить в приложении.
  Future<SubscriptionData> exchangeCode(String code, String base) async {
    final identity = await DeviceIdentity.load();
    final uri = Uri.parse(base).replace(path: '/api/ct/exchange');
    final client = TunnelHttpRouter.createClient(addresses: _mirrorAddresses);
    try {
      final response = await client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              ...await _deviceHeaders(),
            },
            body: jsonEncode({
              'code': code,
              'device_key': identity.publicKey,
              'device_id': identity.id,
              'platform': identity.os,
              'model': identity.model,
              'os_version': identity.osVersion,
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw SubscriptionFetchException(
          'The one-time link is not valid any more (HTTP ${response.statusCode})',
          statusCode: response.statusCode,
        );
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final mirrors = (data['mirrors'] as List<dynamic>? ?? []).map((m) => '$m').toList();
      final subscription = '${data['subscription'] ?? ''}';
      final urls = filterExchangeUrls(base, mirrors, subscription);
      if (urls.isEmpty) {
        throw const SubscriptionFetchException('The server did not return a valid https subscription');
      }

      return SubscriptionData(
        name: 'CatTunnel',
        url: SubscriptionData.joinUrls(urls),
      );
    } on SocketException catch (e) {
      throw SubscriptionFetchException('Could not reach the server: ${e.message}');
    } finally {
      client.close();
    }
  }

  /// Keeps only `https://` URLs with a non-empty host from an exchange response.
  /// Relative `subscription` paths (as emitted by the bot when `mirrors` is
  /// empty) are resolved against an `https://` [base].
  @visibleForTesting
  static List<String> filterExchangeUrls(String base, List<String> mirrors, String subscription) {
    bool isHttps(String raw) {
      final uri = Uri.tryParse(raw);
      return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
    }

    final httpsMirrors = mirrors.where(isHttps).toList();
    if (httpsMirrors.isNotEmpty) {
      return httpsMirrors;
    }
    if (isHttps(subscription)) {
      return [subscription];
    }
    if (subscription.startsWith('/') && !subscription.startsWith('//') && isHttps(base)) {
      final resolved = Uri.parse(base).resolve(subscription).toString();
      if (isHttps(resolved)) {
        return [resolved];
      }
    }
    return const [];
  }

  /// Заголовки запроса подписки: ключ устройства, его признаки и
  /// User-Agent с именем приложения и версией.
  static Future<Map<String, String>> _deviceHeaders() async {
    final headers = <String, String>{
      'User-Agent': 'CatTunnel/${_appVersion()}',
    };
    try {
      final identity = await DeviceIdentity.load();
      headers.addAll(identity.subscriptionHeaders);
    } catch (e) {
      // Без ключа устройства сервер отдаст подписку в старом режиме
      // (совместимость): лучше так, чем не отдать вовсе.
      debugPrint('SubscriptionSyncService: the device key is not available: $e');
    }

    return headers;
  }

  static String _version = '';

  static String _appVersion() => _version;

  /// Версия приложения (для User-Agent и x-app-version).
  static void setAppVersion(String version) {
    _version = version;
  }

  /// Builds an HTTP client scoped to a single subscription.
  ///
  /// [skipVerification] only relaxes certificate checks for requests made by
  /// this client instance - it never affects any other subscription or the
  /// VPN connection's own TLS handling. A certificate that does verify is
  /// always fine (our mirrors); an unverifiable one is accepted only if it is
  /// the one this host showed the first time - so a man in the middle later
  /// on (the TSPU, a hotel Wi-Fi) can't swap the servers or read the token.
  http.Client _buildClient({required bool skipVerification}) {
    if (!skipVerification) {
      return TunnelHttpRouter.createClient(addresses: _mirrorAddresses);
    }

    return TunnelHttpRouter.createClient(
      addresses: _mirrorAddresses,
      badCertificateCallback: (certificate, host, port) => _acceptPinned(host, base64.encode(certificate.der)),
    );
  }

  MirrorAddresses? get _mirrorAddresses => switch (_pins) {
    final preferences? => MirrorAddresses(preferences),
    null => null,
  };

  bool _acceptPinned(String host, String der) {
    final pins = _pins;
    if (pins == null) return false;
    final stored = Map<String, String>.from(jsonDecode(pins.getString(_pinsKey) ?? '{}') as Map);
    final pinned = stored[host];
    if (pinned != null) return pinned == der;
    stored[host] = der;
    unawaited(pins.setString(_pinsKey, jsonEncode(stored)));

    return true;
  }

  Future<List<ServerData>> _parse(String body) async {
    final lines = body.split('\n').map((line) => line.trim()).where((line) => line.isNotEmpty);

    final servers = <ServerData>[];

    for (final line in lines) {
      final normalized = DeepLinkUriNormalizer.normalize(line);
      if (normalized == null) {
        continue;
      }

      try {
        servers.add(
          await _serverDataSource.getServerByBase64(
            base64: normalized,
            routingProfileId: RoutingProfileUtils.defaultRoutingProfileId,
          ),
        );
      } catch (_) {
        // Skip a malformed entry rather than failing the whole refresh.
        continue;
      }
    }

    return servers;
  }
}
