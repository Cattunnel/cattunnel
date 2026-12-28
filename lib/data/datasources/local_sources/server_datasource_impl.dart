import 'package:drift/drift.dart';
import 'package:trusttunnel/common/utils/certificate_encoders.dart';
import 'package:trusttunnel/data/database/app_database.dart' as db;
import 'package:trusttunnel/data/datasources/local_sources/favorite_key.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_config_import.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_p2p_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/server_datasource.dart';
import 'package:trusttunnel/data/model/certificate.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/server_p2p_data.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:vpn_plugin/deep_link_manager.dart';

/// {@template server_data_source_impl}
/// Drift-backed implementation of [ServerDataSource].
///
/// Server records are stored in the `servers` table, while DNS server entries
/// are stored in `dnsServers` and linked by `serverId`.
///
/// ### Consistency notes
/// Some operations update multiple tables (server row + DNS rows). If strict
/// atomicity is required, wrap these calls in a Drift transaction at a higher
/// layer.
/// {@endtemplate}
class ServerDataSourceImpl implements ServerDataSource {
  /// Drift database used for persistence.
  final db.AppDatabase database;

  final DeepLinkManager deepLinkManager;

  /// {@macro server_data_source_impl}
  ServerDataSourceImpl({
    required this.database,
    required this.deepLinkManager,
  });

  /// {@macro server_data_source_add_new_server}
  @override
  Future<Server> addNewServer({required ServerData request}) async {
    final id = await database.servers.insertOnConflictUpdate(
      db.ServersCompanion.insert(
        ipAddress: request.ipAddress,
        name: request.name,
        domain: request.domain,
        login: request.username,
        password: request.password,
        vpnProtocolId: request.vpnProtocol.value,
        ipv6Enabled: Value(request.ipv6),
        subscriptionOverride: Value(request.subscriptionOverride),
        antiDpi: Value(request.antiDpi),
        antiDpiMode: Value(request.antiDpiMode),
        tlsProfile: Value(request.tlsProfile),
        clientRandomAuthKey: Value(request.tlsAuthKey),
        antiDpiDesync: Value(request.antiDpiDesync),
        h2PaddingFrames: Value(request.h2PaddingFrames),
        h2PaddingFramesMin: Value(request.h2PaddingFramesMin),
        h2PaddingPerStream: Value(request.h2PaddingPerStream),
        h2PaddingMinBytes: Value(request.h2PaddingMinBytes),
        h2PaddingMaxBytes: Value(request.h2PaddingMaxBytes),
        h2PaddingStreamBytes: Value(request.h2PaddingStreamBytes),
        h2PaddingSessionBytes: Value(request.h2PaddingSessionBytes),
        keepaliveIntervalSecs: Value(request.keepaliveIntervalSecs),
        keepaliveSignal: Value(request.keepaliveSignal),
        sessionLifetimeSecs: Value(request.sessionLifetimeSecs),
        xhttpEnabled: Value(request.xhttpEnabled),
        xhttpPath: Value(request.xhttpPath),
        xhttpServerKey: Value(request.xhttpServerKey),
        xhttpPadFrames: Value(request.xhttpPadFrames),
        xhttpPadMinBytes: Value(request.xhttpPadMinBytes),
        xhttpPadMaxBytes: Value(request.xhttpPadMaxBytes),
        xhttpPadBudget: Value(request.xhttpPadBudget),
        transportTuning: Value(request.effectiveTransportTuning),
        transportLimits: Value(request.transportLimits),
        sniPool: Value(request.sniPool),
        rotationAddresses: Value(request.rotationAddresses),
        rotationEnabled: Value(request.rotationEnabled),
        rotationMinSecs: Value(request.rotationMinSecs),
        rotationMaxSecs: Value(request.rotationMaxSecs),
        cattailEnabled: Value(request.cattailEnabled),
        cattailPorts: Value(request.cattailPorts),
        cattailKey: Value(request.cattailKey),
        cattailPattern: Value(request.cattailPattern),
        xhttpEncryptionEnabled: Value(request.xhttpEncryptionEnabled),
        blockQuic: Value(request.blockQuic),
        ruExit: Value(request.ruExit),
        tlsPrefix: const Value(null),
        routingProfileId: int.parse(
          request.routingProfileId,
        ),
        customSni: Value(request.customSni),
      ),
    );

    await database.dnsServers.insertAll(
      request.dnsServers.map(
        (s) => db.DnsServersCompanion.insert(
          serverId: id,
          data: s,
        ),
      ),
    );

    if (request.certificate != null) {
      await database.certificateTable.insertOnConflictUpdate(
        CertificateEncoder(serverId: id).convert(request.certificate!),
      );
    }

    ServerP2pData? savedP2p;
    if (request.p2p case final p2p?) {
      savedP2p = p2p.remember ? p2p : p2p.copyWith(lastAddress: '', clearLastSeen: true);
      await _upsertP2p(id, savedP2p);
    }

    return Server(
      id: id.toString(),
      serverData: ServerData(
        name: request.name,
        ipAddress: request.ipAddress,
        domain: request.domain,
        username: request.username,
        password: request.password,
        vpnProtocol: request.vpnProtocol,
        routingProfileId: request.routingProfileId,
        dnsServers: request.dnsServers,
        ipv6: request.ipv6,
        antiDpi: request.antiDpi,
        antiDpiMode: request.antiDpiMode,
        tlsProfile: request.tlsProfile,
        tlsAuthKey: request.tlsAuthKey,
        antiDpiDesync: request.antiDpiDesync,
        h2PaddingFrames: request.h2PaddingFrames,
        h2PaddingFramesMin: request.h2PaddingFramesMin,
        h2PaddingPerStream: request.h2PaddingPerStream,
        h2PaddingMinBytes: request.h2PaddingMinBytes,
        h2PaddingMaxBytes: request.h2PaddingMaxBytes,
        h2PaddingStreamBytes: request.h2PaddingStreamBytes,
        h2PaddingSessionBytes: request.h2PaddingSessionBytes,
        keepaliveIntervalSecs: request.keepaliveIntervalSecs,
        keepaliveSignal: request.keepaliveSignal,
        sessionLifetimeSecs: request.sessionLifetimeSecs,
        xhttpEnabled: request.xhttpEnabled,
        xhttpPath: request.xhttpPath,
        xhttpServerKey: request.xhttpServerKey,
        xhttpPadFrames: request.xhttpPadFrames,
        xhttpPadMinBytes: request.xhttpPadMinBytes,
        xhttpPadMaxBytes: request.xhttpPadMaxBytes,
        xhttpPadBudget: request.xhttpPadBudget,
        transportTuning: request.effectiveTransportTuning,
        transportLimits: request.transportLimits,
        sniPool: request.sniPool,
        rotationAddresses: request.rotationAddresses,
        rotationEnabled: request.rotationEnabled,
        rotationMinSecs: request.rotationMinSecs,
        rotationMaxSecs: request.rotationMaxSecs,
        cattailEnabled: request.cattailEnabled,
        cattailPorts: request.cattailPorts,
        cattailKey: request.cattailKey,
        cattailPattern: request.cattailPattern,
        xhttpEncryptionEnabled: request.xhttpEncryptionEnabled,
        blockQuic: request.blockQuic,
        ruExit: request.ruExit,
        certificate: request.certificate,
        tlsPrefix: request.tlsPrefix,
        customSni: request.customSni,
        p2p: savedP2p,
      ),
    );
  }

