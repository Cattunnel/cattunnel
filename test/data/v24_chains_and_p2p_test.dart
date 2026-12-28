import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/open.dart';
import 'package:trusttunnel/data/database/app_database.dart' hide RoutingMode, RoutingProfile, Server;
import 'package:trusttunnel/data/database/secret_column.dart';
import 'package:trusttunnel/data/datasources/local_sources/auto_connect_on_launch_settings_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/chain_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_p2p_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/subscription_datasource_impl.dart';
import 'package:trusttunnel/data/model/active_target.dart';
import 'package:trusttunnel/data/model/chain.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/server_p2p_data.dart';
import 'package:trusttunnel/data/model/subscription_data.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/data/repository/active_target_repository.dart';
import 'package:trusttunnel/data/repository/chain_repository.dart';
import 'package:trusttunnel/data/repository/server_p2p_repository.dart';
import 'package:vpn_plugin/deep_link_manager.dart';

const _p2pKey = 'CzBVep/E6Q4zWH2ix+wRNluApcrvFDleg6jN8hc8YYY=';

ServerData _ordinary(String name, {String ip = '192.0.2.10:443'}) => ServerData(
  name: name,
  ipAddress: ip,
  domain: 'vpn.example.org',
  username: 'u',
  password: 'p',
  vpnProtocol: VpnProtocol.http2,
  dnsServers: const [],
  routingProfileId: '1',
  ipv6: true,
);

ServerData _home(String name, {bool remember = true, bool knockFirst = true, String lastAddress = ''}) => ServerData(
  name: name,
  ipAddress: '',
  domain: 'home.example.org',
  username: 'u',
  password: 'p',
  vpnProtocol: VpnProtocol.quic,
  dnsServers: const [],
  routingProfileId: '1',
  ipv6: true,
  p2p: ServerP2pData(
    key: _p2pKey,
    services: const ['192.0.2.10:3478', '198.51.100.20:3478'],
    known: const ['203.0.113.7:51820'],
    lastAddress: lastAddress,
    remember: remember,
    knockFirst: knockFirst,
  ),
);

