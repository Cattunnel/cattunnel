import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/open.dart';
import 'package:trusttunnel/data/database/app_database.dart' hide RoutingMode, RoutingProfile, Server;
import 'package:trusttunnel/data/datasources/local_sources/server_address_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/vpn_datasource.dart';
import 'package:trusttunnel/data/model/routing_mode.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/vpn_configuration_log_level.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/data/repository/vpn_repository.dart';
import 'package:vpn_plugin/deep_link_manager.dart';

class _Engine implements VpnDataSource {
  final addresses = StreamController<String>.broadcast(sync: true);
  final started = <String>[];

  @override
  Stream<String> get endpointAddresses => addresses.stream;

  @override
  Future<void> start({
    required ServerData server,
    String lastKnownAddress = '',
    required RoutingProfileData routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) async => started.add(lastKnownAddress);

  @override
  Future<void> stop() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoDeepLinks implements DeepLinkManager {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ServerData _data(String address) => ServerData(
  name: 'Own',
  ipAddress: address,
  domain: 'vpn.example.org',
  username: 'u',
  password: 'p',
  vpnProtocol: VpnProtocol.http2,
  dnsServers: const [],
  routingProfileId: '1',
  ipv6: false,
);

final _profile = RoutingProfile(
  id: '1',
  data: const RoutingProfileData(name: 'All', defaultMode: RoutingMode.vpn, bypassRules: [], vpnRules: []),
);

void main() {
  setUpAll(() {
    if (Platform.isLinux && File('/usr/lib/x86_64-linux-gnu/libsqlite3.so.0').existsSync()) {
      open.overrideFor(OperatingSystem.linux, () => DynamicLibrary.open('libsqlite3.so.0'));
    }
  });

  late AppDatabase database;
  late ServerDataSourceImpl servers;
  late _Engine engine;
  late VpnRepositoryImpl repository;

  setUp(() {
    database = AppDatabase.inMemory(NativeDatabase.memory());
    servers = ServerDataSourceImpl(database: database, deepLinkManager: _NoDeepLinks());
    engine = _Engine();
    repository = VpnRepositoryImpl(
      vpnDataSource: engine,
      serverAddressDataSource: ServerAddressDataSourceImpl(database: database),
    );
  });

  tearDown(() => database.close());

  Future<String> start(Server server) async {
    await repository.start(
      server: server,
      routingProfile: _profile,
      excludedRoutes: const [],
      logLevel: VpnConfigurationLogLevel.error,
    );

    return engine.started.last;
  }

  Future<void> report(String ip) async {
    engine.addresses.add(ip);
    await pumpEventQueue();
  }

  test('nothing before the first connection, then the address of the last good one', () async {
    final server = await servers.addNewServer(request: _data('vpn.example.org:8443'));
    expect(await start(server), '');

    await report('192.0.2.1');
    expect(await start(server), '192.0.2.1:8443');

    // The server moved: the engine reached it by name at the new address.
    await report('2001:db8::2');
    expect(await start(server), '[2001:db8::2]:8443');
  });

  test('the address belongs to one server and to its name', () async {
    final first = await servers.addNewServer(request: _data('vpn.example.org'));
    final other = await servers.addNewServer(request: _data('other.example.org'));
    await start(first);
    await report('192.0.2.1');

    expect(await start(other), '');
    final renamed = Server(id: first.id, serverData: _data('new.example.org'));
    expect(await start(renamed), '');
  });

  test('a key with an IP, a stopped VPN and a deleted server keep nothing', () async {
    final byIp = await servers.addNewServer(request: _data('198.51.100.1:443'));
    await start(byIp);
    await report('192.0.2.1');
    expect(await database.select(database.serverAddress).get(), isEmpty);

    final server = await servers.addNewServer(request: _data('vpn.example.org'));
    await start(server);
    await repository.stop();
    await report('192.0.2.1');
    expect(await database.select(database.serverAddress).get(), isEmpty);

    await start(server);
    await report('192.0.2.1');
    expect(await database.select(database.serverAddress).get(), hasLength(1));
    await servers.removeServer(serverId: server.id);
    expect(await database.select(database.serverAddress).get(), isEmpty);
  });

  test('a v23 database gets the table and keeps its servers', () async {
    final dir = Directory.systemTemp.createTempSync('cattunnel_v24_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/app.db');
    final old = AppDatabase.inMemory(NativeDatabase(file));
    await ServerDataSourceImpl(
      database: old,
      deepLinkManager: _NoDeepLinks(),
    ).addNewServer(request: _data('vpn.example.org'));
    await old.customStatement('DROP TABLE server_address');
    await old.customStatement('PRAGMA user_version = 23');
    await old.close();

    final migrated = AppDatabase.inMemory(NativeDatabase(file));
    addTearDown(migrated.close);
    expect(await migrated.select(migrated.servers).get(), hasLength(1));
    expect(await migrated.select(migrated.serverAddress).get(), isEmpty);
    expect((await migrated.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), 24);
  });
}
