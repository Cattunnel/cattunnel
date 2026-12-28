import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/common/utils/routing_profile_utils.dart';
import 'package:trusttunnel/data/model/routing_mode.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_field_source.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_field_details_dialog.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_field_tile.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_form.dart';

Widget _app(Widget child, {bool disableAnimations = false, Locale locale = const Locale('ru')}) => MaterialApp(
  locale: locale,
  supportedLocales: Localization.supportedLocales,
  localizationsDelegates: Localization.localizationDelegates,
  theme: AppTheme(ThemePalette.light).data,
  home: MediaQuery(
    data: MediaQueryData(
      size: const Size(360, 800),
      disableAnimations: disableAnimations,
    ),
    child: Scaffold(body: child),
  ),
);

void main() {
  testWidgets('user source shows word, hand icon, semantics and dialog closable with Escape', (tester) async {
    const meta = KeyFieldMeta(
      label: 'Префикс пути',
      source: KeyFieldSource.user,
      detail: 'Путь HTTP/2 запросов NineLives',
      allowedValues: 'Начинается с /',
      ownerNote: 'Задаётся в ключе или пользователем',
    );

    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => KeyFieldTile(
            meta: meta,
            value: const Text('/custom/'),
            onTap: () => KeyFieldDetailsDialog.show(context, meta: meta),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('изменено'), findsOneWidget);
    expect(find.byIcon(Icons.pan_tool_alt_outlined), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('изменено вами')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('рука|hand', caseSensitive: false)), findsNothing);

    await tester.tap(find.byType(KeyFieldTile));
    await tester.pumpAndSettle();

    expect(find.byType(KeyFieldDetailsDialog), findsOneWidget);
    expect(find.text('Путь HTTP/2 запросов NineLives'), findsOneWidget);
    expect(find.text('Начинается с /'), findsOneWidget);
    expect(find.text('Задаётся в ключе или пользователем'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.byType(KeyFieldDetailsDialog), findsNothing);
  });

  testWidgets('default, key and subscription sources show distinct word and icon', (tester) async {
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            KeyFieldTile(
              meta: const KeyFieldMeta(label: 'Поле 1', source: KeyFieldSource.defaultValue),
              value: const Text('0'),
              onTap: () {},
            ),
            KeyFieldTile(
              meta: const KeyFieldMeta(label: 'Поле 2', source: KeyFieldSource.key),
              value: const Text('4'),
              onTap: () {},
            ),
            KeyFieldTile(
              meta: const KeyFieldMeta(label: 'Поле 3', source: KeyFieldSource.subscription),
              value: const Text('8'),
              onTap: () {},
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('по умолчанию'), findsOneWidget);
    expect(find.byIcon(Icons.tune_outlined), findsOneWidget);

    expect(find.text('из ключа'), findsOneWidget);
    expect(find.byIcon(Icons.vpn_key_rounded), findsOneWidget);

    expect(find.text('из подписки'), findsOneWidget);
    expect(find.byIcon(Icons.bolt_rounded), findsOneWidget);

    expect(find.bySemanticsLabel(RegExp('по умолчанию')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('из ключа')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('из подписки')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('гравировка|подсветка|engraved|lit', caseSensitive: false)), findsNothing);
  });

  testWidgets('C10: English screen-reader semantics for source chips use plain words without icon names', (tester) async {
    await tester.pumpWidget(
      _app(
        locale: const Locale('en'),
        Column(
          children: [
            KeyFieldTile(
              meta: const KeyFieldMeta(label: 'F1', source: KeyFieldSource.defaultValue),
              value: const Text('0'),
              onTap: () {},
            ),
            KeyFieldTile(
              meta: const KeyFieldMeta(label: 'F2', source: KeyFieldSource.key),
              value: const Text('1'),
              onTap: () {},
            ),
            KeyFieldTile(
              meta: const KeyFieldMeta(label: 'F3', source: KeyFieldSource.subscription),
              value: const Text('2'),
              onTap: () {},
            ),
            KeyFieldTile(
              meta: const KeyFieldMeta(label: 'F4', source: KeyFieldSource.user),
              value: const Text('3'),
              onTap: () {},
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel(RegExp('default')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('from key')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('from subscription')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('changed by you')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('hand|engraved|lit', caseSensitive: false)), findsNothing);
  });

  testWidgets('reduced motion opens detail dialog instantly on the next frame', (tester) async {
    const meta = KeyFieldMeta(
      label: 'Режим PAD',
      source: KeyFieldSource.defaultValue,
      detail: 'Режим паддинга соединения',
    );

    await tester.pumpWidget(
      _app(
        disableAnimations: true,
        Builder(
          builder: (context) => KeyFieldTile(
            meta: meta,
            value: const Text('Выключен'),
            onTap: () => KeyFieldDetailsDialog.show(context, meta: meta),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byType(KeyFieldTile));
    await tester.pump();

    expect(find.byType(KeyFieldDetailsDialog), findsOneWidget);
  });

  testWidgets('long non-Latin label and value render without overflow at narrow width', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const meta = KeyFieldMeta(
      label: 'Очень длинное кириллическое название параметра настройки соединения и обхода блокировок 日本語',
      source: KeyFieldSource.subscription,
    );

    await tester.pumpWidget(
      _app(
        KeyFieldTile(
          meta: meta,
          value: const Text(
            'СверхдлинноеЗначениеПараметраБезПробеловДляПроверкиПереполненияСтрокиНаУзкомЭкране',
            softWrap: true,
          ),
          onTap: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('subscription override banner shows hand icon with subscriptionDifferent text', (tester) async {
    final profile = RoutingProfile(
      id: RoutingProfileUtils.defaultRoutingProfileId,
      data: const RoutingProfileData(
        name: 'По умолчанию',
        defaultMode: RoutingMode.vpn,
        bypassRules: [],
        vpnRules: [],
      ),
    );
    const server = ServerData.empty(
      name: 'Сервер подписки',
      ipAddress: '198.51.100.20:443',
      domain: 'example.invalid',
      username: 'user1',
      password: 'secret',
      subscriptionId: 'sub-1',
      subscriptionOverride: true,
      routingProfileId: RoutingProfileUtils.defaultRoutingProfileId,
    );

    await tester.pumpWidget(
      _app(
        ServerDetailsScope.forTest(
          data: server,
          routingProfiles: [profile],
          child: const SingleChildScrollView(child: ServerDetailsForm()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ключ отличается от серверного'), findsOneWidget);
    expect(find.byIcon(Icons.pan_tool_alt_outlined), findsWidgets);
  });
}
