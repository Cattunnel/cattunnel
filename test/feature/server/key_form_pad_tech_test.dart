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
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_form_session.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_form.dart';
import 'package:vpn_plugin/domain/pad_scheme.dart';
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

Future<void> _pumpPadSection(WidgetTester tester, ServerData server) async {
  SharedPreferences.setMockInitialValues({'tls_profile_auto': 'chrome'});
  await tester.binding.setSurfaceSize(const Size(420, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final session = KeyFormSession(page: const KeySectionPage(KeySection.pad));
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
          child: SingleChildScrollView(child: ServerDetailsForm(session: session)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

const _cw = 'v=1;tls=64-320/*;hdr=16-96/*;ctrl=40-90/*;data=16-128/*@20;cap=16384;sbuf=8192;buf=262144';

Finder _inRow(String id, Finder matching) => find.descendant(of: find.byKey(ValueKey('key-row-$id')), matching: matching);

void main() {
  test('CatWhiskers is the fleet preset with ctrl (owner 19.12)', () {
    expect(PadScheme.catWhiskersScheme, _cw);
    expect(PadScheme.isCatWhiskers(_cw), isTrue);
  });

  testWidgets('CONNECT tls + CatWhiskers: technology shows CatWhiskers, mode and scheme are greyed with reason', (
    tester,
  ) async {
    await _pumpPadSection(tester, _makeServer(padMode: PadMode.tls, padScheme: _cw));
    expect(_inRow('pad-tech', find.text('CatWhiskers')), findsOneWidget);
    expect(_inRow('pad-mode', find.text('Не действует: выбрана набивка CatWhiskers')), findsOneWidget);
    expect(_inRow('pad-scheme', find.text('Не действует: выбрана набивка CatWhiskers')), findsOneWidget);
  });

  testWidgets('CONNECT off: technology off, mode and scheme greyed with off reason', (tester) async {
    await _pumpPadSection(tester, _makeServer());
    expect(_inRow('pad-tech', find.text('Выключена')), findsOneWidget);
    expect(_inRow('pad-mode', find.text('Не действует: набивка выключена')), findsOneWidget);
    expect(_inRow('pad-scheme', find.text('Не действует: набивка выключена')), findsOneWidget);
  });

  testWidgets('CONNECT tls + other scheme: custom setup enables mode and scheme', (tester) async {
    await _pumpPadSection(
      tester,
      _makeServer(padMode: PadMode.tls, padScheme: 'v=1;tls=64-320/8;hdr=16-96/2;cap=16384;sbuf=8192;buf=65536'),
    );
    expect(_inRow('pad-tech', find.text('Своя настройка')), findsOneWidget);
    expect(_inRow('pad-mode', find.textContaining('Не действует')), findsNothing);
    expect(_inRow('pad-scheme', find.textContaining('Не действует')), findsNothing);
  });

  testWidgets('picking CatWhiskers on an off key turns on TLS padding with the preset; custom unlocks mode & scheme', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'tls_profile_auto': 'chrome'});
    final start = _makeServer();
    var current = start;
    final session = KeyFormSession(page: const KeySectionPage(KeySection.pad));
    addTearDown(session.dispose);

    await tester.binding.setSurfaceSize(const Size(420, 2400));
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
              initialData: start,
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
                    xhttpEnabled: xhttpEnabled ?? current.xhttpEnabled,
                    transportTuning: transportTuning ?? current.transportTuning,
                  );
                });
              },
              child: SingleChildScrollView(child: ServerDetailsForm(session: session)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('key-row-pad-tech')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('key-option-pad-tech-PadTech.catWhiskers')));
    await tester.pumpAndSettle();
    expect(current.transportTuning.padMode, PadMode.tls);
    expect(current.transportTuning.padScheme, _cw);
    expect(_inRow('pad-scheme', find.textContaining('Не действует')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('key-option-pad-tech-PadTech.custom')));
    await tester.pumpAndSettle();
    expect(current.transportTuning.padMode, PadMode.tls);
    expect(current.transportTuning.padScheme, _cw);
    expect(_inRow('pad-scheme', find.textContaining('Не действует')), findsNothing);
    expect(_inRow('pad-mode', find.textContaining('Не действует')), findsNothing);
  });
}
