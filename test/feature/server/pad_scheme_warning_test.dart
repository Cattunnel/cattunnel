import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/common/utils/routing_profile_utils.dart';
import 'package:trusttunnel/data/model/routing_mode.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_form_session.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_form.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';

final _profile = RoutingProfile(
  id: RoutingProfileUtils.defaultRoutingProfileId,
  data: const RoutingProfileData(
    name: 'Default',
    defaultMode: RoutingMode.vpn,
    bypassRules: [],
    vpnRules: [],
  ),
);

ServerData _serverWithScheme(
  String scheme, {
  String padMode = PadMode.tls,
  bool xhttpEnabled = false,
  bool xhttpTlsPad = false,
}) => ServerData.empty(
  name: 'Pad Test',
  ipAddress: 'vpn.example.org:443',
  domain: 'vpn.example.org',
  username: 'alice',
  password: 'secret',
  routingProfileId: RoutingProfileUtils.defaultRoutingProfileId,
  xhttpEnabled: xhttpEnabled,
  transportTuning: TransportTuning(padMode: padMode, padScheme: scheme, xhttpTlsPad: xhttpTlsPad),
);

void main() {
  testWidgets('ctrl rule shows no warning: CatWhiskers itself has ctrl since 19.12', (tester) async {
    const ctrlScheme = 'v=1;tls=64-320/8;ctrl=16-80/*;buf=65536';
    const dataOnlyScheme = 'v=1;tls=64-320/8;data=16-64/4;buf=65536';
    const catWhiskersScheme = 'v=1;tls=64-320/*;hdr=16-96/*;data=16-128/*@20;cap=16384;sbuf=8192;buf=262144';

    await tester.binding.setSurfaceSize(const Size(380, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Future<void> pumpScheme(String scheme) async {
      final session = KeyFormSession(
        page: const KeySectionPage(KeySection.pad),
        openRows: const {'pad-scheme'},
      )..padCustomPicked = true;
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
              data: _serverWithScheme(scheme),
              initialData: _serverWithScheme(scheme),
              routingProfiles: [_profile],
              child: SingleChildScrollView(child: ServerDetailsForm(session: session)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpScheme(ctrlScheme);
    expect(find.byKey(const Key('pad_scheme_ctrl_data_warning')), findsNothing);
    expect(find.textContaining('0.68'), findsNothing);

    await pumpScheme(dataOnlyScheme);
    expect(find.byKey(const Key('pad_scheme_ctrl_data_warning')), findsNothing);

    await pumpScheme(catWhiskersScheme);
    expect(find.byKey(const Key('pad_scheme_ctrl_data_warning')), findsNothing);
  });

  testWidgets('C9: warns when TLS record padding is enabled with empty scheme (CONNECT tls and XHTTP 0x74)', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(380, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Future<void> pumpData(ServerData data) async {
      final session = KeyFormSession(
        page: const KeySectionPage(KeySection.pad),
        openRows: const {'pad-scheme'},
      )..padCustomPicked = true;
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
              data: data,
              initialData: data,
              routingProfiles: [_profile],
              child: SingleChildScrollView(child: ServerDetailsForm(session: session)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // CONNECT tls + empty scheme -> amber warning shown.
    await pumpData(_serverWithScheme(''));
    expect(find.byKey(const Key('pad_scheme_tls_empty_warning')), findsOneWidget);

    // XHTTP + xhttpTlsPad=true + empty scheme -> amber warning shown.
    await pumpData(_serverWithScheme('', padMode: PadMode.off, xhttpEnabled: true, xhttpTlsPad: true));
    expect(find.byKey(const Key('pad_scheme_tls_empty_warning')), findsOneWidget);

    // CONNECT tls + non-empty scheme -> hidden.
    await pumpData(_serverWithScheme('v=1;tls=64-320/*;hdr=16-96/*;data=16-128/*@20;cap=16384;sbuf=8192;buf=262144'));
    expect(find.byKey(const Key('pad_scheme_tls_empty_warning')), findsNothing);

    // CONNECT h2 + empty scheme -> hidden (h2 falls back to legacy shaper).
    await pumpData(_serverWithScheme('', padMode: PadMode.h2));
    expect(find.byKey(const Key('pad_scheme_tls_empty_warning')), findsNothing);
  });
}
