import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/open.dart';
import 'package:trusttunnel/data/database/app_database.dart' hide RoutingMode;
import 'package:trusttunnel/data/datasources/app_split_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/kill_switch_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_config_import.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/mtu_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/native_sources/endpoint_ca_resolver.dart';
import 'package:trusttunnel/data/datasources/native_sources/vpn_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/ru_services_settings_datasource.dart';
import 'package:trusttunnel/data/model/routing_mode.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/vpn_configuration_log_level.dart';
import 'package:trusttunnel/data/ru_lists/ru_lists_service.dart';
import 'package:vpn_plugin/deep_link_manager.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/logs/log_record.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';
import 'package:vpn_plugin/models/query_log_row.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';
import 'package:vpn_plugin/platform_api.g.dart' as p;
import 'package:vpn_plugin/vpn_plugin.dart';

const _v21Columns = [
  'xhttp_pad_frames',
  'xhttp_pad_min_bytes',
  'xhttp_pad_max_bytes',
  'xhttp_pad_budget',
  'transport_tuning',
  'transport_limits',
];

class _CapturingVpnPlugin implements VpnPlugin {
  Configuration? lastStarted;
  Configuration? lastUpdated;

  @override
  Future<void> start({required Configuration configuration}) async {
    lastStarted = configuration;
  }

  @override
  Future<void> startChain({
    required Configuration firstConfiguration,
    required Configuration configuration,
    List<String> firstHopAddresses = const [],
  }) async {
    lastStarted = configuration;
  }

  @override
  Future<void> updateConfiguration({required Configuration? configuration}) async {
    lastUpdated = configuration;
  }

  @override
  Future<void> stop() async {}

  @override
  Future<p.VpnManagerState> getCurrentState() async => p.VpnManagerState.disconnected;

  @override
  Future<p.AppProxyInfo?> getAppProxyInfo() async => null;

  @override
  Stream<p.VpnManagerState> get states => const Stream.empty();

  @override
  Stream<QueryLogRow> get queryLog => const Stream.empty();

  @override
  Stream<ConnectFailure> get connectFailures => const Stream.empty();

  @override
  Stream<NetDiagnostic> get netDiagnostics => const Stream.empty();

  @override
  Stream<int> get tunnelPings => const Stream.empty();

  @override
  Stream<String> get endpointAddresses => const Stream.empty();

  @override
  Stream<String> get p2pAddresses => const Stream.empty();

  @override
  Stream<ChainHopState> get hopStates => const Stream.empty();

  @override
  Stream<ChainHopFailure> get hopFailures => const Stream.empty();

  @override
  Future<List<LogRecord>> exportLogsFor(List<String> paths) async => const [];

  @override
  Future<List<String>> fetchLogsPath() async => const [];

  @override
  Future<void> clearLogs() async {}
}

class _FakeKillSwitch implements KillSwitchSettingsDataSource {
  @override
  Future<bool> isEnabled() async => false;
  @override
  Future<void> setEnabled(bool enabled) async {}
}

class _FakeMtu implements MtuSettingsDataSource {
  @override
  Future<int> getValue() async => 1280;
  @override
  Future<void> setValue(int mtu) async {}
}

class _FakeRuServices implements RuServicesSettingsDataSource {
  @override
  Future<bool> isEnabled() async => false;
  @override
  Future<void> setEnabled(bool enabled) async {}
  @override
  Future<List<String>> getRules() async => const [];
  @override
  Future<void> setRules(List<String> rules) async {}
}

class _FakeAppSplit implements AppSplitSettingsDataSource {
  @override
  Future<AppSplitMode> getMode() async => AppSplitMode.off;
  @override
  Future<void> setMode(AppSplitMode mode) async {}
  @override
  Future<List<String>> getApps(AppSplitMode mode) async => const [];
  @override
  Future<void> setApps(AppSplitMode mode, List<String> packages) async {}
  @override
  Future<bool> getAutoRuCn() async => false;
  @override
  Future<void> setAutoRuCn(bool enabled) async {}
  @override
  Future<List<String>> getForcedVpn() async => const [];
  @override
  Future<void> setForcedVpn(List<String> packages) async {}
}

