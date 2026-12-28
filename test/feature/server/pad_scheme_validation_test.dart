import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/common/utils/routing_profile_utils.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/feature/server/server_details/domain/service/server_details_service.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/pad_scheme_editor.dart';
import 'package:vpn_plugin/domain/pad_scheme.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';

ServerData _serverWithScheme(String scheme, {String padMode = PadMode.tls}) => ServerData(
  name: 'ValidServer',
  ipAddress: '198.51.100.10:443',
  domain: 'vpn.example.org',
  username: 'alice',
  password: 'secret',
  vpnProtocol: VpnProtocol.http2,
  dnsServers: const [],
  routingProfileId: RoutingProfileUtils.defaultRoutingProfileId,
  ipv6: true,
  transportTuning: TransportTuning(padMode: padMode, padScheme: scheme),
  transportLimits: TransportTuning(padMode: padMode, padScheme: scheme),
);

void main() {
  final service = ServerDetailsServiceImpl();

  test('C2: validateData accepts valid CatWhiskers and legacy schemes', () {
    expect(
      service.validateData(
        data: _serverWithScheme('v=1;tls=64-320/8;hdr=16-96/2;cap=16384;sbuf=8192;buf=65536'),
      ),
      isEmpty,
    );
    expect(
      service.validateData(
        data: _serverWithScheme('v=1;tls=64-320/*;hdr=16-96/*;data=16-128/*@20;cap=16384;sbuf=8192;buf=262144'),
      ),
      isEmpty,
    );
  });

  test('C2: validateData rejects constant non-zero padding (min == max > 0) and out-of-bounds rules', () {
    const invalidSchemes = [
      // min == max > 0 forbidden
      'v=1;tls=100-100/8;buf=65536',
      // min > max
      'v=1;tls=300-100/8;buf=65536',
      // tls max > 2048
      'v=1;tls=64-2049/8;buf=65536',
      // tls count > 16 (and not *)
      'v=1;tls=64-320/17;buf=65536',
      // hdr max > 256
      'v=1;hdr=16-257/2;buf=65536',
      // hdr count > 64
      'v=1;hdr=16-96/65;buf=65536',
      // ctrl max > 512
      'v=1;ctrl=16-513/2;buf=65536',
      // data max > 1024
      'v=1;data=16-1025/2;buf=65536',
      // prob @0 and @101
      'v=1;data=16-64/4@0;buf=65536',
      'v=1;data=16-64/4@101;buf=65536',
      // cap out of range (not 0 and not 1024..16384)
      'v=1;tls=64-320/8;cap=512;buf=65536',
      'v=1;tls=64-320/8;cap=16385;buf=65536',
      // sbuf > 65536
      'v=1;tls=64-320/8;sbuf=65537;buf=65536',
      // buf > 1048576
      'v=1;tls=64-320/8;buf=1048577',
      // missing version
      'tls=64-320/8;buf=65536',
    ];

    for (final scheme in invalidSchemes) {
      final errors = service.validateData(data: _serverWithScheme(scheme));
      expect(errors, isNotEmpty, reason: 'Expected validation error for scheme: $scheme');
    }
  });

  testWidgets('Ч3: PadSchemeEditor shows read-only summary, parses/builds fields, flags min==max>0, supports Paste string', (
    tester,
  ) async {
    const initial = 'v=1;tls=64-320/8;hdr=16-96/2;cap=16384;sbuf=8192;buf=65536';
    var current = initial;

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
            body: SingleChildScrollView(
              child: PadSchemeEditor(
                rawScheme: current,
                h2Only: false,
                onChanged: (next) => setState(() => current = next),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Summary shows canonical string.
    expect(find.byKey(const ValueKey('pad-scheme-summary')), findsOneWidget);
    expect(find.text(initial), findsOneWidget);

    // Toggle "All (*)" on tls rule -> canonical string updates to tls=64-320/*.
    await tester.tap(find.byKey(const ValueKey('pad-rule-tls-all')));
    await tester.pumpAndSettle();
    expect(current, 'v=1;tls=64-320/*;hdr=16-96/2;cap=16384;sbuf=8192;buf=65536');
    expect(PadScheme.parse(current).scheme!.toCanonicalString(), current);

    // Set tls min = 320 (min == max > 0) -> error shown next to tls rule!
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('pad-rule-tls-min')), matching: find.byType(TextField)),
      '320',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pad-rule-tls-error')), findsOneWidget);

    // Open "Paste string" dialog and apply wildcard scheme.
    const pasted = 'v=1;tls=64-320/*;hdr=16-96/*;data=16-128/*@20;cap=16384;sbuf=8192;buf=262144';
    await tester.tap(find.byKey(const ValueKey('pad-scheme-paste-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pad-scheme-paste-dialog')), findsOneWidget);
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('pad-scheme-paste-input')), matching: find.byType(TextField)),
      pasted,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pad-scheme-paste-apply')));
    await tester.pumpAndSettle();
    expect(current, pasted);
    expect(find.byKey(const ValueKey('pad-rule-tls-error')), findsNothing);
  });

  testWidgets('Ч3: PadSchemeEditor in h2Only mode hides tls, ctrl, cap while preserving them', (tester) async {
    const initial = 'v=1;tls=64-320/8;hdr=16-96/2;cap=16384;sbuf=8192;buf=65536';
    var current = initial;

    await tester.binding.setSurfaceSize(const Size(420, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: Localization.supportedLocales,
        localizationsDelegates: Localization.localizationDelegates,
        theme: AppTheme(ThemePalette.light).data,
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: SingleChildScrollView(
              child: PadSchemeEditor(
                rawScheme: current,
                h2Only: true,
                onChanged: (next) => setState(() => current = next),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('pad-rule-tls')), findsNothing);
    expect(find.byKey(const ValueKey('pad-rule-ctrl')), findsNothing);
    expect(find.byKey(const ValueKey('pad-scheme-cap')), findsNothing);
    expect(find.byKey(const ValueKey('pad-rule-hdr')), findsOneWidget);
    expect(find.byKey(const ValueKey('pad-rule-data')), findsOneWidget);
    expect(find.byKey(const ValueKey('pad-scheme-sbuf')), findsOneWidget);
    expect(find.byKey(const ValueKey('pad-scheme-buf')), findsOneWidget);

    // Toggling data on keeps hidden tls and cap intact!
    await tester.tap(find.byKey(const ValueKey('pad-rule-data-toggle')));
    await tester.pumpAndSettle();
    expect(current, contains('tls=64-320/8'));
    expect(current, contains('cap=16384'));
    expect(current, contains('data=16-128/4'));
  });

  test('Ч4: validateData checks XHTTP PAD 0x06 bounds from vpn.h:180-186', () {
    ServerData xhttpServer({int frames = 4, int minB = 16, int maxB = 128, int budget = 4096}) => ServerData(
      name: 'XhttpPad',
      ipAddress: '198.51.100.10:443',
      domain: 'vpn.example.org',
      username: 'alice',
      password: 'secret',
      vpnProtocol: VpnProtocol.http2,
      dnsServers: const [],
      routingProfileId: RoutingProfileUtils.defaultRoutingProfileId,
      ipv6: true,
      xhttpEnabled: true,
      xhttpPadFrames: frames,
      xhttpPadMinBytes: minB,
      xhttpPadMaxBytes: maxB,
      xhttpPadBudget: budget,
    );

    expect(service.validateData(data: xhttpServer()), isEmpty);
    expect(service.validateData(data: xhttpServer(frames: 64, minB: 0, maxB: 1024, budget: 65536)), isEmpty);
    expect(service.validateData(data: xhttpServer(frames: 65)), isNotEmpty);
    expect(service.validateData(data: xhttpServer(minB: 200, maxB: 100)), isNotEmpty);
    expect(service.validateData(data: xhttpServer(maxB: 1025)), isNotEmpty);
    expect(service.validateData(data: xhttpServer(budget: 65537)), isNotEmpty);
  });

  testWidgets('C4: PadSchemeEditor labels CatWhiskers preset vs custom scheme', (tester) async {
    Future<void> pump(String raw, {Locale locale = const Locale('ru')}) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          supportedLocales: Localization.supportedLocales,
          localizationsDelegates: Localization.localizationDelegates,
          theme: AppTheme(ThemePalette.light).data,
          home: Scaffold(
            body: SingleChildScrollView(
              child: PadSchemeEditor(
                rawScheme: raw,
                h2Only: false,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pump(PadScheme.catWhiskersScheme);
    expect(find.byKey(const ValueKey('pad-scheme-preset-label')), findsOneWidget);
    expect(find.text('Строка как у CatWhiskers'), findsOneWidget);

    await pump('v=1;tls=64-320/8;hdr=16-96/2;cap=16384;sbuf=8192;buf=65536');
    expect(find.text('Строка своя'), findsOneWidget);

    await pump(PadScheme.catWhiskersScheme, locale: const Locale('en'));
    expect(find.text('Same string as CatWhiskers'), findsOneWidget);

    await pump('v=1;tls=64-320/8;buf=65536', locale: const Locale('en'));
    expect(find.text('Custom string'), findsOneWidget);

    await pump('');
    expect(find.byKey(const ValueKey('pad-scheme-preset-label')), findsNothing);
  });
}