  /// {@macro server_data_source_get_all_servers}
  ///
  /// This method loads server rows first, then loads DNS rows for all servers,
  /// and finally assembles [RawServer] instances.
  @override
  Future<List<Server>> getAllServers() async {
    final serversRows = await database.select(database.servers).get();
    if (serversRows.isEmpty) return [];

    final certs = await database.select(database.certificateTable).get();

    final certsMap = {for (final c in certs) c.serverId: c};

    final p2pRows = await database.select(database.serverP2p).get();
    final p2pMap = {for (final p in p2pRows) p.serverId: ServerP2pDataSourceImpl.fromRow(p)};

    final subscriptionNames = await _loadSubscriptionNames();
    final favorites = await _loadFavoriteKeys();

    final serverIds = serversRows.map((s) => s.id).toList();

    final dnsRows = await _loadDnsAddresses({
      ...serverIds.map(
        (e) => e.toString(),
      ),
    });

    final dnsByServer = <int, List<String>>{};
    for (final d in dnsRows) {
      (dnsByServer[d.serverId] ??= <String>[]).add(d.data);
    }

    return serversRows.map(
      (e) {
        final rawCert = certsMap[e.id];
        final cert = rawCert == null ? null : _parseCert(rawCert);

        return Server(
          id: e.id.toString(),
          favorite: favorites.contains(favoriteKey(rowId: e.id, name: e.name, subscriptionId: e.subscriptionId)),
          subscriptionPosition: e.subscriptionPosition,
          serverData: ServerData(
            name: e.name,
            ipAddress: e.ipAddress,
            domain: e.domain,
            username: e.login,
            password: e.password,
            vpnProtocol: VpnProtocol.values.firstWhere((p) => p.value == e.vpnProtocolId),
            dnsServers: dnsByServer[e.id] ?? const <String>[],
            routingProfileId: e.routingProfileId.toString(),
            certificate: cert,
            tlsPrefix: e.tlsPrefix,
            ipv6: e.ipv6Enabled,
            antiDpi: e.antiDpi,
            antiDpiMode: e.antiDpiMode,
            tlsProfile: e.tlsProfile,
            tlsAuthKey: e.clientRandomAuthKey,
            antiDpiDesync: e.antiDpiDesync,
            h2PaddingFrames: e.h2PaddingFrames,
            h2PaddingFramesMin: e.h2PaddingFramesMin,
            h2PaddingPerStream: e.h2PaddingPerStream,
            h2PaddingMinBytes: e.h2PaddingMinBytes,
            h2PaddingMaxBytes: e.h2PaddingMaxBytes,
            h2PaddingStreamBytes: e.h2PaddingStreamBytes,
            h2PaddingSessionBytes: e.h2PaddingSessionBytes,
            keepaliveIntervalSecs: e.keepaliveIntervalSecs,
            keepaliveSignal: e.keepaliveSignal,
            sessionLifetimeSecs: e.sessionLifetimeSecs,
            xhttpEnabled: e.xhttpEnabled,
            xhttpPath: e.xhttpPath,
            xhttpServerKey: e.xhttpServerKey,
            xhttpPadFrames: e.xhttpPadFrames,
            xhttpPadMinBytes: e.xhttpPadMinBytes,
            xhttpPadMaxBytes: e.xhttpPadMaxBytes,
            xhttpPadBudget: e.xhttpPadBudget,
            transportTuning: e.transportTuning,
            transportLimits: e.transportLimits,
            sniPool: e.sniPool,
            rotationAddresses: e.rotationAddresses,
            rotationEnabled: e.rotationEnabled,
            rotationMinSecs: e.rotationMinSecs,
            rotationMaxSecs: e.rotationMaxSecs,
            cattailEnabled: e.cattailEnabled,
            cattailPorts: e.cattailPorts,
            cattailKey: e.cattailKey,
            cattailPattern: e.cattailPattern,
            xhttpEncryptionEnabled: e.xhttpEncryptionEnabled,
            blockQuic: e.blockQuic,
            ruExit: e.ruExit,
            selected: e.selected,
            customSni: e.customSni,
            subscriptionOverride: e.subscriptionOverride,
            missingFromSubscription: e.missingFromSubscription,
            subscriptionId: e.subscriptionId?.toString(),
            subscriptionName: e.subscriptionId == null ? null : subscriptionNames[e.subscriptionId],
            p2p: p2pMap[e.id],
          ),
        );
      },
    ).toList();
  }

