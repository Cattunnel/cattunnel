import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/common/utils/routing_profile_utils.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_config_import.dart';
import 'package:trusttunnel/data/model/certificate.dart';
import 'package:trusttunnel/data/model/routing_mode.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/repository/routing_repository.dart';
import 'package:trusttunnel/data/repository/server_repository.dart';
import 'package:trusttunnel/di/model/dependency_factory.dart';
import 'package:trusttunnel/di/model/repository_factory.dart';
import 'package:trusttunnel/di/widgets/dependency_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_view.dart';
import 'package:trusttunnel/widgets/discard_changes_dialog.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/domain/deep_link_payload_codec.dart';
import 'package:vpn_plugin/domain/pad_scheme.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';

class _MemServerRepo implements ServerRepository {
  final List<Server> servers = [];
  int _nextId = 1;

  @override
  Future<Server> addNewServer({required ServerData request}) async {
    final created = Server(id: '${_nextId++}', serverData: request);
    servers.add(created);
    return created;
  }

  @override
  Future<List<Server>> getAllServers() async => [...servers];

  @override
  Future<Server?> getServerById({required String id}) async {
    for (final s in servers) {
      if (s.id == id) return s;
    }
    return null;
  }

  @override
  Future<void> setNewServer({required String id, required ServerData request}) async {
    final idx = servers.indexWhere((s) => s.id == id);
    if (idx >= 0) servers[idx] = Server(id: id, serverData: request);
  }

  @override
  Future<void> setSelectedServerId({required String? id}) async {}

  @override
  Future<Certificate?> pickCertificate() async => null;

  @override
  Future<void> removeServer({required String serverId}) async {}

  @override
  Future<void> setFavorite({required String serverId, required bool favorite}) async {}

  @override
  String getDeepLinkForServer({required ServerData server}) => '';
}

class _MemRoutingRepo implements RoutingRepository {
  final List<RoutingProfile> profiles = [
    RoutingProfile(
      id: RoutingProfileUtils.defaultRoutingProfileId,
      data: const RoutingProfileData(name: 'Default', defaultMode: RoutingMode.vpn, bypassRules: [], vpnRules: []),
    ),
  ];

  @override
  Future<List<RoutingProfile>> getAllProfiles() async => profiles;

  @override
  Future<RoutingProfile> addNewProfile(RoutingProfileData request) async => throw UnimplementedError();

  @override
  Future<void> deleteProfile({required String id}) async {}

  @override
  Future<RoutingProfile?> getProfileById({required String id}) async => profiles.first;

  @override
  Future<void> removeAllRules({required String id}) async {}

  @override
  Future<void> setDefaultRoutingMode({required String id, required RoutingMode mode}) async {}

  @override
  Future<void> setProfileName({required String id, required String name}) async {}

  @override
  Future<void> setRules({required String id, required RoutingMode mode, required List<String> rules}) async {}
}

class _FakeDepsFactory implements DependencyFactory {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeRepoFactory implements RepositoryFactory {
  @override
  final ServerRepository serverRepository;

  @override
  final RoutingRepository routingRepository;

  _FakeRepoFactory({required this.serverRepository, required this.routingRepository});

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

ServerData _decodeImportedKey({
  String name = 'E4 NineLives',
  String address = '198.51.100.10:443',
}) {
  final payload = const DeepLinkPayloadEncoder().convert(
    Endpoint(
      name: name,
      hostName: 'vpn.example.org',
      addresses: [address],
      username: 'alice',
      password: 'secret',
      upStreamProtocol: UpStreamProtocol.http2,
      hasIpv6: true,
      tlsProfile: 'chrome',
      customSni: 'cdn.example.org',
      clientRandomAuthKey: '00112233445566778899aabbccddeeff',
      xhttpEnabled: true,
      xhttpPath: '/nl-stream',
      xhttpServerKey: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
      tuning: const TransportTuning(
        padMode: PadMode.tls,
        padScheme: PadScheme.catWhiskersScheme,
        xhttpTlsPad: true,
      ),
    ),
  );
  final cfg = const ConfigurationDecoder().convert(const DeepLinkPayloadDecoder().convert('tt://?$payload'));
  return serverDataFromEndpoint(
    cfg.endpoint,
    routingProfileId: RoutingProfileUtils.defaultRoutingProfileId,
  );
}

ButtonStyleButton _submitButton(WidgetTester tester, String label) {
  final finder = find.ancestor(
    of: find.text(label, skipOffstage: false),
    matching: find.byWidgetPredicate((w) => w is ButtonStyleButton, skipOffstage: false),
  );
  expect(finder, findsOneWidget);
  return tester.widget<ButtonStyleButton>(finder);
}

Future<void> _pumpPushedScope(
  WidgetTester tester, {
  required _MemServerRepo serverRepo,
  required _MemRoutingRepo routingRepo,
  required String? serverId,
  ServerData? initialData,
}) async {
  await tester.binding.setSurfaceSize(const Size(420, 5600));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    DependencyScope(
      dependenciesFactory: _FakeDepsFactory(),
      repositoryFactory: _FakeRepoFactory(
        serverRepository: serverRepo,
        routingRepository: routingRepo,
      ),
      child: MaterialApp(
        key: UniqueKey(),
        locale: const Locale('ru'),
        supportedLocales: Localization.supportedLocales,
        localizationsDelegates: Localization.localizationDelegates,
        theme: AppTheme(ThemePalette.light).data,
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ServerDetailsScope(
                      serverId: serverId,
                      initialData: initialData,
                      child: const ServerDetailsView(),
                    ),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'tls_profile_auto': 'chrome'}));

