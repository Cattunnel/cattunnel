import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/data/model/certificate.dart';
import 'package:trusttunnel/data/model/routing_mode.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/data/repository/routing_repository.dart';
import 'package:trusttunnel/data/repository/server_repository.dart';
import 'package:trusttunnel/feature/server/server_details/controller/servers_details_controller.dart';
import 'package:trusttunnel/feature/server/server_details/controller/servers_details_states.dart';
import 'package:trusttunnel/feature/server/server_details/domain/service/server_details_service.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/import_duplicate_dialog.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_view.dart';

class _InMemoryServerRepository implements ServerRepository {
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
    if (idx >= 0) {
      servers[idx] = Server(
        id: id,
        serverData: request,
        favorite: servers[idx].favorite,
      );
    }
  }

  @override
  Future<void> setSelectedServerId({required String? id}) async {}

  @override
  Future<Certificate?> pickCertificate() async => null;

  @override
  Future<void> removeServer({required String serverId}) async {
    servers.removeWhere((s) => s.id == serverId);
  }

  @override
  Future<void> setFavorite({required String serverId, required bool favorite}) async {
    final idx = servers.indexWhere((s) => s.id == serverId);
    if (idx >= 0) {
      servers[idx] = Server(id: servers[idx].id, serverData: servers[idx].serverData, favorite: favorite);
    }
  }

  @override
  String getDeepLinkForServer({required ServerData server}) => '';
}