  Future<Set<String>> _loadFavoriteKeys() async {
    final rows = await database.select(database.favoriteServers).get();

    return {for (final row in rows) row.favKey};
  }

  @override
  Future<void> setFavorite({required String serverId, required bool favorite}) async {
    final row = await (database.select(
      database.servers,
    )..where((s) => s.id.equals(int.parse(serverId)))).getSingleOrNull();
    if (row == null) return;

    final key = favoriteKey(rowId: row.id, name: row.name, subscriptionId: row.subscriptionId);
    if (favorite) {
      await database.favoriteServers.insertOnConflictUpdate(db.FavoriteServersCompanion.insert(favKey: key));
    } else {
      await database.favoriteServers.deleteWhere((f) => f.favKey.equals(key));
    }
  }

  Future<Map<int, String>> _loadSubscriptionNames() async {
    final rows = await database.select(database.subscriptions).get();

    return {for (final row in rows) row.id: row.name};
  }

  /// {@macro server_data_source_set_selected_server_id}
  @override
  Future<void> setSelectedServerId({required String? id}) => database.transaction(() async {
    final updatePreviousChains = database.chains.update()..where((c) => c.selected.equals(true));
    await updatePreviousChains.write(const db.ChainsCompanion(selected: Value(false)));

    final updatePrevious = database.servers.update()..where((e) => e.selected.equals(true));
    await updatePrevious.write(const db.ServersCompanion(selected: Value(false)));

    if (id != null) {
      final updateCurrent = database.servers.update()..where((e) => e.id.equals(int.parse(id)));
      await updateCurrent.write(const db.ServersCompanion(selected: Value(true)));
    }

    // A server the subscription dropped while it was selected stays only while
    // it is selected (see syncServersForSubscription): drop it now.
    final stale = await (database.select(database.servers)
          ..where((s) => s.missingFromSubscription.equals(true) & s.selected.equals(false)))
        .get();
    for (final row in stale) {
      await (database.chainHops.update()..where((h) => h.serverId.equals(row.id))).write(
        const db.ChainHopsCompanion(serverId: Value(null)),
      );
      await database.serverP2p.deleteWhere((p) => p.serverId.equals(row.id));
      await database.dnsServers.deleteWhere((d) => d.serverId.equals(row.id));
      await database.certificateTable.deleteWhere((c) => c.serverId.equals(row.id));
      await database.serverAddress.deleteWhere((a) => a.serverId.equals(row.id));
      await database.servers.deleteWhere((s) => s.id.equals(row.id));
    }
  });

