import 'package:trusttunnel/data/model/server_p2p_data.dart';

/// Persistence interface for Home (P2P) server settings (`server_p2p`).
abstract class ServerP2pDataSource {
  Future<ServerP2pData?> getByServerId({required String serverId});

  Future<Map<String, ServerP2pData>> getAll();

  /// Inserts or updates P2P settings for [serverId]. When `data.remember` is
  /// false, any stored `lastAddress` / `lastSeen` is cleared.
  Future<void> save({required String serverId, required ServerP2pData data});

  /// Stores the last verified global address reported by the engine, unless
  /// `remember` is false for [serverId] (in which case nothing is saved).
  Future<void> recordLastAddress({
    required String serverId,
    required String address,
    DateTime? seenAt,
  });

  /// Erases `lastAddress` and `lastSeen` for [serverId].
  Future<void> forgetLastAddress({required String serverId});

  /// Updates `remember`; turning it off also erases `lastAddress` and `lastSeen`.
  Future<void> setRemember({required String serverId, required bool remember});

  /// Updates `knockFirst`.
  Future<void> setKnockFirst({required String serverId, required bool knockFirst});

  Future<void> delete({required String serverId});
}
