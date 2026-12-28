import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/common/utils/routing_profile_utils.dart';
import 'package:trusttunnel/data/model/routing_mode.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/domain/service/server_details_service.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_form_session.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_form.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';

final _profile = RoutingProfile(
  id: RoutingProfileUtils.defaultRoutingProfileId,
  data: const RoutingProfileData(
    name: 'По умолчанию',
    defaultMode: RoutingMode.vpn,
    bypassRules: [],
    vpnRules: [],
  ),
);

ServerData _makeServer({
  VpnProtocol protocol = VpnProtocol.http2,
  bool xhttpEnabled = false,
  String padMode = PadMode.off,
  String padScheme = '',
  bool xhttpTlsPad = false,
  int h2PaddingFrames = 0,
}) => ServerData.empty(
  name: 'VisibilityTest',
  ipAddress: '198.51.100.10:443',
  domain: 'vpn.example.org',
  username: 'alice',
  password: 'secret',
  vpnProtocol: protocol,
  xhttpEnabled: xhttpEnabled,
  xhttpPath: '/api/v2/',
  h2PaddingFrames: h2PaddingFrames,
  routingProfileId: RoutingProfileUtils.defaultRoutingProfileId,
  transportTuning: TransportTuning(
    padMode: padMode,
    padScheme: padScheme,
    xhttpTlsPad: xhttpTlsPad,
  ),
  transportLimits: TransportTuning(
    padMode: padMode,
    padScheme: padScheme,
    xhttpTlsPad: xhttpTlsPad,
  ),
);