  /// {@macro server_data_source_remove_server}
  @override
  Future<void> removeServer({required String serverId}) => database.transaction(() async {
    final parsedId = int.parse(serverId);
    await (database.chainHops.update()..where((h) => h.serverId.equals(parsedId))).write(
      const db.ChainHopsCompanion(serverId: Value(null)),
    );
    await database.serverP2p.deleteWhere((p) => p.serverId.equals(parsedId));
    await database.dnsServers.deleteWhere((d) => d.serverId.equals(parsedId));
    await database.certificateTable.deleteWhere((c) => c.serverId.equals(parsedId));
    await database.serverAddress.deleteWhere((a) => a.serverId.equals(parsedId));
    await database.servers.deleteWhere((e) => e.id.equals(parsedId));
    // A manual server never comes back; a subscription one may, with its mark.
    await database.favoriteServers.deleteWhere(
      (f) => f.favKey.equals(favoriteKey(rowId: parsedId, name: '', subscriptionId: null)),
    );
  });

  /// {@macro server_data_source_set_new_server}
  ///
  /// DNS entries are fully replaced: existing rows are deleted and then the new
  /// list is inserted.
  @override
  Future<void> setNewServer({required String id, required ServerData request}) async {
    await database.transaction(() async {
      final parsedId = int.parse(id);

      final update = database.servers.update()..where((e) => e.id.equals(parsedId));

      // A renamed subscription server keeps its favorite mark (keyed by name).
      final before = await (database.select(database.servers)..where((e) => e.id.equals(parsedId))).getSingleOrNull();
      if (before != null && before.subscriptionId != null && before.name != request.name) {
        final oldKey = favoriteKey(rowId: parsedId, name: before.name, subscriptionId: before.subscriptionId);
        final newKey = favoriteKey(rowId: parsedId, name: request.name, subscriptionId: before.subscriptionId);
        final wasFavorite = await (database.select(
          database.favoriteServers,
        )..where((f) => f.favKey.equals(oldKey))).getSingleOrNull();
        if (wasFavorite != null) {
          await database.favoriteServers.deleteWhere((f) => f.favKey.equals(oldKey));
          await database.favoriteServers.insertOnConflictUpdate(db.FavoriteServersCompanion.insert(favKey: newKey));
        }
      }

      await database.dnsServers.deleteWhere((e) => e.serverId.equals(parsedId));
      await database.dnsServers.insertAll(
        request.dnsServers.map(
          (s) => db.DnsServersCompanion.insert(
            serverId: parsedId,
            data: s,
          ),
        ),
      );

      await update.write(
        db.ServersCompanion(
          name: Value(request.name),
          ipAddress: Value(request.ipAddress),
          domain: Value(request.domain),
          login: Value(request.username),
          password: Value(request.password),
          vpnProtocolId: Value(request.vpnProtocol.value),
          routingProfileId: Value(
            int.parse(request.routingProfileId),
          ),
          ipv6Enabled: Value(request.ipv6),
          subscriptionOverride: Value(request.subscriptionOverride),
          antiDpi: Value(request.antiDpi),
          antiDpiMode: Value(request.antiDpiMode),
          tlsProfile: Value(request.tlsProfile),
          clientRandomAuthKey: Value(request.tlsAuthKey),
          antiDpiDesync: Value(request.antiDpiDesync),
          h2PaddingFrames: Value(request.h2PaddingFrames),
          h2PaddingFramesMin: Value(request.h2PaddingFramesMin),
          h2PaddingPerStream: Value(request.h2PaddingPerStream),
          h2PaddingMinBytes: Value(request.h2PaddingMinBytes),
          h2PaddingMaxBytes: Value(request.h2PaddingMaxBytes),
          h2PaddingStreamBytes: Value(request.h2PaddingStreamBytes),
          h2PaddingSessionBytes: Value(request.h2PaddingSessionBytes),
          keepaliveIntervalSecs: Value(request.keepaliveIntervalSecs),
          keepaliveSignal: Value(request.keepaliveSignal),
          sessionLifetimeSecs: Value(request.sessionLifetimeSecs),
          xhttpEnabled: Value(request.xhttpEnabled),
          xhttpPath: Value(request.xhttpPath),
          xhttpServerKey: Value(request.xhttpServerKey),
          xhttpPadFrames: Value(request.xhttpPadFrames),
          xhttpPadMinBytes: Value(request.xhttpPadMinBytes),
          xhttpPadMaxBytes: Value(request.xhttpPadMaxBytes),
          xhttpPadBudget: Value(request.xhttpPadBudget),
        transportTuning: Value(request.effectiveTransportTuning),
        transportLimits: Value(request.transportLimits),
          sniPool: Value(request.sniPool),
          rotationAddresses: Value(request.rotationAddresses),
          rotationEnabled: Value(request.rotationEnabled),
          rotationMinSecs: Value(request.rotationMinSecs),
          rotationMaxSecs: Value(request.rotationMaxSecs),
          cattailEnabled: Value(request.cattailEnabled),
          cattailPorts: Value(request.cattailPorts),
          cattailKey: Value(request.cattailKey),
          cattailPattern: Value(request.cattailPattern),
          xhttpEncryptionEnabled: Value(request.xhttpEncryptionEnabled),
          blockQuic: Value(request.blockQuic),
          ruExit: Value(request.ruExit),
          tlsPrefix: const Value(null),
          customSni: Value(request.customSni),
        ),
      );

      final cert = request.certificate;

      if (cert != null) {
        await database.certificateTable.insertOnConflictUpdate(
          CertificateEncoder(serverId: parsedId).convert(cert),
        );
      } else {
        await database.certificateTable.deleteWhere((c) => c.serverId.equals(parsedId));
      }

      if (request.p2p case final p2p?) {
        await _upsertP2p(
          parsedId,
          p2p.remember ? p2p : p2p.copyWith(lastAddress: '', clearLastSeen: true),
        );
      } else {
        await database.serverP2p.deleteWhere((p) => p.serverId.equals(parsedId));
      }
    });
  }

