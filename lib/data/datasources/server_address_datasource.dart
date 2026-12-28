/// The IP where a server given by name was last reached with the right
/// certificate, by server.
abstract class ServerAddressDataSource {
  /// The saved IP of [serverId], or null when there is none or it belongs to
  /// another name (the key was edited).
  Future<String?> ipOf({required String serverId, required String host});

  Future<void> save({required String serverId, required String host, required String ip});
}
