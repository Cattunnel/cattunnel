import 'package:trusttunnel/common/utils/host_port.dart';

/// Address helpers shared by the connection checks. The app no longer measures
/// a server by connecting to its address: see ServerLatencyController.
class ServerLatencyTester {
  const ServerLatencyTester._();

  /// Splits a stored address into host/port, defaulting to port 443 when
  /// none is specified - matching how the app already treats addresses
  /// without an explicit port elsewhere (see the export/import link format).
  static (String, int) parseAddress(String address) => parseHostPort(address);
}