  /// {@macro server_data_source_get_server_by_id}
  ///
  /// Throws a generic [Exception] when the server row does not exist.
  @override
  Future<Server> getServerById({required String id}) async {
    final parsedId = int.parse(id);

    final server = await (database.select(
      database.servers,
    )..where((e) => e.id.equals(parsedId))).getSingleOrNull();

    if (server == null) {
      throw Exception('Server not found');
    }

    final dnsServers = await _loadDnsAddresses({id});

    final cert = await (database.select(
      database.certificateTable,
    )..where((e) => e.serverId.equals(parsedId))).getSingleOrNull();

    final p2pRow = await (database.select(
      database.serverP2p,
    )..where((e) => e.serverId.equals(parsedId))).getSingleOrNull();

    String? subscriptionName;
    if (server.subscriptionId != null) {
      final subscription = await (database.select(
        database.subscriptions,
      )..where((s) => s.id.equals(server.subscriptionId!))).getSingleOrNull();
      subscriptionName = subscription?.name;
    }

    final favorites = await _loadFavoriteKeys();

    return Server(
      id: server.id.toString(),
      favorite: favorites.contains(
        favoriteKey(rowId: server.id, name: server.name, subscriptionId: server.subscriptionId),
      ),
      subscriptionPosition: server.subscriptionPosition,
      serverData: ServerData(
        name: server.name,
        ipAddress: server.ipAddress,
        domain: server.domain,
        username: server.login,
        password: server.password,
        vpnProtocol: VpnProtocol.values.firstWhere((p) => p.value == server.vpnProtocolId),
        dnsServers: dnsServers.map((e) => e.data).toList(),
        routingProfileId: server.routingProfileId.toString(),
        selected: server.selected,
        ipv6: server.ipv6Enabled,
        antiDpi: server.antiDpi,
        antiDpiMode: server.antiDpiMode,
        tlsProfile: server.tlsProfile,
        tlsAuthKey: server.clientRandomAuthKey,
        antiDpiDesync: server.antiDpiDesync,
        h2PaddingFrames: server.h2PaddingFrames,
        h2PaddingFramesMin: server.h2PaddingFramesMin,
        h2PaddingPerStream: server.h2PaddingPerStream,
        h2PaddingMinBytes: server.h2PaddingMinBytes,
        h2PaddingMaxBytes: server.h2PaddingMaxBytes,
        h2PaddingStreamBytes: server.h2PaddingStreamBytes,
        h2PaddingSessionBytes: server.h2PaddingSessionBytes,
        keepaliveIntervalSecs: server.keepaliveIntervalSecs,
        keepaliveSignal: server.keepaliveSignal,
        sessionLifetimeSecs: server.sessionLifetimeSecs,
        xhttpEnabled: server.xhttpEnabled,
        xhttpPath: server.xhttpPath,
        xhttpServerKey: server.xhttpServerKey,
        xhttpPadFrames: server.xhttpPadFrames,
        xhttpPadMinBytes: server.xhttpPadMinBytes,
        xhttpPadMaxBytes: server.xhttpPadMaxBytes,
        xhttpPadBudget: server.xhttpPadBudget,
        transportTuning: server.transportTuning,
        transportLimits: server.transportLimits,
        sniPool: server.sniPool,
        rotationAddresses: server.rotationAddresses,
        rotationEnabled: server.rotationEnabled,
        rotationMinSecs: server.rotationMinSecs,
        rotationMaxSecs: server.rotationMaxSecs,
        cattailEnabled: server.cattailEnabled,
        cattailPorts: server.cattailPorts,
        cattailKey: server.cattailKey,
        cattailPattern: server.cattailPattern,
        xhttpEncryptionEnabled: server.xhttpEncryptionEnabled,
        blockQuic: server.blockQuic,
        ruExit: server.ruExit,
        tlsPrefix: server.tlsPrefix,
        certificate: cert == null ? null : _parseCert(cert),
        customSni: server.customSni,
        subscriptionName: subscriptionName,
        subscriptionId: server.subscriptionId?.toString(),
        subscriptionOverride: server.subscriptionOverride,
        missingFromSubscription: server.missingFromSubscription,
        p2p: p2pRow == null ? null : ServerP2pDataSourceImpl.fromRow(p2pRow),
      ),
    );
  }

