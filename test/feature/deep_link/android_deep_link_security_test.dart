import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/logging/enum/logging_security_type.dart';
import 'package:trusttunnel/common/logging/sanitizer/engine_line_scrubber.dart';
import 'package:trusttunnel/common/logging/sanitizer/trust_tunnel_sensitive_data_sanitizer.dart';
import 'package:trusttunnel/common/utils/routing_profile_utils.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_config_import.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/repository/deep_link_repository.dart';
import 'package:trusttunnel/feature/deep_link/deep_link_scope.dart';
import 'package:trusttunnel/feature/support/problem_report.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/domain/deep_link_payload_codec.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';

class _StubDeepLinkRepository implements DeepLinkRepository {
  @override
  Future<ServerData> parseDataFromLink({required String deepLink}) async {
    final configStr = const DeepLinkPayloadDecoder().convert(deepLink);
    final config = const ConfigurationDecoder().convert(configStr);
    return serverDataFromEndpoint(
      config.endpoint,
      routingProfileId: RoutingProfileUtils.defaultRoutingProfileId,
    );
  }

  @override
  ServerData parseDataFromConfig({required String config}) => throw UnimplementedError();
}

String _encodeLink({
  required String name,
  required String address,
  required String username,
  required String password,
}) {
  final payload = const DeepLinkPayloadEncoder().convert(
    Endpoint(
      name: name,
      hostName: 'vpn.example.org',
      addresses: [address],
      username: username,
      password: password,
      upStreamProtocol: UpStreamProtocol.http2,
      hasIpv6: true,
    ),
  );
  return 'tt://?$payload';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const deepLinksChannel = MethodChannel('cattunnel/deep_links');
  const appLinksMessagesChannel = MethodChannel('com.llfbandit.app_links/messages');

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      deepLinksChannel,
      null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      appLinksMessagesChannel,
      null,
    );
  });

  testWidgets(
    'C6: Android DeepLinkScope uses silent cattunnel/deep_links channel, not app_links',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {

    final link = _encodeLink(
      name: 'SecretServer',
      address: '198.51.100.10:443',
      username: 'alice',
      password: 'super-secret-password-123',
    );

    var appLinksCalled = false;
    var customChannelCalled = false;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      appLinksMessagesChannel,
      (call) async {
        appLinksCalled = true;
        return null;
      },
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      deepLinksChannel,
      (call) async {
        customChannelCalled = true;
        if (call.method == 'getInitialLink') {
          return link;
        }
        return null;
      },
    );

    ServerData? received;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: Localization.supportedLocales,
        localizationsDelegates: Localization.localizationDelegates,
        home: DeepLinkScope(
          repository: _StubDeepLinkRepository(),
          child: Builder(
            builder: (context) {
              final data = DeepLinkScope.of(context).deepLinkData;
              if (data != null) received = data;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(customChannelCalled, isTrue);
    expect(appLinksCalled, isFalse);
    expect(received?.name, 'SecretServer');
    expect(received?.password, 'super-secret-password-123');

    // Also verify warm onLink push over cattunnel/deep_links.
    final warmLink = _encodeLink(
      name: 'WarmServer',
      address: '198.51.100.10:8443',
      username: 'bob',
      password: 'warm-secret-password-456',
    );
    const codec = StandardMethodCodec();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
      deepLinksChannel.name,
      codec.encodeMethodCall(MethodCall('onLink', warmLink)),
      (_) {},
    );
    await tester.pumpAndSettle();

    expect(received?.name, 'WarmServer');
    expect(received?.password, 'warm-secret-password-456');
  });

  test('C6: CatTunnelActivity strips deep link before super.onCreate/onNewIntent and never logs URIs', () {
    final source = File(
      'android/app/src/main/kotlin/com/adguard/trusttunnel/CatTunnelActivity.kt',
    ).readAsStringSync();

    expect(source, contains('cattunnel/deep_links'));
    expect(source, contains('stripDeepLink'));
    expect(RegExp(r'\bLog\.[vdiewa]\(').hasMatch(source), isFalse);
    expect(RegExp(r'\bprintln\(').hasMatch(source), isFalse);

    // Capture & strip must happen before super.onCreate and super.onNewIntent so
    // com.llfbandit.app_links never sees the raw tt:// intent or logs it to logcat.
    final onCreateIdx = source.indexOf('override fun onCreate');
    final superOnCreateIdx = source.indexOf('super.onCreate(savedInstanceState)', onCreateIdx);
    final captureOnCreateIdx = source.indexOf('captureInitialDeepLink()', onCreateIdx);
    expect(onCreateIdx, greaterThan(-1));
    expect(captureOnCreateIdx, greaterThan(onCreateIdx));
    expect(captureOnCreateIdx, lessThan(superOnCreateIdx));

    final onNewIntentIdx = source.indexOf('override fun onNewIntent');
    final superOnNewIntentIdx = source.indexOf('super.onNewIntent(safeIntent)', onNewIntentIdx);
    final stripOnNewIntentIdx = source.indexOf('stripDeepLink(intent)', onNewIntentIdx);
    expect(onNewIntentIdx, greaterThan(-1));
    expect(stripOnNewIntentIdx, greaterThan(onNewIntentIdx));
    expect(stripOnNewIntentIdx, lessThan(superOnNewIntentIdx));
  });

  test('C6: app log sanitizers and problem report scrub tt:// links and passwords', () {
    final link = _encodeLink(
      name: 'AuditServer',
      address: '198.51.100.10:443',
      username: 'alice',
      password: 'top-secret-password-999',
    );
    final raw = 'Handled intent: data: $link password=top-secret-password-999';

    final reportClean = ProblemReport.sanitize(raw);
    expect(reportClean, isNot(contains(link)));
    expect(reportClean, isNot(contains('top-secret-password-999')));

    const sanitizer = TrustTunnelSensitiveDataSanitizer();
    final appLogFull = sanitizer.sanitizePayload(raw, LoggingSecurityType.full)!;
    final appLogStripped = sanitizer.sanitizePayload(raw, LoggingSecurityType.stripped)!;
    expect(appLogFull, isNot(contains(link)));
    expect(appLogFull, isNot(contains('top-secret-password-999')));
    expect(appLogStripped, isNot(contains(link)));
    expect(appLogStripped, isNot(contains('top-secret-password-999')));

    final engineScrubbed = EngineLineScrubber.scrub(raw);
    expect(engineScrubbed, isNot(contains(link)));
  });
}
