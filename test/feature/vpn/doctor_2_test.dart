import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/data/model/certificate.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/vpn_log.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/data/repository/auto_connect_on_launch_settings_repository.dart';
import 'package:trusttunnel/data/repository/chain_repository.dart';
import 'package:trusttunnel/data/repository/connection_notifications_settings_repository.dart';
import 'package:trusttunnel/data/repository/server_repository.dart';
import 'package:trusttunnel/data/repository/subscription_repository.dart';
import 'package:trusttunnel/data/repository/vpn_repository.dart';
import 'package:trusttunnel/di/model/dependency_factory.dart';
import 'package:trusttunnel/di/model/repository_factory.dart';
import 'package:trusttunnel/di/widgets/dependency_scope.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope.dart';
import 'package:trusttunnel/feature/settings/networks/widgets/networks_screen.dart';
import 'package:trusttunnel/feature/vpn/domain/connect_failures.dart';
import 'package:trusttunnel/feature/vpn/domain/connection_diagnostics.dart';
import 'package:trusttunnel/feature/vpn/domain/networks_memory.dart';
import 'package:trusttunnel/feature/vpn/widgets/connection_diagnosis_dialog.dart';
import 'package:trusttunnel/feature/vpn/widgets/vpn_scope.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';
import 'package:vpn_plugin/platform_api.g.dart' as p;

