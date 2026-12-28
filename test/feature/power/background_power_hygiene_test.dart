import 'dart:async';

import 'package:adguard_logger/adguard_logger.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/logging/app_logger.dart';
import 'package:trusttunnel/common/logging/sanitizer/log_sanitizer.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/vpn_configuration_log_level.dart';
import 'package:trusttunnel/data/model/vpn_log.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/data/repository/vpn_repository.dart';
import 'package:trusttunnel/feature/vpn/domain/vpn_connection_orchestrator.dart';
import 'package:trusttunnel/feature/vpn/domain/vpn_log_buffer.dart';
import 'package:trusttunnel/widgets/parallax/parallax_tilt.dart';
import 'package:trusttunnel/widgets/scenes/scene_loop.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';
import 'package:vpn_plugin/platform_api.g.dart' as p;

class _CountingSanitizer extends LogSanitizer {
  int calls = 0;

  @override
  T? sanitize<T extends Object>(T? input) {
    calls++;
    return input;
  }
}

class _CountingLogRepo implements VpnRepository {
  final states = StreamController<VpnState>.broadcast();
  final logs = StreamController<VpnLog>.broadcast();
  int listenToLogsCalls = 0;

  @override
  Stream<ConnectFailure> get connectFailures => const Stream.empty();

  @override
  Stream<NetDiagnostic> get netDiagnostics => const Stream.empty();

  @override
  Stream<int> get tunnelPings => const Stream.empty();

  @override
  Stream<String> get p2pAddresses => const Stream.empty();

  @override
  Stream<ChainHopState> get hopStates => const Stream.empty();

  @override
  Stream<ChainHopFailure> get hopFailures => const Stream.empty();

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
  Future<void> stop() async {}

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
  Future<Stream<VpnState>> listenToStates() async => states.stream;

  @override
  Future<Stream<VpnLog>> listenToLogs() async {
    listenToLogsCalls++;
    return logs.stream;
  }

  @override
  Future<VpnState> requestState() async => VpnState.disconnected;

  @override
  Future<p.AppProxyInfo?> getAppProxyInfo() async => null;

  void close() {
    states.close();
    logs.close();
  }
}

void main() {
  tearDown(() {
    ParallaxTilt.debugReset();
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('ParallaxTilt.attach does not subscribe when app is already paused', (tester) async {
    final controller = StreamController<AccelerometerEvent>.broadcast();
    addTearDown(controller.close);
    ParallaxTilt.debugConfigure(streamFactory: () => controller.stream, supported: true);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    ParallaxTilt.attach();
    expect(ParallaxTilt.isListening, isFalse);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(ParallaxTilt.isListening, isTrue);

    ParallaxTilt.detach();
    expect(ParallaxTilt.isListening, isFalse);
  });

  testWidgets('SceneLoop with fixedSeconds does not attach accelerometer', (tester) async {
    final controller = StreamController<AccelerometerEvent>.broadcast();
    addTearDown(controller.close);
    ParallaxTilt.debugConfigure(streamFactory: () => controller.stream, supported: true);

    await tester.pumpWidget(
      MaterialApp(
        home: SceneLoop(
          fixedSeconds: 3,
          builder: (_, _) => const SizedBox.shrink(),
        ),
      ),
    );
    expect(ParallaxTilt.isListening, isFalse);
  });

  test('AppLogger skips sanitization when message level is below listenableLevel', () {
    final sanitizer = _CountingSanitizer();
    final appLogger = AppLogger(
      sanitizer: sanitizer,
    );
    addTearDown(appLogger.destroy);

    appLogger.log('debug payload', level: LogLevel.debug);
    appLogger.log('trace payload', level: LogLevel.trace);
    expect(sanitizer.calls, 0);

    appLogger.log('info payload', level: LogLevel.info);
    expect(sanitizer.calls, greaterThan(0));
  });

  test('VpnConnectionOrchestrator subscribes to query logs lazily and pauses in background', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _CountingLogRepo();
    addTearDown(repo.close);

    final orchestrator = VpnConnectionOrchestrator(
      vpnRepository: repo,
      preferences: prefs,
      startDidNotBegin: ValueNotifier(false),
      antiDpiAutoFailed: ValueNotifier(false),
      antiDpiStatus: ValueNotifier(null),
      isAppInFront: () => true,
      logBuffer: VpnLogBuffer(flushInterval: Duration.zero),
    );
    addTearDown(orchestrator.dispose);

    await Future<void>.delayed(Duration.zero);
    expect(repo.listenToLogsCalls, 0);
    expect(repo.logs.hasListener, isFalse);

    orchestrator.attachLogsListener();
    await Future<void>.delayed(Duration.zero);
    expect(repo.listenToLogsCalls, 1);
    expect(repo.logs.hasListener, isTrue);

    orchestrator.setAppBackgrounded(true);
    await Future<void>.delayed(Duration.zero);
    expect(repo.logs.hasListener, isFalse);

    orchestrator.setAppBackgrounded(false);
    await Future<void>.delayed(Duration.zero);
    expect(repo.listenToLogsCalls, 2);
    expect(repo.logs.hasListener, isTrue);

    orchestrator.detachLogsListener();
    await Future<void>.delayed(Duration.zero);
    expect(repo.logs.hasListener, isFalse);
  });
}
