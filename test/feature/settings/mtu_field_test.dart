import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/common/utils/tunnel_http_client.dart';
import 'package:trusttunnel/data/datasources/local_sources/mtu_settings_datasource_impl.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/vpn_log.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/data/repository/auto_connect_on_launch_settings_repository.dart';
import 'package:trusttunnel/data/repository/chain_repository.dart';
import 'package:trusttunnel/data/repository/connection_notifications_settings_repository.dart';
import 'package:trusttunnel/data/repository/kill_switch_settings_repository.dart';
import 'package:trusttunnel/data/repository/launch_at_login_repository.dart';
import 'package:trusttunnel/data/repository/mtu_settings_repository.dart';
import 'package:trusttunnel/data/repository/open_main_window_on_login_repository.dart';
import 'package:trusttunnel/data/repository/ru_services_settings_repository.dart';
import 'package:trusttunnel/data/repository/server_repository.dart';
import 'package:trusttunnel/data/repository/server_test_timeout_repository.dart';
import 'package:trusttunnel/data/repository/vpn_repository.dart';
import 'package:trusttunnel/di/model/dependency_factory.dart';
import 'package:trusttunnel/di/model/repository_factory.dart';
import 'package:trusttunnel/di/widgets/dependency_scope.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope.dart';
import 'package:trusttunnel/feature/settings/launch_and_connection/widgets/launch_and_connection_screen.dart';
import 'package:trusttunnel/feature/settings/launch_and_connection/widgets/scope/launch_and_connection_scope.dart';
import 'package:trusttunnel/feature/vpn/widgets/vpn_scope.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';
import 'package:vpn_plugin/platform_api.g.dart' as p;

class _Servers implements ServerRepository {
  @override
  Future<List<Server>> getAllServers() async => [
    Server(
      id: 's1',
      serverData: const ServerData.empty(name: 'srv', ipAddress: '1.2.3.4:443').copyWith(selected: true),
    ),
  ];
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('${i.memberName}');
}

class _Launch implements LaunchAtLoginRepository {
  @override
  dynamic noSuchMethod(Invocation i) => Future<bool>.value(false);
}

class _OpenMain implements OpenMainWindowOnLoginRepository {
  @override
  dynamic noSuchMethod(Invocation i) => Future<bool>.value(false);
}

class _Auto implements AutoConnectOnLaunchSettingsRepository {
  @override
  dynamic noSuchMethod(Invocation i) => Future<bool>.value(false);
}

class _Kill implements KillSwitchSettingsRepository {
  @override
  dynamic noSuchMethod(Invocation i) => Future<bool>.value(false);
}

class _Notif implements ConnectionNotificationsSettingsRepository {
  @override
  dynamic noSuchMethod(Invocation i) => Future<bool>.value(false);
}

class _Ru implements RuServicesSettingsRepository {
  @override
  dynamic noSuchMethod(Invocation i) => Future<bool>.value(false);
}

class _Timeout implements ServerTestTimeoutRepository {
  @override
  dynamic noSuchMethod(Invocation i) => Future<int>.value(5);
}

