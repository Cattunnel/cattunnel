import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/appearance_preferences.dart';
import 'package:trusttunnel/data/model/routing_mode.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/server_sort_option.dart';
import 'package:trusttunnel/data/model/subscription_data.dart';
import 'package:trusttunnel/data/model/vpn_log.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/data/repository/auto_connect_on_launch_settings_repository.dart';
import 'package:trusttunnel/data/repository/connection_notifications_settings_repository.dart';
import 'package:trusttunnel/data/repository/routing_repository.dart';
import 'package:trusttunnel/data/repository/server_repository.dart';
import 'package:trusttunnel/data/repository/server_sort_preference_repository.dart';
import 'package:trusttunnel/data/repository/subscription_repository.dart';
import 'package:trusttunnel/data/repository/vpn_repository.dart';
import 'package:trusttunnel/di/model/dependency_factory.dart';
import 'package:trusttunnel/di/model/repository_factory.dart';
import 'package:trusttunnel/di/widgets/dependency_scope.dart';
import 'package:trusttunnel/feature/routing/routing/widgets/routing_screen.dart';
import 'package:trusttunnel/feature/routing/routing/widgets/scope/routing_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_form.dart';
import 'package:trusttunnel/feature/server/servers/widget/cozy/cozy_server_picker.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/server_latency_scope.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope.dart';
import 'package:trusttunnel/feature/server/servers/widget/servers_screen.dart';
import 'package:trusttunnel/feature/settings/appearance/appearance_screen.dart';
import 'package:trusttunnel/feature/settings/settings/settings_screen.dart';
import 'package:trusttunnel/feature/traffic/traffic_style.dart';
import 'package:trusttunnel/feature/vpn/widgets/vpn_badge_hint.dart';
import 'package:trusttunnel/feature/vpn/widgets/vpn_scope.dart';
import 'package:trusttunnel/widgets/aero/aero_scene.dart' show AeroPhase;
import 'package:trusttunnel/widgets/aero/aero_widgets.dart' show AeroClock;
import 'package:trusttunnel/widgets/custom_app_bar.dart';
import 'package:trusttunnel/widgets/scaffold_wrapper.dart';
import 'package:trusttunnel/widgets/scenes/plate_navigation_bar.dart';
import 'package:trusttunnel/widgets/scenes/plate_style.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';
import 'package:vpn_plugin/platform_api.g.dart' as p;

import 'plate_screens_test.dart' show loadPlateFonts, plateTheme;

/// The app's own pages in «Купе», «Приёмник» and «Аэро 2», for people to look
/// at: qa/plates/pages/.
const _out = 'qa/plates/pages';
const _only = String.fromEnvironment('PLATE_LOOK');

ServerData _data(String name, int i) => ServerData.empty(
  name: name,
  ipAddress: '198.51.100.${10 + i}:443',
  domain: 'vpn$i.example.org',
  username: 'u',
  password: 'p',
  routingProfileId: 'default',
);

final _servers = [
  for (final (i, name) in const [
    'Рейкьявик',
    'Осло',
    'Лиссабон, запасной сервер с длинным именем',
    'Каир',
    'Киото',
    'Лунная база',
  ].indexed)
    Server(id: '$i', serverData: _data(name, i), favorite: i == 1),
];

final _profiles = [
  for (final (i, name) in const ['По умолчанию', 'Только заблокированное', 'Дом'].indexed)
    RoutingProfile(
      id: i == 0 ? 'default' : '$i',
      data: RoutingProfileData(
        name: name,
        defaultMode: i == 1 ? RoutingMode.bypass : RoutingMode.vpn,
        bypassRules: const ['example.org'],
        vpnRules: const [],
      ),
    ),
];

