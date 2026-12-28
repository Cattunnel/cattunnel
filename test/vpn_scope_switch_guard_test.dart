import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/vpn_configuration_log_level.dart';
import 'package:trusttunnel/data/model/vpn_log.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/data/repository/connection_notifications_settings_repository.dart';
import 'package:trusttunnel/data/repository/vpn_repository.dart';
import 'package:trusttunnel/di/model/dependency_factory.dart';
import 'package:trusttunnel/di/model/repository_factory.dart';
import 'package:trusttunnel/di/widgets/dependency_scope.dart';
import 'package:trusttunnel/feature/vpn/domain/switch_guard.dart';
import 'package:trusttunnel/feature/vpn/models/vpn_controller.dart';
import 'package:trusttunnel/feature/vpn/widgets/vpn_scope.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';
import 'package:vpn_plugin/platform_api.g.dart' as p;

/// The order of guard and engine calls.
final _calls = <String>[];

class _RecordingVpnRepository implements VpnRepository {
  // ignore: close_sinks
  final states = StreamController<VpnState>.broadcast();

  @override
  Future<void> start({
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) async {
    _calls.add('start');
  }

  @override
  Future<void> startChain({
    required Server firstServer,
    List<String> firstHopAddresses = const [],
    required Server server,
    bool secondHopPadOff = false,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) async {}
  @override
  Stream<String> get p2pAddresses => const Stream<String>.empty();
  @override
  Stream<ChainHopState> get hopStates => const Stream<ChainHopState>.empty();
  @override
  Stream<ChainHopFailure> get hopFailures => const Stream<ChainHopFailure>.empty();
  @override
  Future<Stream<VpnState>> listenToStates() async => states.stream;
  @override
  Future<void> updateConfiguration({
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) async {}
  @override
  Future<void> deleteConfiguration() async {}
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
  Future<void> stop() async {
    _calls.add('stop');
  }
}

class _FakeDependencyFactory implements DependencyFactory {
  @override
  late SharedPreferences sharedPreferences;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeConnNotif extends ConnectionNotificationsSettingsRepository {
  @override
  Future<bool> isEnabled() async => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeRepositoryFactory implements RepositoryFactory {
  final _RecordingVpnRepository _vpn = _RecordingVpnRepository();
  final _cn = _FakeConnNotif();
  @override
  _RecordingVpnRepository get vpnRepository => _vpn;
  @override
  ConnectionNotificationsSettingsRepository get connectionNotificationsSettingsRepository => _cn;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

const _data = ServerData.empty(name: 'srv', ipAddress: '1.2.3.4:443');

Future<VpnController> _pump(WidgetTester tester, _FakeRepositoryFactory repoFactory, Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  final depFactory = _FakeDependencyFactory()..sharedPreferences = await SharedPreferences.getInstance();
  late VpnController controller;
  await tester.pumpWidget(
    DependencyScope(
      dependenciesFactory: depFactory,
      repositoryFactory: repoFactory,
      child: VpnScope(
        appWindowController: null,
        vpnRepository: repoFactory.vpnRepository,
        child: MaterialApp(
          localizationsDelegates: Localization.localizationDelegates,
          supportedLocales: Localization.supportedLocales,
          home: Builder(
            builder: (context) {
              controller = VpnScope.vpnControllerOf(context, listen: false);

              return const SizedBox();
            },
          ),
        ),
      ),
    ),
  );

  return controller;
}

Future<void> _switchServer(
  WidgetTester tester,
  VpnController controller,
  _FakeRepositoryFactory repo,
  VpnState from,
) async {
  // What the scope started in initState completes only on a pump.
  await tester.pump();
  repo.vpnRepository.states.add(from);
  await tester.pump();
  _calls.clear();
  await tester.runAsync(
    () => controller
        .start(
          server: Server(id: 's2', serverData: _data),
          routingProfile: RoutingProfile(id: '', data: const RoutingProfileData.empty()),
          excludedRoutes: const [],
          logLevel: VpnConfigurationLogLevel.info,
        )
        .timeout(const Duration(seconds: 5)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('cattunnel/switch_guard');
  Object? holdArguments;

  setUp(() {
    _calls.clear();
    holdArguments = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      _calls.add(call.method);
      if (call.method == 'hold') holdArguments = call.arguments;

      return call.method == 'hold' ? true : null;
    });
  });

  testWidgets('a server switch blocks traffic before the old engine stops', (tester) async {
    final repo = _FakeRepositoryFactory();
    final controller = await _pump(tester, repo, {});
    await _switchServer(tester, controller, repo, VpnState.connecting);

    expect(_calls.take(3), ['hold', 'stop', 'start']);
    expect(holdArguments, {'allowDns': false, 'timeoutMs': 45000});

    // The person disconnects: the block must not outlive it.
    _calls.clear();
    await tester.runAsync(controller.stop);
    expect(_calls.first, 'release');
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('no block when the kill switch is off', (tester) async {
    final repo = _FakeRepositoryFactory();
    final controller = await _pump(tester, repo, {'kill_switch_enabled': false});
    await _switchServer(tester, controller, repo, VpnState.connecting);

    expect(_calls, isNot(contains('hold')));
    expect(_calls, containsAllInOrder(['stop', 'start']));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('no block for the first connection', (tester) async {
    final repo = _FakeRepositoryFactory();
    final controller = await _pump(tester, repo, {});
    await _switchServer(tester, controller, repo, VpnState.disconnected);

    expect(_calls, isNot(contains('hold')));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('other platforms never call the guard', (tester) async {
    final repo = _FakeRepositoryFactory();
    final controller = await _pump(tester, repo, {});
    await _switchServer(tester, controller, repo, VpnState.connecting);

    expect(_calls, isNot(contains('hold')));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  test('DNS stays open only when an address is a name', () {
    expect(SwitchGuard.needsDns(_data), isFalse);
    expect(SwitchGuard.needsDns(const ServerData.empty(name: 'n', ipAddress: 'vpn.example:443')), isTrue);
    expect(SwitchGuard.needsDns(const ServerData.empty(name: 'n', ipAddress: '[2001:db8::1]:443')), isFalse);
  });
}