Future<KeyFormSession> _pumpSection(
  WidgetTester tester,
  ServerData server,
  KeySection section, {
  bool isP2p = false,
}) async {
  SharedPreferences.setMockInitialValues({'tls_profile_auto': 'chrome'});
  await tester.binding.setSurfaceSize(const Size(420, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final session = KeyFormSession(page: KeySectionPage(section));
  addTearDown(session.dispose);
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      locale: const Locale('ru'),
      supportedLocales: Localization.supportedLocales,
      localizationsDelegates: Localization.localizationDelegates,
      theme: AppTheme(ThemePalette.light).data,
      home: Scaffold(
        body: ServerDetailsScope.forTest(
          data: server,
          initialData: server,
          routingProfiles: [_profile],
          child: SingleChildScrollView(
            child: ServerDetailsForm(session: session, isP2p: isP2p),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return session;
}

void main() {
  testWidgets('1.6 rule: inactive PAD rows stay visible and greyed with reason instead of disappearing', (
    tester,
  ) async {
    await _pumpSection(tester, _makeServer(), KeySection.pad);

    expect(find.byKey(const ValueKey('key-row-pad-tech')), findsOneWidget);
    expect(find.byKey(const ValueKey('key-row-pad-mode')), findsOneWidget);
    expect(find.byKey(const ValueKey('key-row-pad-scheme')), findsOneWidget);
    expect(find.byKey(const ValueKey('key-row-xhttp-tls-pad')), findsOneWidget);
    expect(find.byKey(const ValueKey('key-row-pad06')), findsOneWidget);
    expect(find.byKey(const ValueKey('key-row-h2pad')), findsOneWidget);

    expect(
      find.descendant(of: find.byKey(const ValueKey('key-row-pad-mode')), matching: find.textContaining('Не действует')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('key-row-pad06')),
        matching: find.text('Не действует: выбран обычный способ (CONNECT)'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('CONNECT h2 with active scheme greys out legacy h2 padding with reason', (tester) async {
    await _pumpSection(
      tester,
      _makeServer(
        padMode: PadMode.h2,
        padScheme: 'v=1;hdr=16-96/2;data=16-64/4;sbuf=8192;buf=65536',
      ),
      KeySection.pad,
    );

    expect(find.byKey(const ValueKey('key-row-h2pad')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('key-row-h2pad')),
        matching: find.text('Не действует: в режиме HTTP/2 работает схема PAD'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('HTTP/3 keeps NineLives, PAD, Pool, CatTail visible and greyed with HTTP/3 reason', (tester) async {
    final http3 = _makeServer(protocol: VpnProtocol.quic, xhttpEnabled: true);

    await _pumpSection(tester, http3, KeySection.nineLives);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('key-row-xhttp-path')),
        matching: find.text('Не действует: выбран HTTP/3'),
      ),
      findsOneWidget,
    );

    await _pumpSection(tester, http3, KeySection.pad);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('key-row-pad-tech')),
        matching: find.text('Не действует: выбран HTTP/3'),
      ),
      findsOneWidget,
    );

    await _pumpSection(tester, http3, KeySection.pool);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('key-row-upload-frame')),
        matching: find.text('Не действует: выбран HTTP/3'),
      ),
      findsOneWidget,
    );

    await _pumpSection(tester, http3, KeySection.catTail);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('key-row-cattail')),
        matching: find.text('Не действует: выбран HTTP/3'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('CONNECT headers show Chromium 157 matching engine utils.cpp', (tester) async {
    await _pumpSection(tester, _makeServer(), KeySection.headers);

    expect(find.textContaining('"Chromium";v="157"'), findsOneWidget);
    expect(find.textContaining('"Chromium";v="156"'), findsNothing);
  });

  testWidgets('switching method CONNECT -> NineLives -> CONNECT preserves padScheme and h2PaddingFrames', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'tls_profile_auto': 'chrome'});
    const scheme = 'v=1;tls=64-320/8;hdr=16-96/2;cap=16384;sbuf=8192;buf=65536';
    final connectData = _makeServer(padMode: PadMode.tls, padScheme: scheme, h2PaddingFrames: 4);
    var current = connectData;

    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: Localization.supportedLocales,
        localizationsDelegates: Localization.localizationDelegates,
        theme: AppTheme(ThemePalette.light).data,
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: ServerDetailsScope.forTest(
              data: current,
              initialData: connectData,
              routingProfiles: [_profile],
              changeData: ({
                String? serverName,
                String? ipAddress,
                String? domain,
                String? username,
                String? password,
                bool? enableIpv6,
                bool? subscriptionOverride,
                bool? antiDpi,
                int? antiDpiMode,
                String? tlsProfile,
                String? tlsAuthKey,
                String? antiDpiDesync,
                int? h2PaddingFrames,
                int? h2PaddingFramesMin,
                bool? h2PaddingPerStream,
                int? h2PaddingMinBytes,
                int? h2PaddingMaxBytes,
                int? h2PaddingStreamBytes,
                int? h2PaddingSessionBytes,
                int? keepaliveIntervalSecs,
                String? keepaliveSignal,
                int? sessionLifetimeSecs,
                List<String>? rotationAddresses,
                bool? rotationEnabled,
                int? rotationMinSecs,
                int? rotationMaxSecs,
                bool? cattailEnabled,
                String? cattailPorts,
                String? cattailKey,
                String? cattailPattern,
                bool? xhttpEnabled,
                String? xhttpPath,
                bool? xhttpEncryptionEnabled,
                int? xhttpPadFrames,
                int? xhttpPadMinBytes,
                int? xhttpPadMaxBytes,
                int? xhttpPadBudget,
                TransportTuning? transportTuning,
                bool? blockQuic,
                bool? ruExit,
                String? pathToPemFile,
                VpnProtocol? protocol,
                String? routingProfileId,
                List<String>? dnsServers,
                dynamic clientRandom,
                dynamic customSni,
                dynamic p2p,
              }) {
                setState(() {
                  current = current.copyWith(
                    vpnProtocol: protocol ?? current.vpnProtocol,
                    xhttpEnabled: xhttpEnabled ?? current.xhttpEnabled,
                    transportTuning: transportTuning ?? current.transportTuning,
                  );
                });
              },
              child: const SingleChildScrollView(child: ServerDetailsForm()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('key-row-method')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('key-option-method-KeyMethod.nineLives')));
    await tester.pumpAndSettle();

    expect(current.xhttpEnabled, isTrue);
    expect(current.transportTuning.padScheme, scheme);
    expect(current.h2PaddingFrames, 4);

    await tester.tap(find.byKey(const ValueKey('key-option-method-KeyMethod.connect')));
    await tester.pumpAndSettle();

    expect(current.xhttpEnabled, isFalse);
    expect(current.transportTuning.padScheme, scheme);
    expect(current.transportTuning.padMode, PadMode.tls);
    expect(current.xhttpPath, '/api/v2/');
  });

  test('validateData rejects inverted legacy h2 bounds', () {
    final inverted = _makeServer(h2PaddingFrames: 1).copyWith(
      h2PaddingFramesMin: 2,
      h2PaddingMinBytes: 100,
      h2PaddingMaxBytes: 50,
    );
    expect(ServerDetailsServiceImpl().validateData(data: inverted), isNotEmpty);
  });
}