class _FakeCaResolver implements EndpointCaResolver {
  @override
  Future<String> certificateFor(ServerData server) async => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('cattunnel/apps'),
      (_) async => const <String>[],
    );
    if (Platform.isLinux && File('/usr/lib/x86_64-linux-gnu/libsqlite3.so.0').existsSync()) {
      open.overrideFor(OperatingSystem.linux, () => DynamicLibrary.open('libsqlite3.so.0'));
    }
  });

  test('NineLives PAD settings (0x5A..0x5D) roundtrip from tt:// link through Drift DB to engine TOML', () async {
    final db = AppDatabase.inMemory(NativeDatabase.memory());
    addTearDown(db.close);
    final manager = DeepLinkManagerImpl();
    final serverDs = ServerDataSourceImpl(database: db, deepLinkManager: manager);
    final key = base64Encode(List<int>.generate(32, (i) => i + 5));

    final link = manager.buildLink(
      endpoint: Endpoint(
        name: 'NL-Pad',
        hostName: 'nl.example.org',
        addresses: const ['203.0.113.10:443'],
        username: 'alice',
        password: 'pw',
        upStreamProtocol: UpStreamProtocol.http2,
        hasIpv6: false,
        xhttpEnabled: true,
        xhttpPath: '/api/v2/',
        xhttpServerKey: key,
        xhttpPadFrames: 4,
        xhttpPadMinBytes: 24,
        xhttpPadMaxBytes: 96,
        xhttpPadBudget: 2048,
      ),
    );

    final decoded = await manager.getConfigurationByBase64(base64: link);
    final imported = serverDataFromEndpoint(decoded.endpoint, routingProfileId: '1');
    expect(imported.xhttpPadFrames, 4);
    expect(imported.xhttpPadMinBytes, 24);
    expect(imported.xhttpPadMaxBytes, 96);
    expect(imported.xhttpPadBudget, 2048);

    await serverDs.addNewServer(request: imported);
    final stored = (await serverDs.getAllServers()).single.serverData;
    expect(stored.xhttpPadFrames, 4);
    expect(stored.xhttpPadMinBytes, 24);
    expect(stored.xhttpPadMaxBytes, 96);
    expect(stored.xhttpPadBudget, 2048);

    // Exported link from stored server keeps 0x5A..0x5D intact.
    final reExported = serverDs.getDeepLinkForServer(server: stored);
    final reDecoded = await manager.getConfigurationByBase64(base64: reExported);
    expect(reDecoded.endpoint.xhttpPadFrames, 4);
    expect(reDecoded.endpoint.xhttpPadMinBytes, 24);
    expect(reDecoded.endpoint.xhttpPadMaxBytes, 96);
    expect(reDecoded.endpoint.xhttpPadBudget, 2048);

    // VpnDataSourceImpl forwards PAD settings into engine Configuration TOML.
    final plugin = _CapturingVpnPlugin();
    final vpnDs = VpnDataSourceImpl(
      vpnPlugin: plugin,
      killSwitchSettingsDataSource: _FakeKillSwitch(),
      mtuSettingsDataSource: _FakeMtu(),
      ruServicesSettingsDataSource: _FakeRuServices(),
      appSplitSettingsDataSource: _FakeAppSplit(),
      ruListsService: RuListsService(),
      endpointCaResolver: _FakeCaResolver(),
    );
    const profile = RoutingProfileData(
      name: 'Default',
      defaultMode: RoutingMode.bypass,
      bypassRules: [],
      vpnRules: [],
    );

    await vpnDs.start(
      server: stored,
      routingProfile: profile,
      excludedRoutes: const [],
      logLevel: VpnConfigurationLogLevel.info,
    );
    final startToml = const ConfigurationCodec().encode(plugin.lastStarted!);
    expect(startToml, contains('xhttp_pad_frames = 4'));
    expect(startToml, contains('xhttp_pad_min_bytes = 24'));
    expect(startToml, contains('xhttp_pad_max_bytes = 96'));
    expect(startToml, contains('xhttp_pad_budget = 2048'));

    await vpnDs.updateConfiguration(
      server: stored,
      routingProfile: profile,
      excludedRoutes: const [],
      logLevel: VpnConfigurationLogLevel.info,
    );
    final updateToml = const ConfigurationCodec().encode(plugin.lastUpdated!);
    expect(updateToml, contains('xhttp_pad_frames = 4'));
    expect(updateToml, contains('xhttp_pad_min_bytes = 24'));
    expect(updateToml, contains('xhttp_pad_max_bytes = 96'));
    expect(updateToml, contains('xhttp_pad_budget = 2048'));
  });

  test('Drift migration v20 -> v21 adds xhttp_pad_* columns with defaults and is idempotent', () async {
    final dir = Directory.systemTemp.createTempSync('cattunnel_v21_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = File('${dir.path}/app.db');

    var db = AppDatabase.inMemory(NativeDatabase(path));
    for (final col in _v21Columns) {
      await db.customStatement('ALTER TABLE servers DROP COLUMN $col');
    }
    await db.customStatement(
      'INSERT INTO servers (ip_address, name, domain, login, password, vpn_protocol_id, routing_profile_id) '
      "VALUES ('1.2.3.4:443', 'Legacy', 'legacy.example.org', 'u', 'p', 1, 1)",
    );
    await db.customStatement('PRAGMA user_version = 20');
    await db.close();

    db = AppDatabase.inMemory(NativeDatabase(path));
    expect((await db.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), db.schemaVersion);
    final row = await db.select(db.servers).getSingle();
    expect(row.xhttpPadFrames, 0);
    expect(row.xhttpPadMinBytes, 16);
    expect(row.xhttpPadMaxBytes, 128);
    expect(row.xhttpPadBudget, 4096);

    // Re-running v21 migration is harmless.
    await db.customStatement('PRAGMA user_version = 20');
    await db.close();

    db = AppDatabase.inMemory(NativeDatabase(path));
    addTearDown(db.close);
    final row2 = await db.select(db.servers).getSingle();
    expect(row2.name, 'Legacy');
    expect(row2.xhttpPadFrames, 0);
  });
}