class _ServersRepo implements ServerRepository {
  final List<Server> list;
  _ServersRepo(this.list);
  @override
  Future<List<Server>> getAllServers() async => list;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _SubsRepo implements SubscriptionRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _ChainsRepo implements ChainRepository {
  @override
  Future<List<Never>> getAllChains() async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _AutoConnectRepo implements AutoConnectOnLaunchSettingsRepository {
  @override
  Future<bool> isEnabled() async => false;
  @override
  Future<void> enable() async {}
  @override
  Future<void> disable() async {}
  @override
  Future<String?> getLastServerId() async => null;
  @override
  Future<void> setLastServerId(String? serverId) async {}
}

class _NotifSettingsRepo implements ConnectionNotificationsSettingsRepository {
  @override
  Future<bool> isEnabled() async => false;
  @override
  Future<void> enable() async {}
  @override
  Future<void> disable() async {}
}

class _FakeVpnRepo implements VpnRepository {
  @override
  Future<Stream<VpnState>> listenToStates() async => const Stream.empty();
  @override
  Future<Stream<VpnLog>> listenToLogs() async => const Stream.empty();
  @override
  Stream<ConnectFailure> get connectFailures => const Stream.empty();
  @override
  Stream<NetDiagnostic> get netDiagnostics => const Stream.empty();
  @override
  Stream<int> get tunnelPings => const Stream.empty();
  @override
  Stream<ChainHopState> get hopStates => const Stream.empty();
  @override
  Stream<ChainHopFailure> get hopFailures => const Stream.empty();
  @override
  Stream<String> get p2pAddresses => const Stream.empty();
  @override
  Future<VpnState> requestState() async => VpnState.connected;
  @override
  Future<p.AppProxyInfo?> getAppProxyInfo() async => null;
  @override
  Future<void> stop() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Repos implements RepositoryFactory {
  @override
  final ServerRepository serverRepository;
  @override
  final SubscriptionRepository subscriptionRepository = _SubsRepo();
  @override
  final ChainRepository chainRepository = _ChainsRepo();
  @override
  final AutoConnectOnLaunchSettingsRepository autoConnectOnLaunchSettingsRepository = _AutoConnectRepo();
  @override
  final ConnectionNotificationsSettingsRepository connectionNotificationsSettingsRepository = _NotifSettingsRepo();
  _Repos(this.serverRepository);
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Deps implements DependencyFactory {
  @override
  final SharedPreferences sharedPreferences;
  _Deps(this.sharedPreferences);
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Server _server(
  String id,
  String address, {
  String name = 'Oslo',
  VpnProtocol protocol = VpnProtocol.http2,
  bool xhttp = false,
  String? pem,
}) => Server(
  id: id,
  serverData: ServerData.empty(
    name: name,
    ipAddress: address,
    domain: 'vpn.example.org',
    username: 'u',
    password: 'p',
    vpnProtocol: protocol,
    xhttpEnabled: xhttp,
    subscriptionId: 'sub-1',
    subscriptionName: 'Main',
    certificate: pem == null ? null : Certificate(name: 'c', data: pem),
  ),
);

void main() {
  late Directory certDir;

  setUpAll(() {
    certDir = Directory.systemTemp.createTempSync('doctor2_test');
    final result = Process.runSync('openssl', [
      'req',
      '-x509',
      '-newkey',
      'ec',
      '-pkeyopt',
      'ec_paramgen_curve:prime256v1',
      '-nodes',
      '-days',
      '30',
      '-keyout',
      '${certDir.path}/own.key',
      '-out',
      '${certDir.path}/own.pem',
      '-subj',
      '/CN=vpn.example.org',
      '-addext',
      'subjectAltName=DNS:vpn.example.org',
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
  });

  tearDownAll(() => certDir.deleteSync(recursive: true));

  String ownPem() => File('${certDir.path}/own.pem').readAsStringSync();
  SecurityContext ownContext() => SecurityContext()
    ..useCertificateChain('${certDir.path}/own.pem')
    ..usePrivateKey('${certDir.path}/own.key')
    ..setAlpnProtocols(['h2'], true);

  group('Doctor 2.0 domain diagnostics', () {
    test('DNS silent with no saved address returns dnsNoSavedAddress and skips later steps', () async {
      final steps = <DiagnosisStep, DiagnosisStepStatus>{};
      final diag = ConnectionDiagnostics(
        subscriptionRepository: _SubsRepo(),
        serverRepository: _ServersRepo(const []),
        lookup: (_) async => const [],
        lastAddress: (_) async => null,
      );

      final result = await diag.run(
        _server('dns-none', 'vpn.example.org:443'),
        otherServers: const [],
        onStep: (s, st) => steps[s] = st,
      );

      expect(result.verdict, DiagnosisVerdict.dnsNoSavedAddress);
      expect(result.dnsNote, DnsNote.silent);
      expect(steps[DiagnosisStep.dns], DiagnosisStepStatus.failed);
      expect(steps[DiagnosisStep.server], DiagnosisStepStatus.skipped);
      expect(steps[DiagnosisStep.tls], DiagnosisStepStatus.skipped);
      expect(steps[DiagnosisStep.access], DiagnosisStepStatus.skipped);
    });

    test('DNS silent falls back to saved IP and confirms own certificate in 1 handshake', () async {
      var handshakes = 0;
      final tls = await SecureServerSocket.bind(InternetAddress.loopbackIPv4, 0, ownContext());
      tls.listen((socket) {
        handshakes++;
        socket.listen((_) {}, onError: (_) {});
      }, onError: (_) {});
      addTearDown(tls.close);

      final steps = <DiagnosisStep, DiagnosisStepStatus>{};
      final diag = ConnectionDiagnostics(
        subscriptionRepository: _SubsRepo(),
        serverRepository: _ServersRepo(const []),
        lookup: (_) async => const [],
        lastAddress: (_) async => '127.0.0.1',
      );

      final result = await diag.run(
        _server('dns-silent-ok', 'vpn.example.org:${tls.port}', pem: ownPem()),
        otherServers: const [],
        onStep: (s, st) => steps[s] = st,
      );

      expect(result.verdict, DiagnosisVerdict.dnsSilent);
      expect(result.dnsNote, DnsNote.silent);
      expect(result.resolvedIp, '127.0.0.1');
      expect(handshakes, 1);
      expect(steps[DiagnosisStep.dns], DiagnosisStepStatus.failed);
      expect(steps[DiagnosisStep.server], DiagnosisStepStatus.ok);
      expect(steps[DiagnosisStep.tls], DiagnosisStepStatus.ok);
      expect(steps[DiagnosisStep.access], DiagnosisStepStatus.ok);
    });

    test('DNS lying (0.0.0.0) falls back to saved IP and returns dnsLying', () async {
      final tls = await SecureServerSocket.bind(InternetAddress.loopbackIPv4, 0, ownContext());
      tls.listen((socket) => socket.listen((_) {}, onError: (_) {}), onError: (_) {});
      addTearDown(tls.close);

      final diag = ConnectionDiagnostics(
        subscriptionRepository: _SubsRepo(),
        serverRepository: _ServersRepo(const []),
        lookup: (_) async => [InternetAddress('0.0.0.0')],
        lastAddress: (_) async => '127.0.0.1',
      );

      final result = await diag.run(
        _server('dns-lying-ok', 'vpn.example.org:${tls.port}', pem: ownPem()),
        otherServers: const [],
        onStep: (_, _) {},
      );

      expect(result.verdict, DiagnosisVerdict.dnsLying);
      expect(result.dnsNote, DnsNote.lying);
      expect(result.resolvedIp, '127.0.0.1');
    });

    test('portBlocked detects open port on another key of the same IP without hardcoded ports', () async {
      final dead = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final closedPort = dead.port;
      await dead.close();

      final open = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      open.listen((socket) => socket.destroy());
      addTearDown(open.close);

      final key1 = _server('p1', '127.0.0.1:$closedPort', name: 'Oslo 1');
      final key2 = _server('p2', '127.0.0.1:${open.port}', name: 'Oslo 2');

      final diag = ConnectionDiagnostics(
        subscriptionRepository: _SubsRepo(),
        serverRepository: _ServersRepo([key1, key2]),
      );

      final result = await diag.run(key1, otherServers: [key2], onStep: (_, _) {});

      expect(result.verdict, DiagnosisVerdict.portBlocked);
      expect(result.closedPort, closedPort);
      expect(result.openPort, open.port);
      expect(result.alternative?.id, 'p2');
    });

    test('udpBlocked detects HTTP/3 connect failure when TCP to same server works', () async {
      final open = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      open.listen((socket) => socket.destroy());
      addTearDown(open.close);

      final quicServer = _server('q1', '127.0.0.1:${open.port}', protocol: VpnProtocol.quic);
      ConnectFailures.record(quicServer.id, ConnectFailure.connect);
      addTearDown(() => ConnectFailures.clear(quicServer.id));

      final diag = ConnectionDiagnostics(
        subscriptionRepository: _SubsRepo(),
        serverRepository: _ServersRepo([quicServer]),
      );

      final result = await diag.run(quicServer, otherServers: const [], onStep: (_, _) {});

      expect(result.verdict, DiagnosisVerdict.udpBlocked);
    });
  });

  group('Doctor 2.0 UI and NetworksScreen', () {
    testWidgets('ConnectionDiagnosisDialog shows 5 steps, inline DNS note, and resolved title', (tester) async {
      final server = _server('s1', 'vpn.example.org:443', name: 'Осло');

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: Localization.supportedLocales,
          localizationsDelegates: Localization.localizationDelegates,
          theme: AppTheme(ThemePalette.light).data,
          home: Scaffold(
            body: ConnectionDiagnosisDialog(
              server: server,
              otherServers: const [],
              debugDiagnosis: const ConnectionDiagnosis(
                verdict: DiagnosisVerdict.dnsSilent,
                dnsNote: DnsNote.silent,
                resolvedIp: '203.0.113.5',
              ),
              debugSteps: const {
                DiagnosisStep.internet: DiagnosisStepStatus.ok,
                DiagnosisStep.dns: DiagnosisStepStatus.failed,
                DiagnosisStep.server: DiagnosisStepStatus.ok,
                DiagnosisStep.tls: DiagnosisStepStatus.ok,
                DiagnosisStep.access: DiagnosisStepStatus.ok,
              },
              debugNetworkName: 'Дома, Wi-Fi',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Нашёл причину и обошёл её'), findsOneWidget);
      expect(find.text('Интернет'), findsOneWidget);
      expect(find.text('Имя сервера: DNS молчит'), findsOneWidget);
      expect(find.text('Адрес и порт'), findsOneWidget);
      expect(find.text('Защищённое соединение'), findsOneWidget);
      expect(find.text('Ключ и данные'), findsOneWidget);
      expect(
        find.text('DNS этой сети не ответил. Подключился по адресу, который сработал в прошлый раз.'),
        findsOneWidget,
      );
      expect(find.text('Понятно'), findsOneWidget);
    });

    testWidgets('ConnectionDiagnosisDialog offers NineLives button on cut_after_bytes', (tester) async {
      final current = _server('c1', '203.0.113.1:443', name: 'Осло');
      final nineLives = _server('c2', '203.0.113.1:8443', name: 'Осло NineLives', xhttp: true);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: Localization.supportedLocales,
          localizationsDelegates: Localization.localizationDelegates,
          theme: AppTheme(ThemePalette.light).data,
          home: Scaffold(
            body: ConnectionDiagnosisDialog(
              server: current,
              otherServers: [nineLives],
              debugDiagnosis: ConnectionDiagnosis(
                verdict: DiagnosisVerdict.networkCuts,
                engine: NetDiagnostic.parse(
                  'symptom=cut_after_bytes proto=h2 up=1 down=2 dur_ms=10 idle_ms=5 repeat=3 cut=16384',
                ),
                nineLivesAlternative: nineLives,
              ),
              debugSteps: const {
                DiagnosisStep.internet: DiagnosisStepStatus.ok,
                DiagnosisStep.dns: DiagnosisStepStatus.skipped,
                DiagnosisStep.server: DiagnosisStepStatus.skipped,
                DiagnosisStep.tls: DiagnosisStepStatus.skipped,
                DiagnosisStep.access: DiagnosisStepStatus.skipped,
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Соединение 3 раза подряд обрывалось на одном месте. Попробуй ключ NineLives, если он есть.'),
        findsOneWidget,
      );
      expect(find.text('Попробовать Осло NineLives'), findsOneWidget);
    });

    testWidgets('NetworksScreen has both check entries, guards active VPN, and shows remembered reason & SNI', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await NetworksMemory.rememberReason(prefs, serverId: 's1', network: 'net1', reason: 'sni_blocked');
      await NetworksMemory.rememberSni(prefs, serverId: 's1', network: 'net1', sni: 'alt.example.org');

      final server = _server('s1', '203.0.113.1:443', name: 'Осло');

      await tester.pumpWidget(
        DependencyScope(
          dependenciesFactory: _Deps(prefs),
          repositoryFactory: _Repos(_ServersRepo([server])),
          child: ServersScope(
            child: VpnScope(
              appWindowController: null,
              vpnRepository: _FakeVpnRepo(),
              initialState: VpnState.connected,
              child: MaterialApp(
                locale: const Locale('ru'),
                supportedLocales: Localization.supportedLocales,
                localizationsDelegates: Localization.localizationDelegates,
                theme: AppTheme(ThemePalette.light).data,
                home: const NetworksScreen(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('networks-check-connection')), findsOneWidget);
      expect(find.byKey(const ValueKey('networks-check-all-servers')), findsOneWidget);
      expect(find.text('Проверить связь'), findsOneWidget);
      expect(find.text('Проверить все мои серверы'), findsOneWidget);
      expect(find.text('режут по имени'), findsOneWidget);

      // Guard when VPN is connected.
      await tester.tap(find.byKey(const ValueKey('networks-check-connection')));
      await tester.pumpAndSettle();
      expect(find.text('Сначала отключи VPN, чтобы проверить обычное подключение.'), findsOneWidget);

      // Tapping the remembered network shows reason + SNI details.
      await tester.tap(find.text('режут по имени'));
      await tester.pumpAndSettle();
      expect(find.text('Осло: режут по имени'), findsOneWidget);
      expect(find.text('Осло: имя alt.example.org'), findsOneWidget);
    });
  });
}
