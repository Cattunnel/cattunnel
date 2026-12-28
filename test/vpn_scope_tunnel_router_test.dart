import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/utils/limited_http.dart';
import 'package:trusttunnel/common/utils/tunnel_http_client.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/vpn_configuration_log_level.dart';
import 'package:trusttunnel/data/model/vpn_log.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/data/repository/connection_notifications_settings_repository.dart';
import 'package:trusttunnel/data/repository/server_repository.dart';
import 'package:trusttunnel/data/repository/vpn_repository.dart';
import 'package:trusttunnel/di/model/dependency_factory.dart';
import 'package:trusttunnel/di/model/repository_factory.dart';
import 'package:trusttunnel/di/widgets/dependency_scope.dart';
import 'package:trusttunnel/feature/vpn/widgets/vpn_scope.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';
import 'package:vpn_plugin/platform_api.g.dart' as p;

class _FakeVpnRepository implements VpnRepository {
  // ignore: close_sinks
  final stateController = StreamController<VpnState>.broadcast();
  p.AppProxyInfo? proxyInfo;

  @override
  Future<void> start({
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) async {}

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
  Future<Stream<VpnState>> listenToStates() async => stateController.stream;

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
  Future<p.AppProxyInfo?> getAppProxyInfo() async => proxyInfo;

  @override
  Future<void> stop() async {}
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

class _FakeServerRepository implements ServerRepository {
  @override
  Future<List<Server>> getAllServers() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeRepositoryFactory implements RepositoryFactory {
  final _FakeVpnRepository _vpn = _FakeVpnRepository();
  final _cn = _FakeConnNotif();
  final _servers = _FakeServerRepository();
  @override
  _FakeVpnRepository get vpnRepository => _vpn;
  @override
  ConnectionNotificationsSettingsRepository get connectionNotificationsSettingsRepository => _cn;
  @override
  ServerRepository get serverRepository => _servers;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LoopbackHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(TunnelHttpRouter.reset);

  testWidgets('VpnScope updates TunnelHttpRouter on connected and disconnected transitions', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      TunnelHttpRouter.reset();
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final depFactory = _FakeDependencyFactory()..sharedPreferences = prefs;
      final repoFactory = _FakeRepositoryFactory();
      repoFactory.vpnRepository.proxyInfo = p.AppProxyInfo(
        host: '127.0.0.1',
        port: 43210,
        username: 'cattunnel-app',
        password: 'secret-password',
      );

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
              home: const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(TunnelHttpRouter.isVpnConnected, isFalse);
      expect(TunnelHttpRouter.proxy, isNull);

      repoFactory.vpnRepository.stateController.add(VpnState.connected);
      await tester.pump();
      await tester.pump();

      expect(TunnelHttpRouter.isVpnConnected, isTrue);
      expect(TunnelHttpRouter.proxy, isNotNull);
      expect(TunnelHttpRouter.proxy!.host, '127.0.0.1');
      expect(TunnelHttpRouter.proxy!.port, 43210);
      expect(TunnelHttpRouter.proxy!.username, 'cattunnel-app');
      expect(TunnelHttpRouter.proxy!.password, 'secret-password');

      repoFactory.vpnRepository.stateController.add(VpnState.disconnected);
      await tester.pump();

      expect(TunnelHttpRouter.isVpnConnected, isFalse);
      expect(TunnelHttpRouter.proxy, isNull);

      await repoFactory.vpnRepository.stateController.close();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('VpnScope routes service HTTP direct when disconnected and blocks direct when connected or recovering', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    var directHits = 0;
    final origin = await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) {
        directHits++;
        req.response
          ..statusCode = 200
          ..write('sub-ok');
        req.response.close();
      });
      return server;
    });
    final originPort = origin!.port;
    try {
      TunnelHttpRouter.reset();
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final depFactory = _FakeDependencyFactory()..sharedPreferences = prefs;
      final repoFactory = _FakeRepositoryFactory();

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
              home: const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pump();

      // 1. Disconnected (initial subscription fetch): direct HTTP works.
      final res1 = await tester.runAsync(
        () => HttpOverrides.runWithHttpOverrides(
          () => getLimited(
            Uri.parse('http://127.0.0.1:$originPort/sub'),
            maxBytes: 4096,
            timeout: const Duration(seconds: 5),
          ),
          _LoopbackHttpOverrides(),
        ),
      );
      expect(res1!.$1, 200);
      expect(utf8.decode(res1.$2), 'sub-ok');
      expect(directHits, 1);

      // 2. Connected with no proxy available yet: must fail closed and NEVER touch origin directly.
      repoFactory.vpnRepository.proxyInfo = null;
      repoFactory.vpnRepository.stateController.add(VpnState.connected);
      await tester.pump();
      await tester.pump();

      final errConnected = await tester.runAsync<Object?>(() async {
        try {
          await HttpOverrides.runWithHttpOverrides(
            () => getLimited(
              Uri.parse('http://127.0.0.1:$originPort/sub'),
              maxBytes: 4096,
              timeout: const Duration(seconds: 5),
            ),
            _LoopbackHttpOverrides(),
          );
          return null;
        } on Object catch (e) {
          return e;
        }
      });
      expect(errConnected, isA<TunnelProxyUnavailableException>());
      expect(directHits, 1);

      // 3. WaitingForRecovery / Recovering: direct HTTP remains strictly blocked.
      for (final state in [VpnState.waitingForRecovery, VpnState.recovering]) {
        repoFactory.vpnRepository.stateController.add(state);
        await tester.pump();
        final errRec = await tester.runAsync<Object?>(() async {
          try {
            await HttpOverrides.runWithHttpOverrides(
              () => getLimited(
                Uri.parse('http://127.0.0.1:$originPort/sub'),
                maxBytes: 4096,
                timeout: const Duration(seconds: 5),
              ),
              _LoopbackHttpOverrides(),
            );
            return null;
          } on Object catch (e) {
            return e;
          }
        });
        expect(errRec, isA<TunnelProxyUnavailableException>(), reason: 'state=$state');
        expect(directHits, 1, reason: 'must not go direct in state=$state');
      }

      // 4. Disconnected again: direct HTTP is restored.
      repoFactory.vpnRepository.stateController.add(VpnState.disconnected);
      await tester.pump();
      final res2 = await tester.runAsync(
        () => HttpOverrides.runWithHttpOverrides(
          () => getLimited(
            Uri.parse('http://127.0.0.1:$originPort/sub'),
            maxBytes: 4096,
            timeout: const Duration(seconds: 5),
          ),
          _LoopbackHttpOverrides(),
        ),
      );
      expect(res2!.$1, 200);
      expect(directHits, 2);

      await repoFactory.vpnRepository.stateController.close();
    } finally {
      await tester.runAsync(() => origin.close(force: true));
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