class _Vpn implements VpnRepository {
  @override
  Future<p.AppProxyInfo?> getAppProxyInfo() async => null;
  _Vpn(this.state);
  final VpnState state;
  @override
  Future<Stream<VpnState>> listenToStates() async => Stream<VpnState>.value(state);
  @override
  Future<Stream<VpnLog>> listenToLogs() async => const Stream<VpnLog>.empty();
  @override
  Stream<ConnectFailure> get connectFailures => const Stream<ConnectFailure>.empty();
  @override
  Stream<NetDiagnostic> get netDiagnostics => const Stream<NetDiagnostic>.empty();
  @override
  Stream<int> get tunnelPings => const Stream<int>.empty();
  @override
  Stream<String> get p2pAddresses => const Stream<String>.empty();
  @override
  Stream<ChainHopState> get hopStates => const Stream<ChainHopState>.empty();
  @override
  Stream<ChainHopFailure> get hopFailures => const Stream<ChainHopFailure>.empty();
  @override
  Future<VpnState> requestState() async => state;
  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

class _Deps implements DependencyFactory {
  _Deps(this.sharedPreferences);
  @override
  final SharedPreferences sharedPreferences;
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('${i.memberName}');
}

class _Chains implements ChainRepository {
  @override
  Future<List<Never>> getAllChains() async => const [];
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('${i.memberName}');
}

class _Repos implements RepositoryFactory {
  _Repos(this.mtuSettingsRepository);
  @override
  final MtuSettingsRepository mtuSettingsRepository;
  @override
  final launchAtLoginRepository = _Launch();
  @override
  final openMainWindowOnLoginRepository = _OpenMain();
  @override
  final serverRepository = _Servers();
  @override
  final chainRepository = _Chains();
  @override
  final autoConnectOnLaunchSettingsRepository = _Auto();
  @override
  final killSwitchSettingsRepository = _Kill();
  @override
  final connectionNotificationsSettingsRepository = _Notif();
  @override
  final ruServicesSettingsRepository = _Ru();
  @override
  final serverTestTimeoutRepository = _Timeout();
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('${i.memberName}');
}

const _reconnecting = 'Сохранено. Переподключаюсь, чтобы применить 🐾';

Finder get _field => find.byType(EditableText).first;

String _shown(WidgetTester tester) => tester.widget<EditableText>(_field).controller.text;

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Future<SharedPreferences> _pump(WidgetTester tester, {int? saved, VpnState vpn = VpnState.disconnected}) async {
  SharedPreferences.setMockInitialValues({'mtu_size': ?saved});
  final prefs = await SharedPreferences.getInstance();
  await tester.binding.setSurfaceSize(const Size(420, 3000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final repos = _Repos(MtuSettingsRepositoryImpl(dataSource: MtuSettingsDataSourceImpl(preferences: prefs)));
  await tester.pumpWidget(
    DependencyScope(
      dependenciesFactory: _Deps(prefs),
      repositoryFactory: repos,
      child: VpnScope(
        appWindowController: null,
        vpnRepository: _Vpn(vpn),
        child: ServersScope(
          child: MaterialApp(
            locale: const Locale('ru'),
            supportedLocales: Localization.supportedLocales,
            localizationsDelegates: Localization.localizationDelegates,
            theme: AppTheme(ThemePalette.light).data,
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const LaunchAndConnectionScope(child: LaunchAndConnectionScreen()),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await _open(tester);

  return prefs;
}

void main() {
  // On Linux the connected state needs no notification plugin.
  final linux = TargetPlatformVariant.only(TargetPlatform.linux);
  tearDown(TunnelHttpRouter.reset);

  testWidgets('shows the saved MTU when the screen opens', (tester) async {
    await _pump(tester, saved: 1280);
    expect(_shown(tester), '1280');
  }, variant: linux);

  testWidgets('reconnects once the edit is finished, not on every digit', (tester) async {
    final prefs = await _pump(tester, vpn: VpnState.connected);
    await tester.enterText(_field, '900');
    await tester.enterText(_field, '1280');
    await tester.pumpAndSettle();
    expect(find.text(_reconnecting), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(_reconnecting), findsOneWidget);
    expect(prefs.getInt('mtu_size'), 1280);
    expect(_shown(tester), '1280');
  }, variant: linux);

  testWidgets('leaving the screen with the keyboard open also reconnects', (tester) async {
    await _pump(tester, vpn: VpnState.connected);
    await tester.enterText(_field, '1280');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(_reconnecting), findsOneWidget);
  }, variant: linux);

  testWidgets('does not reconnect while disconnected', (tester) async {
    await _pump(tester);
    await tester.enterText(_field, '1280');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(_reconnecting), findsNothing);
  }, variant: linux);

  testWidgets('opening and closing the field unchanged keeps the connection', (tester) async {
    await _pump(tester, saved: 1280, vpn: VpnState.connected);
    await tester.showKeyboard(_field);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(_reconnecting), findsNothing);
  }, variant: linux);

  testWidgets('an invalid value restores the one before the edit', (tester) async {
    final prefs = await _pump(tester, saved: 1400, vpn: VpnState.connected);
    await tester.enterText(_field, '900');
    await tester.enterText(_field, '9000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(prefs.getInt('mtu_size'), 1400);
    expect(_shown(tester), '1400');
    expect(find.text(_reconnecting), findsNothing);
  }, variant: linux);
}