class _Vpn implements VpnRepository {
  @override
  Future<Stream<VpnState>> listenToStates() async => const Stream<VpnState>.empty();
  @override
  Future<Stream<VpnLog>> listenToLogs() async => const Stream<VpnLog>.empty();
  @override
  Stream<ConnectFailure> get connectFailures => const Stream<ConnectFailure>.empty();
  @override
  Stream<NetDiagnostic> get netDiagnostics => const Stream<NetDiagnostic>.empty();
  @override
  Stream<int> get tunnelPings => const Stream<int>.empty();
  @override
  Future<VpnState> requestState() async => VpnState.disconnected;
  @override
  Future<p.AppProxyInfo?> getAppProxyInfo() async => null;
  @override
  Future<void> stop() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _Dependencies implements DependencyFactory {
  @override
  final SharedPreferences sharedPreferences;

  _Dependencies(this.sharedPreferences);

  @override
  ThemeData plateThemeData(PlateLook look, {required bool night}) => plateTheme(look, night: night);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Notifications implements ConnectionNotificationsSettingsRepository {
  @override
  Future<bool> isEnabled() async => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _ServerRepository implements ServerRepository {
  final List<Server> servers;

  _ServerRepository(this.servers);

  @override
  Future<List<Server>> getAllServers() async => servers;
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _RoutingRepository implements RoutingRepository {
  @override
  Future<List<RoutingProfile>> getAllProfiles() async => _profiles;
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _Subscriptions implements SubscriptionRepository {
  @override
  Future<List<SubscriptionData>> getAllSubscriptions() async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _Sort implements ServerSortPreferenceRepository {
  @override
  Future<ServerSortOption> getValue() async => ServerSortOption.values.first;
  @override
  Future<void> setValue(ServerSortOption option) async {}
}

class _AutoConnect implements AutoConnectOnLaunchSettingsRepository {
  @override
  Future<bool> isEnabled() async => false;
  @override
  Future<String?> getLastServerId() async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _Repositories implements RepositoryFactory {
  @override
  final ServerRepository serverRepository;

  _Repositories(List<Server> servers) : serverRepository = _ServerRepository(servers);

  @override
  final VpnRepository vpnRepository = _Vpn();
  @override
  final ConnectionNotificationsSettingsRepository connectionNotificationsSettingsRepository = _Notifications();
  @override
  final RoutingRepository routingRepository = _RoutingRepository();
  @override
  final SubscriptionRepository subscriptionRepository = _Subscriptions();
  @override
  final ServerSortPreferenceRepository serverSortPreferenceRepository = _Sort();
  @override
  final AutoConnectOnLaunchSettingsRepository autoConnectOnLaunchSettingsRepository = _AutoConnect();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Widget _shell(Widget page, {required int tab, required bool wide}) => Builder(
  builder: (context) {
    const tabs = [
      (Icons.dns_rounded, 'Серверы'),
      (Icons.alt_route_rounded, 'Роутинг'),
      (Icons.tune_rounded, 'Настройки'),
    ];

    return Scaffold(
      primary: false,
      extendBody: context.plateLook == PlateLook.aero2,
      body: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PlateNavigationRail(selectedIndex: tab, onDestinationSelected: (_) {}, destinations: tabs),
                Expanded(child: page),
              ],
            )
          : page,
      bottomNavigationBar: wide
          ? null
          : PlateNavigationBar(selectedIndex: tab, onDestinationSelected: (_) {}, destinations: tabs),
    );
  },
);

/// Controls that live on pages which need the engine or the database.
class _Controls extends StatelessWidget {
  const _Controls();

  @override
  Widget build(BuildContext context) => ScaffoldWrapper(
    child: Scaffold(
      appBar: const CustomAppBar(title: 'Статистика'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TrafficSegments(items: const [(0, 'День'), (1, 'Неделя'), (2, 'Месяц')], selected: 1, onChanged: (_) {}),
          const SizedBox(height: 12),
          TrafficCard(
            child: Row(
              children: [
                for (final color in TrafficStyle.of(context).palette)
                  Expanded(
                    child: Container(height: 70, margin: const EdgeInsets.all(3), color: color),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const VpnBadgeHint(),
          const SizedBox(height: 12),
          SwitchListTile(value: true, onChanged: (_) {}, title: const Text('Включено')),
          SwitchListTile(value: false, onChanged: (_) {}, title: const Text('Выключено')),
          Slider(value: 0.4, onChanged: (_) {}),
          const TextField(
            decoration: InputDecoration(labelText: 'Адрес сервера', hintText: 'vpn.example.org'),
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: () {}, child: const Text('Сохранить')),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () {}, child: const Text('Проверить')),
          TextButton(onPressed: () {}, child: const Text('Отмена')),
        ],
      ),
    ),
  );
}

void main() {
  late SharedPreferences preferences;
  setUpAll(() async {
    await loadPlateFonts();
    SharedPreferences.setMockInitialValues({'vpn_badge_hint_dismissed': false});
    preferences = await SharedPreferences.getInstance();
  });
  tearDown(() {
    VpnBadgeHintState.unvalidated.value = false;
    AppearancePreferences.style.value = AppStyle.cozy;
  });

  Future<void> shot(
    WidgetTester tester,
    String name,
    Widget page, {
    required PlateLook look,
    required bool night,
    int tab = 2,
    Size size = const Size(412, 915),
    List<Server>? servers,
    double scale = 1,
    Future<void> Function(BuildContext context)? open,
  }) async {
    final wide = size.width > 700;
    final repositories = _Repositories(servers ?? _servers);
    AeroClock.phase.value = night ? AeroPhase.night : AeroPhase.day;
    await tester.binding.setSurfaceSize(size);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const Key('shot'),
        child: MediaQuery(
          data: MediaQueryData(
            size: size,
            devicePixelRatio: 2,
            padding: const EdgeInsets.only(top: 28),
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: DependencyScope(
            key: ValueKey(name),
            dependenciesFactory: _Dependencies(preferences),
            repositoryFactory: repositories,
            child: VpnScope(
              appWindowController: null,
              vpnRepository: repositories.vpnRepository,
              child: ServersScope(
                child: ServerLatencyScope(
                  child: RoutingScope(
                    child: MaterialApp(
                      locale: const Locale('ru'),
                      supportedLocales: Localization.supportedLocales,
                      localizationsDelegates: Localization.localizationDelegates,
                      theme: plateTheme(look, night: night),
                      themeAnimationDuration: Duration.zero,
                      debugShowCheckedModeBanner: false,
                      home: _shell(page, tab: tab, wide: wide),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    if (open != null) {
      unawaited(open(tester.element(find.byType(PlateNavigationBar))));
    }
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(tester.takeException(), isNull, reason: name);
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1.5);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('$_out/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  for (final look in PlateLook.values) {
    if (_only.isNotEmpty && look.name != _only) continue;
    testWidgets('${look.name}: the other pages', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      debugDisableShadows = false;
      AppearancePreferences.style.value = AppStyle.values.byName(look.name);
      VpnBadgeHintState.unvalidated.value = true;
      for (final night in [false, true]) {
        final when = '${look.name}_${night ? 'night' : 'day'}';
        Future<void> page(
          String name,
          Widget page, {
          int tab = 2,
          Size size = const Size(412, 915),
          List<Server>? servers,
          double scale = 1,
          Future<void> Function(BuildContext context)? open,
        }) => shot(
          tester,
          '${when}_$name',
          page,
          look: look,
          night: night,
          tab: tab,
          size: size,
          servers: servers,
          scale: scale,
          open: open,
        );

        const wide = Size(1280, 800), tablet = Size(800, 1280);
        await page('settings', const SettingsScreen());
        await page('appearance', const AppearanceScreen());
        await page('controls', const _Controls());
        await page('routing', const RoutingScreen(), tab: 1);
        await page('servers', const ServersScreen(), tab: 0);
        await page('empty', const ServersScreen(), tab: 0, servers: const []);
        await page(
          'picker',
          const ServersScreen(),
          tab: 0,
          open: (context) => CozyServerPicker.show(context, currentId: '0', onOpenDetails: (_) {}),
        );
        await page(
          'key',
          ScaffoldWrapper(
            child: Scaffold(
              appBar: const CustomAppBar(title: 'Рейкьявик'),
              body: ServerDetailsScope.forTest(
                data: _servers.first.serverData,
                initialData: _servers.first.serverData,
                routingProfiles: _profiles,
                child: const SingleChildScrollView(child: ServerDetailsForm()),
              ),
            ),
          ),
          tab: 0,
        );
        await page('wide_servers', const ServersScreen(), tab: 0, size: wide);
        await page('wide_settings', const SettingsScreen(), size: wide);
        await page('tablet_servers', const ServersScreen(), tab: 0, size: tablet);
        await page('tablet_empty', const ServersScreen(), tab: 0, size: tablet, servers: const []);
        if (!night) await page('settings_big', const SettingsScreen(), size: const Size(360, 740), scale: 1.6);
      }
      await tester.binding.setSurfaceSize(null);
      debugDefaultTargetPlatformOverride = null;
      debugDisableShadows = true;
    });
  }
}
