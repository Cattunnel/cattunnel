import 'package:trusttunnel/common/utils/host_port.dart';
import 'package:trusttunnel/data/datasources/server_address_datasource.dart';
import 'package:trusttunnel/data/model/server.dart';

/// The IP where a server given by name last answered with its certificate.
class ServerAddressRepository {
  final ServerAddressDataSource _addresses;

  const ServerAddressRepository({required ServerAddressDataSource addresses}) : _addresses = addresses;

  Future<String?> lastAddress(Server server) async {
    final name = _nameOf(server);

    return name == null ? null : _addresses.ipOf(serverId: server.id, host: name);
  }

  Future<void> saveAddress(Server server, String ip) async {
    final name = _nameOf(server);
    if (name != null) await _addresses.save(serverId: server.id, host: name, ip: ip);
  }

  static String? _nameOf(Server server) => serverNameOf(parseHostPort(server.serverData.ipAddress).$1);
}