class _InMemoryRoutingRepository implements RoutingRepository {
  final List<RoutingProfile> profiles = [
    RoutingProfile(
      id: '1',
      data: const RoutingProfileData(name: 'Default', defaultMode: RoutingMode.vpn, bypassRules: [], vpnRules: []),
    ),
    RoutingProfile(
      id: '2',
      data: const RoutingProfileData(name: 'Custom', defaultMode: RoutingMode.bypass, bypassRules: [], vpnRules: []),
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

ServerData data({
  String name = 'Home',
  String address = 'vpn.example.org:8443',
  String domain = 'vpn.example.org',
  String user = 'alice',
  String pass = 'secret',
  String routingProfileId = '1',
  String? prefix,
  String? subscription,
}) => ServerData(
  name: name,
  ipAddress: address,
  domain: domain,
  username: user,
  password: pass,
  vpnProtocol: VpnProtocol.http2,
  dnsServers: const [],
  routingProfileId: routingProfileId,
  ipv6: true,
  tlsPrefix: prefix,
  subscriptionName: subscription,
);

void main() {
  final service = ServerDetailsServiceImpl();

  test('a new link to the same manual server (port changed) updates it', () {
    final existing = Server(id: '7', serverData: data());
    final found = service.findServerToReplace(data(address: 'vpn.example.org:9443', domain: 'VPN.example.org '), [existing]);
    expect(found?.id, '7');
  });

  test('a stored server with the old non-empty prefix is still replaced', () {
    final stored = Server(id: '8', serverData: data(prefix: '0a0b0c'));
    expect(service.findServerToReplace(data(), [stored])?.id, '8');
  });

  test('another account or a subscription server - no replacement', () {
    final manual = Server(id: '1', serverData: data());
    final fromSubscription = Server(id: '2', serverData: data(subscription: 'Family'));
    expect(service.findServerToReplace(data(user: 'bob'), [manual]), isNull);
    expect(service.findServerToReplace(data(pass: 'other'), [manual]), isNull);
    expect(service.findServerToReplace(data(), [fromSubscription]), isNull);
  });

  test('C7: importing key E2 over E1 and choosing Update takes new key name, keeps routing/favorite, updates port', () async {
    final repo = _InMemoryServerRepository();
    final routing = _InMemoryRoutingRepository();
    final existing = await repo.addNewServer(request: data(name: 'E1', routingProfileId: '2'));
    await repo.setFavorite(serverId: existing.id, favorite: true);

    final controller = ServerDetailsController(
      repository: repo,
      routingRepository: routing,
      detailsService: service,
      serverId: null,
      initialState: ServerDetailsState.initial(
        data: data(name: 'E2', address: 'vpn.example.org:9443'),
      ),
    );
    addTearDown(controller.dispose);

    controller.fetch();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(controller.pendingDuplicateServerName, 'E1');
    expect(controller.replacedAddress, isNull);

    controller.resolveDuplicateAsUpdate();
    await Future<void>.delayed(Duration.zero);

    expect(controller.pendingDuplicateServerName, isNull);
    expect(controller.replacedAddress, 'vpn.example.org:8443');
    expect(controller.state.data.name, 'E2');
    expect(controller.state.data.routingProfileId, '2');

    String? savedName;
    controller.submit((name) => savedName = name);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(savedName, 'E2');
    expect(repo.servers, hasLength(1));
    expect(repo.servers.single.serverData.name, 'E2');
    expect(repo.servers.single.serverData.routingProfileId, '2');
    expect(repo.servers.single.serverData.ipAddress, 'vpn.example.org:9443');
    expect(repo.servers.single.favorite, isTrue);
  });

  test('C7: Update falls back to existing name when new key has empty name', () async {
    final repo = _InMemoryServerRepository();
    final routing = _InMemoryRoutingRepository();
    await repo.addNewServer(request: data(name: 'My Home', routingProfileId: '2'));

    final controller = ServerDetailsController(
      repository: repo,
      routingRepository: routing,
      detailsService: service,
      serverId: null,
      initialState: ServerDetailsState.initial(
        data: data(name: '   ', address: 'vpn.example.org:9443'),
      ),
    );
    addTearDown(controller.dispose);

    controller.fetch();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    controller.resolveDuplicateAsUpdate();
    await Future<void>.delayed(Duration.zero);

    expect(controller.state.data.name, 'My Home');
    expect(controller.state.data.routingProfileId, '2');

    String? savedName;
    controller.submit((name) => savedName = name);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(savedName, 'My Home');
    expect(repo.servers.single.serverData.name, 'My Home');
  });

  test('importing 6 keys with same login and choosing Add as new produces 6 servers with fallback names', () async {
    final repo = _InMemoryServerRepository();
    final routing = _InMemoryRoutingRepository();

    for (var i = 0; i < 6; i++) {
      final controller = ServerDetailsController(
        repository: repo,
        routingRepository: routing,
        detailsService: service,
        serverId: null,
        initialState: ServerDetailsState.initial(
          data: data(address: 'vpn.example.org:${8443 + i}'),
        ),
      );

      controller.fetch();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      if (i == 0) {
        expect(controller.pendingDuplicateServerName, isNull);
      } else {
        expect(controller.pendingDuplicateServerName, 'Home');
        controller.resolveDuplicateAsNew();
        await Future<void>.delayed(Duration.zero);
      }

      String? savedName;
      controller.submit((name) => savedName = name);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(savedName, isNotNull);
      controller.dispose();
    }

    expect(repo.servers, hasLength(6));
    expect(
      repo.servers.map((s) => s.serverData.name).toList(),
      const ['Home', 'Home 2', 'Home 3', 'Home 4', 'Home 5', 'Home 6'],
    );
  });

  test('subscription server with same credentials is never matched for duplicate dialog', () async {
    final repo = _InMemoryServerRepository();
    final routing = _InMemoryRoutingRepository();
    await repo.addNewServer(request: data(name: 'SubHome', subscription: 'Family'));

    final controller = ServerDetailsController(
      repository: repo,
      routingRepository: routing,
      detailsService: service,
      serverId: null,
      initialState: ServerDetailsState.initial(
        data: data(),
      ),
    );
    addTearDown(controller.dispose);

    controller.fetch();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(controller.pendingDuplicateServerName, isNull);
  });

  testWidgets('ImportDuplicateDialog shows Russian text and 3 buttons, wiring Update / Add new / Cancel', (
    tester,
  ) async {
    final routing = _InMemoryRoutingRepository();
    var updated = false;
    var addedNew = false;

    Future<void> pumpView({
      required VoidCallback onUpdate,
      required VoidCallback onAddNew,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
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
                      builder: (_) => ServerDetailsScope.forTest(
                        data: data(),
                        initialData: const ServerData.empty(routingProfileId: '1'),
                        routingProfiles: routing.profiles,
                        editing: false,
                        id: null,
                        pendingDuplicateServerName: 'Home',
                        resolveDuplicateAsUpdate: onUpdate,
                        resolveDuplicateAsNew: onAddNew,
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
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    await pumpView(onUpdate: () => updated = true, onAddNew: () => addedNew = true);
    expect(find.byType(ImportDuplicateDialog), findsOneWidget);
    expect(
      find.text('Ключ совпадает с «Home» (адрес, логин, пароль). Обновить его или добавить новым?'),
      findsOneWidget,
    );
    expect(find.text('Обновить'), findsOneWidget);
    expect(find.text('Добавить новым'), findsOneWidget);
    expect(find.text('Отмена'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('import-duplicate-update')));
    await tester.pumpAndSettle();
    expect(updated, isTrue);
    expect(addedNew, isFalse);

    updated = false;
    await pumpView(onUpdate: () => updated = true, onAddNew: () => addedNew = true);
    await tester.tap(find.byKey(const ValueKey('import-duplicate-add-new')));
    await tester.pumpAndSettle();
    expect(addedNew, isTrue);
    expect(updated, isFalse);

    addedNew = false;
    await pumpView(onUpdate: () => updated = true, onAddNew: () => addedNew = true);
    await tester.tap(find.byKey(const ValueKey('import-duplicate-cancel')));
    await tester.pumpAndSettle();
    // Cancelling closes the import screen without discard-changes confirmation.
    expect(find.text('Open'), findsOneWidget);
    expect(updated, isFalse);
    expect(addedNew, isFalse);
  });
}
