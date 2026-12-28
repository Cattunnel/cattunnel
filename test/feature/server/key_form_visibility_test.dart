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
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_form.dart';

final _defaultProfile = RoutingProfile(
  id: RoutingProfileUtils.defaultRoutingProfileId,
  data: const RoutingProfileData(
    name: 'По умолчанию',
    defaultMode: RoutingMode.vpn,
    bypassRules: [],
    vpnRules: [],
  ),
);

Widget _buildForm({ServerData? data, ServerData? initialData}) {
  final server =
      data ??
      const ServerData.empty(
        name: 'Тестовый сервер',
        ipAddress: '198.51.100.10:443',
        domain: 'example.invalid',
        username: 'user1',
        password: 'secret',
        routingProfileId: RoutingProfileUtils.defaultRoutingProfileId,
      );
  return MaterialApp(
    locale: const Locale('ru'),
    supportedLocales: Localization.supportedLocales,
    localizationsDelegates: Localization.localizationDelegates,
    theme: AppTheme(ThemePalette.light).data,
    home: Scaffold(
      body: ServerDetailsScope.forTest(
        data: server,
        initialData: initialData ?? server,
        routingProfiles: [_defaultProfile],
        child: const SingleChildScrollView(
          child: ServerDetailsForm(),
        ),
      ),
    ),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'tls_profile_auto': 'chrome'}));

  test('KeySection defines all 12 sections in design order', () {
    expect(
      KeySection.values,
      const [
        KeySection.access,
        KeySection.look,
        KeySection.bypass,
        KeySection.nineLives,
        KeySection.pad,
        KeySection.catTail,
        KeySection.pool,
        KeySection.keepalive,
        KeySection.rotation,
        KeySection.dns,
        KeySection.headers,
        KeySection.p2p,
      ],
    );
  });

  testWidgets('first screen shows 5 main rows plus always-visible All key settings without expert mode', (
    tester,
  ) async {
    await tester.pumpWidget(_buildForm());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('key-home-view')), findsOneWidget);
    expect(find.text('Способ подключения'), findsOneWidget);
    expect(find.text('Обход блокировок'), findsOneWidget);
    expect(find.text('Набивка'), findsOneWidget);
    expect(find.text('Что идёт через VPN'), findsOneWidget);
    expect(find.text('Поездки за границу'), findsOneWidget);
    expect(find.text('Все настройки ключа'), findsOneWidget);

    // Expert rows stay inside «Все настройки ключа», not dumped on home.
    expect(find.text('198.51.100.10:443'), findsNothing);
    expect(find.text('Мин. TLS в пуле'), findsNothing);

    // Tap «Все настройки ключа» -> opens the 12 sections list.
    await tester.ensureVisible(find.byKey(const ValueKey('key-all-settings-row')));
    await tester.tap(find.byKey(const ValueKey('key-all-settings-row')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('key-sections-view')), findsOneWidget);
    for (final section in KeySection.values) {
      expect(find.byKey(ValueKey('key-section-${section.name}')), findsOneWidget);
    }

    // Tap «Набивка» -> rows start folded; tapping a row opens it.
    await tester.ensureVisible(find.byKey(const ValueKey('key-section-pad')));
    await tester.tap(find.byKey(const ValueKey('key-section-pad')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('key-section-page-pad')), findsOneWidget);
    expect(find.byKey(const ValueKey('key-row-pad-tech')), findsOneWidget);
    expect(find.byKey(const ValueKey('key-option-pad-tech-PadTech.catWhiskers')), findsNothing);

    await tester.ensureVisible(find.byKey(const ValueKey('key-row-pad-tech')));
    await tester.tap(find.byKey(const ValueKey('key-row-pad-tech')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('key-option-pad-tech-PadTech.catWhiskers')), findsOneWidget);
  });
}