void main() {
  setUpAll(() {
    if (Platform.isLinux && File('/usr/lib/x86_64-linux-gnu/libsqlite3.so.0').existsSync()) {
      open.overrideFor(OperatingSystem.linux, () => DynamicLibrary.open('libsqlite3.so.0'));
    }
    SecretColumn.useKey(Uint8List.fromList(List<int>.generate(32, (i) => i + 1)));
  });

  late AppDatabase database;
  late ServerDataSourceImpl serverDs;
  late ChainDataSourceImpl chainDs;
  late ServerP2pDataSourceImpl p2pDs;
  late SubscriptionDataSourceImpl subscriptionDs;
  late ChainRepositoryImpl chainRepo;
  late ServerP2pRepositoryImpl p2pRepo;
  late ActiveTargetRepositoryImpl activeTargetRepo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    database = AppDatabase.inMemory(NativeDatabase.memory());
    serverDs = ServerDataSourceImpl(database: database, deepLinkManager: DeepLinkManagerImpl());
    chainDs = ChainDataSourceImpl(database: database);
    p2pDs = ServerP2pDataSourceImpl(database: database);
    subscriptionDs = SubscriptionDataSourceImpl(database: database);
    chainRepo = ChainRepositoryImpl(chainDataSource: chainDs);
    p2pRepo = ServerP2pRepositoryImpl(dataSource: p2pDs);
    activeTargetRepo = ActiveTargetRepositoryImpl(
      serverDataSource: serverDs,
      chainDataSource: chainDs,
      autoConnectDataSource: AutoConnectOnLaunchSettingsDataSourceImpl(preferences: prefs),
    );
  });

  tearDown(() => database.close());

  test('migration from v23 to v24 creates all four tables and unique index', () async {
    final dir = Directory.systemTemp.createTempSync('cattunnel_v24_all_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/app.db');

    final old = AppDatabase.inMemory(NativeDatabase(file));
    await ServerDataSourceImpl(
      database: old,
      deepLinkManager: DeepLinkManagerImpl(),
    ).addNewServer(request: _ordinary('Oslo'));
    for (final table in const ['chain_hops', 'chains', 'server_p2p', 'server_address']) {
      await old.customStatement('DROP TABLE IF EXISTS $table');
    }
    await old.customStatement('PRAGMA user_version = 23');
    await old.close();

    final migrated = AppDatabase.inMemory(NativeDatabase(file));
    addTearDown(migrated.close);

    expect((await migrated.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), 24);
    expect(await migrated.select(migrated.servers).get(), hasLength(1));
    expect(await migrated.select(migrated.chains).get(), isEmpty);
    expect(await migrated.select(migrated.chainHops).get(), isEmpty);
    expect(await migrated.select(migrated.serverP2p).get(), isEmpty);
    expect(await migrated.select(migrated.serverAddress).get(), isEmpty);

    // Unique partial index on chains(selected) WHERE selected = 1 exists and is enforced.
    await migrated.customStatement("INSERT INTO chains(name, selected, position) VALUES ('C1', 1, 0)");
    await expectLater(
      migrated.customStatement("INSERT INTO chains(name, selected, position) VALUES ('C2', 1, 1)"),
      throwsA(isA<Object>()),
    );
  });

  test('Home (P2P) server lives in the server list and encrypts key + last_address', () async {
    final ordinary = await serverDs.addNewServer(request: _ordinary('Oslo'));
    final home = await serverDs.addNewServer(
      request: _home('Home', lastAddress: '203.0.113.99:51820'),
    );

    final all = await serverDs.getAllServers();
    expect(all.map((s) => s.id), containsAll([ordinary.id, home.id]));

    final loadedHome = await serverDs.getServerById(id: home.id);
    expect(loadedHome.serverData.isP2p, isTrue);
    expect(loadedHome.serverData.p2p!.key, _p2pKey);
    expect(loadedHome.serverData.p2p!.services, ['192.0.2.10:3478', '198.51.100.20:3478']);
    expect(loadedHome.serverData.p2p!.known, ['203.0.113.7:51820']);
    expect(loadedHome.serverData.p2p!.lastAddress, '203.0.113.99:51820');

    // Raw SQL columns are encrypted via SecretColumn, never plaintext.
    final raw = await database
        .customSelect('SELECT key, last_address FROM server_p2p WHERE server_id = ${home.id}')
        .getSingle();
    final rawKey = raw.read<String>('key');
    final rawLast = raw.read<String>('last_address');
    expect(SecretColumn.isSealed(rawKey), isTrue);
    expect(SecretColumn.isSealed(rawLast), isTrue);
    expect(rawKey, isNot(contains(_p2pKey)));
    expect(rawLast, isNot(contains('203.0.113.99')));
  });

  test('ServerP2pRepository: remember=false erases last_address and refuses to save new ones', () async {
    final home = await serverDs.addNewServer(request: _home('Home'));

    await p2pRepo.recordLastAddress(
      serverId: home.id,
      address: '203.0.113.55:51820',
      seenAt: DateTime.utc(2026, 12, 24, 14, 20),
    );
    var saved = await p2pRepo.getByServerId(serverId: home.id);
    expect(saved!.lastAddress, '203.0.113.55:51820');
    expect(saved.lastSeen, DateTime.utc(2026, 12, 24, 14, 20));

    // Turning remember off clears last_address and last_seen immediately.
    await p2pRepo.setRemember(serverId: home.id, remember: false);
    saved = await p2pRepo.getByServerId(serverId: home.id);
    expect(saved!.remember, isFalse);
    expect(saved.lastAddress, isEmpty);
    expect(saved.lastSeen, isNull);

    // Subsequent engine reports are ignored while remember is false.
    await p2pRepo.recordLastAddress(serverId: home.id, address: '203.0.113.77:51820');
    saved = await p2pRepo.getByServerId(serverId: home.id);
    expect(saved!.lastAddress, isEmpty);
    expect(saved.lastSeen, isNull);

    // Forget button clears last_address while keeping remember=true.
    await p2pRepo.setRemember(serverId: home.id, remember: true);
    await p2pRepo.recordLastAddress(serverId: home.id, address: '203.0.113.88:51820');
    expect((await p2pRepo.getByServerId(serverId: home.id))!.lastAddress, '203.0.113.88:51820');
    await p2pRepo.forgetLastAddress(serverId: home.id);
    saved = await p2pRepo.getByServerId(serverId: home.id);
    expect(saved!.remember, isTrue);
    expect(saved.lastAddress, isEmpty);
    expect(saved.lastSeen, isNull);
  });

  test('transactional selection guarantees a server and a chain are never selected together', () async {
    final oslo = await serverDs.addNewServer(request: _ordinary('Oslo', ip: '192.0.2.1:443'));
    final reykjavik = await serverDs.addNewServer(request: _ordinary('Reykjavik', ip: '192.0.2.2:443'));
    final home = await serverDs.addNewServer(request: _home('Home'));
    final chain = await chainRepo.addChain(
      request: ChainData(
        name: 'Oslo > Reykjavik',
        hops: [
          ChainHop(position: 0, serverId: oslo.id, serverName: 'Oslo'),
          ChainHop(position: 1, serverId: reykjavik.id, serverName: 'Reykjavik', padOff: true),
        ],
      ),
    );

    // Select ordinary server.
    await activeTargetRepo.selectServer(oslo.id);
    expect(await activeTargetRepo.getSelected(), isA<OrdinaryServerTarget>());
    expect(await chainRepo.getSelectedChain(), isNull);

    // Switch to chain: server is unselected in the same transaction.
    await activeTargetRepo.selectChain(chain.id);
    final selectedChain = await activeTargetRepo.getSelected();
    expect(selectedChain, isA<ChainTarget>());
    final ct = selectedChain! as ChainTarget;
    expect(ct.firstServer?.id, oslo.id);
    expect(ct.secondServer?.id, reykjavik.id);
    expect(ct.secondHopPadOff, isTrue);
    expect(ct.isReady, isTrue);
    expect((await serverDs.getAllServers()).where((s) => s.serverData.selected), isEmpty);

    // Switch to Home server: chain is unselected in the same transaction.
    await activeTargetRepo.selectServer(home.id);
    final selectedHome = await activeTargetRepo.getSelected();
    expect(selectedHome, isA<HomeServerTarget>());
    expect(await chainRepo.getSelectedChain(), isNull);
  });

  test('subscription deleting a server sets chain_hops.server_id to NULL while keeping server_name', () async {
    final sub = await subscriptionDs.addSubscription(
      request: const SubscriptionData(name: 'Family', url: 'https://sub.example.org/a'),
    );
    await subscriptionDs.syncServersForSubscription(
      id: sub.id!,
      servers: [_ordinary('Oslo', ip: '192.0.2.1:443'), _ordinary('Reykjavik', ip: '192.0.2.2:443')],
    );
    final servers = await serverDs.getAllServers();
    final oslo = servers.firstWhere((s) => s.serverData.name == 'Oslo');
    final reykjavik = servers.firstWhere((s) => s.serverData.name == 'Reykjavik');

    final chain = await chainRepo.addChain(
      request: ChainData(
        name: 'Oslo > Reykjavik',
        hops: [
          ChainHop(position: 0, serverId: oslo.id, serverName: 'Oslo'),
          ChainHop(position: 1, serverId: reykjavik.id, serverName: 'Reykjavik'),
        ],
      ),
    );

    // Subscription drops Reykjavik.
    await subscriptionDs.syncServersForSubscription(
      id: sub.id!,
      servers: [_ordinary('Oslo', ip: '192.0.2.1:443')],
    );

    final updatedChain = await chainRepo.getChainById(id: chain.id);
    expect(updatedChain, isNotNull);
    expect(updatedChain!.firstHop!.serverId, oslo.id);
    expect(updatedChain.secondHop!.serverId, isNull);
    expect(updatedChain.secondHop!.serverName, 'Reykjavik');
    expect(updatedChain.hasMissingServer, isTrue);

    final resolved = await activeTargetRepo.resolveChain(updatedChain);
    expect(resolved.isReady, isFalse);
    expect(resolved.missingServerName, 'Reykjavik');
  });
}