  Future<void> _upsertP2p(int serverId, ServerP2pData p2p) => database.serverP2p.insertOnConflictUpdate(
    db.ServerP2pCompanion.insert(
      serverId: Value(serverId),
      key: p2p.key,
      services: Value(p2p.services),
      mask: Value(p2p.mask),
      known: Value(p2p.known),
      lastAddress: Value(p2p.remember ? p2p.lastAddress : ''),
      lastSeen: Value(p2p.remember ? p2p.lastSeen?.toIso8601String() : null),
      remember: Value(p2p.remember),
      knockFirst: Value(p2p.knockFirst),
    ),
  );

  @override
  Future<ServerData> getServerByBase64({
    required String base64,
    required String routingProfileId,
  }) async {
    final configuration = await deepLinkManager.getConfigurationByBase64(base64: base64);

    return serverDataFromEndpoint(configuration.endpoint, routingProfileId: routingProfileId);
  }

  @override
  ServerData getServerFromConfig({
    required String config,
    required String routingProfileId,
  }) => serverDataFromConfigFile(config, routingProfileId: routingProfileId);

  @override
  String getDeepLinkForServer({required ServerData server}) =>
      deepLinkManager.buildLink(endpoint: endpointFromServerData(server));

  /// Loads DNS server rows for the given server ids.
  ///
  /// Rows are returned in insertion order (ascending by row id).
  Future<List<db.DnsServer>> _loadDnsAddresses(Set<String> serversIds) async {
    final parsedIds = serversIds.map(int.parse).toSet();

    final select = database.select(database.dnsServers)
      ..where((r) => r.serverId.isIn(parsedIds))
      ..orderBy(
        [
          (r) => OrderingTerm.asc(
            r.rowId,
          ),
        ],
      );

    return select.get();
  }

  Certificate _parseCert(db.CertificateTableData input) => const CertificateDecoder().convert(input);
}
