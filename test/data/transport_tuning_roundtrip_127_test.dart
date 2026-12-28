import 'dart:ffi';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/open.dart';
import 'package:trusttunnel/data/database/app_database.dart' hide RoutingMode;
import 'package:trusttunnel/data/datasources/local_sources/server_config_import.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_datasource_impl.dart';
import 'package:vpn_plugin/deep_link_manager.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/socks.dart';
import 'package:vpn_plugin/models/tun.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';
import 'package:vpn_plugin/models/vpn_mode.dart';

void main() {
  setUpAll(() {
    if (Platform.isLinux && File('/usr/lib/x86_64-linux-gnu/libsqlite3.so.0').existsSync()) {
      open.overrideFor(OperatingSystem.linux, () => DynamicLibrary.open('libsqlite3.so.0'));
    }
  });

  test('tt:// 0x5E..0x71 persists through Drift v22 and enforces server key ceiling', () async {
    const keyLimits = TransportTuning(
      connectUploadFrame: 4096,
      xhttpUploadFrame: 8192,
      connectXmux: XmuxSettings(
        connsMin: 2,
        connsMax: 3,
        streamsMin: 12,
        streamsMax: 24,
        handshakePauseMinMs: 2500,
        handshakePauseMaxMs: 5000,
        handshakesPerMin: 2,
        tlsLifetimeMinSecs: 0,
        tlsLifetimeMaxSecs: 0,
      ),
      xhttpXmux: XmuxSettings(
        connsMin: 2,
        connsMax: 3,
        streamsMin: 10,
        streamsMax: 20,
        handshakePauseMinMs: 2500,
        handshakePauseMaxMs: 5000,
        handshakesPerMin: 2,
        tlsLifetimeMinSecs: 1800,
        tlsLifetimeMaxSecs: 2400,
      ),
    );
    final link = DeepLinkManagerImpl().buildLink(
      endpoint: const Endpoint(
        name: 'XmuxServer',
        hostName: 'vpn.example.org',
        addresses: ['198.51.100.7:443'],
        username: 'alice',
        password: 'pw',
        upStreamProtocol: UpStreamProtocol.http2,
        hasIpv6: true,
        xhttpEnabled: true,
        xhttpPath: '/api/v2/',
        tuning: keyLimits,
      ),
    );

    final decoded = await DeepLinkManagerImpl().getConfigurationByBase64(base64: link);
    final imported = serverDataFromEndpoint(decoded.endpoint, routingProfileId: '1');
    expect(imported.transportTuning, keyLimits);
    expect(imported.transportLimits, keyLimits);

    final db = AppDatabase.inMemory(NativeDatabase.memory());
    addTearDown(db.close);
    final ds = ServerDataSourceImpl(
      database: db,
      deepLinkManager: DeepLinkManagerImpl(),
    );
    final saved = await ds.addNewServer(request: imported);
    final reloaded = (await ds.getAllServers()).singleWhere((s) => s.id == saved.id);
    expect(reloaded.serverData.transportTuning, keyLimits);
    expect(reloaded.serverData.transportLimits, keyLimits);

    // User attempts to raise values above key ceiling -> effectiveTransportTuning clamps them back!
    final attempted = reloaded.serverData.copyWith(
      transportTuning: const TransportTuning(
        xhttpUploadFrame: 12000,
        connectXmux: XmuxSettings(
          connsMin: 4,
          connsMax: 10,
          streamsMin: 30,
          streamsMax: 100,
          handshakePauseMinMs: 500,
          handshakePauseMaxMs: 1000,
          handshakesPerMin: 20,
          tlsLifetimeMinSecs: 0,
          tlsLifetimeMaxSecs: 0,
        ),
        xhttpXmux: XmuxSettings(
          connsMin: 1,
          connsMax: 12,
          streamsMin: 5,
          streamsMax: 80,
          handshakePauseMinMs: 500,
          handshakePauseMaxMs: 1000,
          handshakesPerMin: 20,
          tlsLifetimeMinSecs: 300,
          tlsLifetimeMaxSecs: 5000,
        ),
      ),
    );
    await ds.setNewServer(id: saved.id, request: attempted);
    final clampedRow = (await ds.getAllServers()).singleWhere((s) => s.id == saved.id);
    final eff = clampedRow.serverData.effectiveTransportTuning;
    expect(eff.connectUploadFrame, 4096);
    expect(eff.xhttpUploadFrame, 8192);
    expect(eff.connectXmux.connsMax, 3);
    expect(eff.connectXmux.handshakesPerMin, 2);
    expect(eff.xhttpXmux.connsMin, 1);
    expect(eff.xhttpXmux.connsMax, 3);
    expect(eff.xhttpXmux.streamsMin, 5);
    expect(eff.xhttpXmux.streamsMax, 20);
    expect(eff.xhttpXmux.tlsLifetimeMinSecs, 1800);
    expect(eff.xhttpXmux.tlsLifetimeMaxSecs, 2400);

    final toml = const ConfigurationEncoder().convert(
      Configuration(
        vpnMode: VpnMode.general,
        endpoint: endpointFromServerData(clampedRow.serverData),
        tun: const Tun(),
        socks: const Socks(),
      ),
    );
    expect(toml, contains('connect_upload_frame = 4096'));
    expect(toml, contains('xhttp_upload_frame = 8192'));
    expect(toml, contains('xhttp_xmux_conns_max = 3'));
    expect(toml, contains('xhttp_xmux_streams_max = 20'));
  });

  test('Drift migration v21 -> v22 adds transport_tuning and transport_limits idempotently', () async {
    final dir = Directory.systemTemp.createTempSync('cattunnel_v22_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = File('${dir.path}/app.db');

    var db = AppDatabase.inMemory(NativeDatabase(path));
    await db.customStatement('ALTER TABLE servers DROP COLUMN transport_tuning');
    await db.customStatement('ALTER TABLE servers DROP COLUMN transport_limits');
    await db.customStatement(
      'INSERT INTO servers (ip_address, name, domain, login, password, vpn_protocol_id, routing_profile_id) '
      "VALUES ('1.2.3.4:443', 'Legacy21', 'legacy.example.org', 'u', 'p', 1, 1)",
    );
    await db.customStatement('PRAGMA user_version = 21');
    await db.close();

    db = AppDatabase.inMemory(NativeDatabase(path));
    expect((await db.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), db.schemaVersion);
    final row = await db.select(db.servers).getSingle();
    expect(row.transportTuning, const TransportTuning());
    expect(row.transportLimits, const TransportTuning());

    await db.customStatement('PRAGMA user_version = 21');
    await db.close();

    db = AppDatabase.inMemory(NativeDatabase(path));
    addTearDown(db.close);
    final row2 = await db.select(db.servers).getSingle();
    expect(row2.name, 'Legacy21');
    expect(row2.transportTuning, const TransportTuning());
  });
}
