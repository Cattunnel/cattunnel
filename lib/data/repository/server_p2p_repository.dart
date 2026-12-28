import 'package:trusttunnel/data/datasources/server_p2p_datasource.dart';
import 'package:trusttunnel/data/model/server_p2p_data.dart';

abstract class ServerP2pRepository {
  Future<ServerP2pData?> getByServerId({required String serverId});

  Future<void> save({required String serverId, required ServerP2pData data});

  Future<void> recordLastAddress({
    required String serverId,
    required String address,
    DateTime? seenAt,
  });

  Future<void> forgetLastAddress({required String serverId});

  Future<void> setRemember({required String serverId, required bool remember});

  Future<void> setKnockFirst({required String serverId, required bool knockFirst});

  Future<void> delete({required String serverId});
}

class ServerP2pRepositoryImpl implements ServerP2pRepository {
  final ServerP2pDataSource _dataSource;

  ServerP2pRepositoryImpl({required ServerP2pDataSource dataSource}) : _dataSource = dataSource;

  @override
  Future<ServerP2pData?> getByServerId({required String serverId}) => _dataSource.getByServerId(serverId: serverId);

  @override
  Future<void> save({required String serverId, required ServerP2pData data}) =>
      _dataSource.save(serverId: serverId, data: data);

  @override
  Future<void> recordLastAddress({
    required String serverId,
    required String address,
    DateTime? seenAt,
  }) => _dataSource.recordLastAddress(serverId: serverId, address: address, seenAt: seenAt);

  @override
  Future<void> forgetLastAddress({required String serverId}) => _dataSource.forgetLastAddress(serverId: serverId);

  @override
  Future<void> setRemember({required String serverId, required bool remember}) =>
      _dataSource.setRemember(serverId: serverId, remember: remember);

  @override
  Future<void> setKnockFirst({required String serverId, required bool knockFirst}) =>
      _dataSource.setKnockFirst(serverId: serverId, knockFirst: knockFirst);

  @override
  Future<void> delete({required String serverId}) => _dataSource.delete(serverId: serverId);
}