  testWidgets('C12: Add button is enabled after importing a key, badges stay "from key", Back asks to discard', (
    tester,
  ) async {
    final serverRepo = _MemServerRepo();
    final routingRepo = _MemRoutingRepo();
    final imported = _decodeImportedKey();

    await _pumpPushedScope(
      tester,
      serverRepo: serverRepo,
      routingRepo: routingRepo,
      serverId: null,
      initialData: imported,
    );

    expect(find.textContaining('Изменено:'), findsNothing);
    expect(_submitButton(tester, 'Добавить').onPressed, isNotNull);

    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    await nav.maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(DiscardChangesDialog), findsOneWidget);
  });

  testWidgets('C12: duplicate import Update enables Save button, keeps "from key" badges, Back asks to discard', (
    tester,
  ) async {
    final serverRepo = _MemServerRepo();
    final routingRepo = _MemRoutingRepo();
    await serverRepo.addNewServer(request: _decodeImportedKey(name: 'E1', address: '198.51.100.10:8443'));
    final imported = _decodeImportedKey(name: 'E2', address: '198.51.100.10:9443');

    await _pumpPushedScope(
      tester,
      serverRepo: serverRepo,
      routingRepo: routingRepo,
      serverId: null,
      initialData: imported,
    );

    await tester.tap(find.byKey(const ValueKey('import-duplicate-update')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Изменено:'), findsNothing);
    expect(_submitButton(tester, 'Сохранить').onPressed, isNotNull);

    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    await nav.maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(DiscardChangesDialog), findsOneWidget);
  });

  testWidgets('C12: duplicate import Add as new enables Add button, keeps "from key" badges, Back asks to discard', (
    tester,
  ) async {
    final serverRepo = _MemServerRepo();
    final routingRepo = _MemRoutingRepo();
    await serverRepo.addNewServer(request: _decodeImportedKey(name: 'E1', address: '198.51.100.10:8443'));
    final imported = _decodeImportedKey(name: 'E2', address: '198.51.100.10:9443');

    await _pumpPushedScope(
      tester,
      serverRepo: serverRepo,
      routingRepo: routingRepo,
      serverId: null,
      initialData: imported,
    );

    await tester.tap(find.byKey(const ValueKey('import-duplicate-add-new')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Изменено:'), findsNothing);
    expect(_submitButton(tester, 'Добавить').onPressed, isNotNull);

    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    await nav.maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(DiscardChangesDialog), findsOneWidget);
  });

  testWidgets('C12: existing server edit and blank manual add keep Save disabled until edited and pop without warning', (
    tester,
  ) async {
    final serverRepo = _MemServerRepo();
    final routingRepo = _MemRoutingRepo();
    final saved = await serverRepo.addNewServer(request: _decodeImportedKey(name: 'Existing'));

    await _pumpPushedScope(
      tester,
      serverRepo: serverRepo,
      routingRepo: routingRepo,
      serverId: saved.id,
    );

    expect(_submitButton(tester, 'Сохранить').onPressed, isNull);
    await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(DiscardChangesDialog), findsNothing);
    expect(find.text('Open'), findsOneWidget);

    await _pumpPushedScope(
      tester,
      serverRepo: serverRepo,
      routingRepo: routingRepo,
      serverId: null,
    );

    expect(_submitButton(tester, 'Добавить').onPressed, isNull);
    await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(DiscardChangesDialog), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });
}
