import 'dart:ffi' show DynamicLibrary;
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/open.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/common/utils/routing_profile_utils.dart';
import 'package:trusttunnel/data/database/app_database.dart' hide RoutingMode, RoutingProfile;
import 'package:trusttunnel/data/datasources/app_split_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/kill_switch_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_config_import.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/mtu_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/native_sources/endpoint_ca_resolver.dart';
import 'package:trusttunnel/data/datasources/native_sources/vpn_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/ru_services_settings_datasource.dart';
import 'package:trusttunnel/data/model/routing_mode.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/vpn_configuration_log_level.dart';
import 'package:trusttunnel/data/ru_lists/ru_lists_service.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_form_session.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_form.dart';
import 'package:vpn_plugin/deep_link_manager.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/logs/log_record.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';
import 'package:vpn_plugin/models/query_log_row.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';
import 'package:vpn_plugin/platform_api.g.dart' as p;
import 'package:vpn_plugin/vpn_plugin.dart';

class _CapturingVpnPlugin implements VpnPlugin {
  Configuration? lastStarted;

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
  Future<void> updateConfiguration({required Configuration? configuration}) async {}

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

const _ownerWildcardScheme = 'v=1;tls=64-320/*;hdr=16-96/*;data=16-128/*@20;cap=16384;sbuf=8192;buf=262144';

final _defaultProfile = RoutingProfile(
  id: RoutingProfileUtils.defaultRoutingProfileId,
  data: const RoutingProfileData(
    name: 'По умолчанию',
    defaultMode: RoutingMode.vpn,
    bypassRules: [],
    vpnRules: [],
  ),
);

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

  testWidgets('C1: wildcard PAD scheme survives tt:// decode -> DB -> screen -> engine TOML intact', (tester) async {
    final stored = await tester.runAsync(() async {
      final db = AppDatabase.inMemory(NativeDatabase.memory());
      addTearDown(db.close);
      final manager = DeepLinkManagerImpl();
      final serverDs = ServerDataSourceImpl(database: db, deepLinkManager: manager);

      final link = manager.buildLink(
        endpoint: const Endpoint(
          name: 'WildcardPad',
          hostName: 'pad.example.org',
          addresses: ['203.0.113.10:443'],
          username: 'alice',
          password: 'pw',
          upStreamProtocol: UpStreamProtocol.http2,
          hasIpv6: false,
          tuning: TransportTuning(
            padMode: PadMode.tls,
            padScheme: _ownerWildcardScheme,
          ),
        ),
      );

      final decoded = await manager.getConfigurationByBase64(base64: link);
      expect(decoded.endpoint.tuning.padScheme, _ownerWildcardScheme);

      final imported = serverDataFromEndpoint(decoded.endpoint, routingProfileId: '1');
      expect(imported.padScheme, _ownerWildcardScheme);

      await serverDs.addNewServer(request: imported);
      return (await serverDs.getAllServers()).single.serverData;
    });

    expect(stored, isNotNull);
    expect(stored!.padScheme, _ownerWildcardScheme);

    await tester.binding.setSurfaceSize(const Size(420, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final session = KeyFormSession(
      page: const KeySectionPage(KeySection.pad),
      openRows: const {'pad-scheme'},
    )..padCustomPicked = true;
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: Localization.supportedLocales,
        localizationsDelegates: Localization.localizationDelegates,
        theme: AppTheme(ThemePalette.light).data,
        home: Scaffold(
          body: ServerDetailsScope.forTest(
            data: stored,
            initialData: stored,
            routingProfiles: [_defaultProfile],
            child: SingleChildScrollView(child: ServerDetailsForm(session: session)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(_ownerWildcardScheme), findsWidgets);

    final toml = await tester.runAsync(() async {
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

      await vpnDs.start(
        server: stored,
        routingProfile: _defaultProfile.data,
        excludedRoutes: const [],
        logLevel: VpnConfigurationLogLevel.info,
      );
      return const ConfigurationCodec().encode(plugin.lastStarted!);
    });
    expect(toml, contains('pad_scheme = "$_ownerWildcardScheme"'));
  });

  test('Q2: clearing padScheme stays empty after clampToCeiling and DB roundtrip, while unset inherits ceiling', () async {
    const keyScheme = 'v=1;tls=64-320/8;hdr=16-96/2;cap=16384;sbuf=8192;buf=65536';
    const ceiling = TransportTuning(padMode: PadMode.h2, padScheme: keyScheme);

    // Unset tuning (neither edited nor cleared) inherits key scheme from ceiling.
    const unset = TransportTuning(padMode: PadMode.h2);
    expect(unset.clampToCeiling(ceiling).padScheme, keyScheme);

    // Explicitly cleared by user stays empty even when ceiling has keyScheme.
    final cleared = ceiling.copyWith(padScheme: '');
    final effective = cleared.clampToCeiling(ceiling);
    expect(effective.padScheme, '');

    // Survives JSON persistence and Drift DB roundtrip.
    final roundtripped = TransportTuning.decodeJson(effective.encodeJson());
    expect(roundtripped.clampToCeiling(ceiling).padScheme, '');

    final db = AppDatabase.inMemory(NativeDatabase.memory());
    addTearDown(db.close);
    final serverDs = ServerDataSourceImpl(database: db, deepLinkManager: DeepLinkManagerImpl());

    final server = ServerData.empty(
      name: 'ClearedPad',
      ipAddress: '203.0.113.11:443',
      domain: 'clear.example.org',
      username: 'bob',
      password: 'pw',
      routingProfileId: '1',
      transportTuning: cleared,
      transportLimits: ceiling,
    );
    await serverDs.addNewServer(request: server);
    final stored = (await serverDs.getAllServers()).single.serverData;
    expect(stored.padScheme, '');
    expect(stored.effectiveTransportTuning.padScheme, '');
  });
}
