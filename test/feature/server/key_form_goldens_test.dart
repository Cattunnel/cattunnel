import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

Future<void> _loadFonts() async {
  SharedPreferences.setMockInitialValues({'tls_profile_auto': 'chrome'});
  final roboto = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    roboto.addFont(rootBundle.load('assets/fonts/roboto/Roboto-$weight.ttf'));
  }
  await roboto.load();

  final mono = FontLoader('monospace')..addFont(rootBundle.load('assets/fonts/roboto/Roboto-Regular.ttf'));
  await mono.load();

  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) {
    final icon = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icon.existsSync()) {
      final icons = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(await icon.readAsBytes())));
      await icons.load();
    }
  }
}

ServerData _scenario({
  required String name,
  VpnProtocol protocol = VpnProtocol.http2,
  bool xhttpEnabled = false,
  String padMode = PadMode.off,
  String padScheme = '',
  bool xhttpTlsPad = false,
  int xhttpPadFrames = 0,
}) => ServerData.empty(
  name: name,
  ipAddress: '198.51.100.10:443',
  domain: 'vpn.example.org',
  username: 'alice',
  password: 'secret',
  tlsProfile: 'chrome',
  vpnProtocol: protocol,
  xhttpEnabled: xhttpEnabled,
  xhttpPath: '/api/v2/',
  xhttpPadFrames: xhttpPadFrames,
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

Future<void> _capturePadGolden(
  WidgetTester tester, {
  required ServerData server,
  required String goldenFile,
  double height = 1600,
}) async {
  tester.view.physicalSize = Size(420, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final session = KeyFormSession(page: const KeySectionPage(KeySection.pad));
  addTearDown(session.dispose);

  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      locale: const Locale('ru'),
      supportedLocales: Localization.supportedLocales,
      localizationsDelegates: Localization.localizationDelegates,
      theme: AppTheme(ThemePalette.light).data,
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: ServerDetailsScope.forTest(
          data: server,
          initialData: server,
          routingProfiles: [_profile],
          child: SingleChildScrollView(
            child: RepaintBoundary(
              key: const ValueKey('form-shot'),
              child: ServerDetailsForm(session: session),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);

  await expectLater(
    find.byKey(const ValueKey('key-section-page-pad')),
    matchesGoldenFile('goldens_140/$goldenFile'),
  );
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('golden: CONNECT off (PAD section)', (tester) async {
    await _capturePadGolden(
      tester,
      server: _scenario(name: 'CONNECT off'),
      goldenFile: 'connect_off.png',
      height: 1200,
    );
  });

  testWidgets('golden: CONNECT tls (PAD section)', (tester) async {
    await _capturePadGolden(
      tester,
      server: _scenario(
        name: 'CONNECT tls',
        padMode: PadMode.tls,
        padScheme: 'v=1;tls=64-320/*;hdr=16-96/*;data=16-128/*@20;cap=16384;sbuf=8192;buf=262144',
      ),
      goldenFile: 'connect_tls.png',
    );
  });

  testWidgets('golden: CONNECT h2 (PAD section)', (tester) async {
    await _capturePadGolden(
      tester,
      server: _scenario(
        name: 'CONNECT h2',
        padMode: PadMode.h2,
        padScheme: 'v=1;hdr=16-96/2;data=16-64/4;sbuf=8192;buf=65536',
      ),
      goldenFile: 'connect_h2.png',
    );
  });

  testWidgets('golden: XHTTP NineLives (PAD section)', (tester) async {
    await _capturePadGolden(
      tester,
      server: _scenario(
        name: 'XHTTP',
        xhttpEnabled: true,
        xhttpTlsPad: true,
        padScheme: 'v=1;tls=64-320/8;hdr=16-96/2;cap=16384;sbuf=8192;buf=65536',
        xhttpPadFrames: 4,
      ),
      goldenFile: 'xhttp.png',
    );
  });
}
