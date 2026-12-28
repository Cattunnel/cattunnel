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

final _profile = RoutingProfile(
  id: RoutingProfileUtils.defaultRoutingProfileId,
  data: const RoutingProfileData(
    name: 'По умолчанию',
    defaultMode: RoutingMode.vpn,
    bypassRules: [],
    vpnRules: [],
  ),
);

Widget _buildHeadersSection(KeyFormSession session, {bool xhttpEnabled = false}) {
  final server = ServerData.empty(
    name: 'Сервер',
    ipAddress: '198.51.100.30:443',
    domain: 'example.invalid',
    username: 'user1',
    password: 'secret',
    xhttpEnabled: xhttpEnabled,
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
        routingProfiles: [_profile],
        child: SingleChildScrollView(child: ServerDetailsForm(session: session)),
      ),
    ),
  );
}

void main() {
  testWidgets('Headers section has no editable text fields, shows lock icons and honest read-only note', (
    tester,
  ) async {
    final session = KeyFormSession(page: const KeySectionPage(KeySection.headers));
    addTearDown(session.dispose);

    await tester.pumpWidget(_buildHeadersSection(session));
    await tester.pumpAndSettle();

    final headersSection = find.byKey(const ValueKey('key-section-page-headers'));
    expect(headersSection, findsOneWidget);

    expect(find.descendant(of: headersSection, matching: find.byType(EditableText)), findsNothing);
    expect(find.descendant(of: headersSection, matching: find.byType(TextField)), findsNothing);
    expect(find.descendant(of: headersSection, matching: find.byIcon(Icons.lock_outline)), findsWidgets);
    expect(find.descendant(of: headersSection, matching: find.textContaining('только просмотр')), findsWidgets);

    // Fixed CONNECT browser headers from engine utils.cpp.
    expect(find.descendant(of: headersSection, matching: find.text('accept')), findsOneWidget);
    expect(find.descendant(of: headersSection, matching: find.text('sec-ch-ua')), findsOneWidget);
    expect(find.descendant(of: headersSection, matching: find.text('priority')), findsOneWidget);
  });

  testWidgets('NineLives mode shows fixed XHTTP engine headers from utils.cpp and http2_upstream.cpp', (
    tester,
  ) async {
    final session = KeyFormSession(page: const KeySectionPage(KeySection.headers));
    addTearDown(session.dispose);

    await tester.pumpWidget(_buildHeadersSection(session, xhttpEnabled: true));
    await tester.pumpAndSettle();

    final headersSection = find.byKey(const ValueKey('key-section-page-headers'));
    expect(find.descendant(of: headersSection, matching: find.byType(EditableText)), findsNothing);
    expect(find.descendant(of: headersSection, matching: find.text('cache-control')), findsOneWidget);
    expect(find.descendant(of: headersSection, matching: find.text('content-type')), findsOneWidget);
    expect(find.descendant(of: headersSection, matching: find.text('x-xhttp-version')), findsOneWidget);
  });
}
