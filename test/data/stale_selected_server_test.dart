import 'dart:ffi';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/open.dart';
import 'package:trusttunnel/data/database/app_database.dart' hide Server;
import 'package:trusttunnel/data/datasources/local_sources/server_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/subscription_datasource_impl.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:vpn_plugin/deep_link_manager.dart';

class _NoLinks implements DeepLinkManager {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ServerData _entry(String name) => ServerData.empty(
  name: name,
  ipAddress: '192.0.2.${name.codeUnitAt(0)}:443',
  domain: '${name.toLowerCase()}.example.org',
  username: 'bob',
  password: 'pw',
);

/// 15.12: a server renamed or removed in the subscription stayed in the list
/// when it was the selected one, next to its replacement. It must stay while it
/// is selected (a connection may be using it) and go as soon as another server
/// is selected.
void main() {
  late AppDatabase database;
  late SubscriptionDataSourceImpl subscriptions;
  late ServerDataSourceImpl serverSource;
  late int subscriptionId;

  setUpAll(() {
    if (Platform.isLinux && File('/usr/lib/x86_64-linux-gnu/libsqlite3.so.0').existsSync()) {
      open.overrideFor(OperatingSystem.linux, () => DynamicLibrary.open('libsqlite3.so.0'));
    }
  });

  setUp(() async {
    database = AppDatabase.inMemory(NativeDatabase.memory());
    subscriptions = SubscriptionDataSourceImpl(database: database);
    serverSource = ServerDataSourceImpl(database: database, deepLinkManager: _NoLinks());
    subscriptionId = await database
        .into(database.subscriptions)
        .insert(SubscriptionsCompanion.insert(name: 'Family', url: 'https://example.org/sub'));
  });

  tearDown(() => database.close());

  Future<void> refresh(List<String> names) =>
      subscriptions.syncServersForSubscription(id: subscriptionId.toString(), servers: names.map(_entry).toList());

  Future<List<String>> names() async => (await serverSource.getAllServers()).map((s) => s.serverData.name).toList();

  Future<Server> byName(String name) async =>
      (await serverSource.getAllServers()).firstWhere((s) => s.serverData.name == name);

  test('the selected server that left the subscription stays while it is selected', () async {
    await refresh(['A TEST', 'B']);
    await serverSource.setSelectedServerId(id: (await byName('A TEST')).id);
    await refresh(['A', 'B']);

    expect(await names(), containsAll(['A TEST', 'A', 'B']));
  });

  test('it goes as soon as another server is selected', () async {
    await refresh(['A TEST', 'B']);
    await serverSource.setSelectedServerId(id: (await byName('A TEST')).id);
    await refresh(['A', 'B']);
    await serverSource.setSelectedServerId(id: (await byName('A')).id);

    expect(await names(), unorderedEquals(['A', 'B']));
  });

  test('it stays if it came back to the subscription before another server was selected', () async {
    await refresh(['A', 'B']);
    await serverSource.setSelectedServerId(id: (await byName('A')).id);
    await refresh(['B']);
    await refresh(['A', 'B']);
    await serverSource.setSelectedServerId(id: (await byName('B')).id);

    expect(await names(), unorderedEquals(['A', 'B']));
  });

  test('a server kept above the subscription is never removed', () async {
    await refresh(['A', 'B']);
    final a = await byName('A');
    await (database.update(database.servers)..where((s) => s.id.equals(int.parse(a.id))))
        .write(const ServersCompanion(subscriptionOverride: Value(true)));
    await serverSource.setSelectedServerId(id: a.id);
    await refresh(['B']);
    await serverSource.setSelectedServerId(id: (await byName('B')).id);

    expect(await names(), unorderedEquals(['A', 'B']));
  });

  test('selecting a manual server also clears a stale subscription row', () async {
    await refresh(['A', 'B']);
    await serverSource.setSelectedServerId(id: (await byName('A')).id);
    await refresh(['B']);
    await serverSource.setSelectedServerId(id: null);

    expect(await names(), unorderedEquals(['B']));
  });
}
