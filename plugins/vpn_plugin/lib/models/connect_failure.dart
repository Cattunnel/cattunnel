/// Why the engine couldn't reach the server (own engine build, PingFailure
/// in net/utils.h; names documented in trusttunnel/README.md "Failure Names").
/// Sent right before the state change it explains; the official engine never
/// sends one.
enum ConnectFailure {
  /// No TCP connection (refused, unreachable, timed out), or QUIC failed.
  connect('connect'),

  /// TCP connected, the ClientHello went out, the connection was reset or
  /// closed: an SNI block, or the server refused it.
  helloReset('hello_reset'),

  /// TCP connected, the ClientHello went out, nothing came back in time:
  /// what a filter "freezing" the address looks like. Retrying with other
  /// tricks only extends the freeze.
  helloNoAnswer('hello_no_answer'),

  /// The `[outbound_socks5]` section is invalid or conflicts with other
  /// settings of the second hop.
  proxyConfig('proxy_config'),

  /// No connection to the loopback/outbound SOCKS5 proxy, or its name could
  /// not be resolved.
  proxyUnreachable('proxy_unreachable'),

  /// The SOCKS5 proxy did not accept the username and password.
  proxyAuth('proxy_auth'),

  /// The proxy does not speak SOCKS5 or rejected the request.
  proxyError('proxy_error'),

  /// The first hop's proxy could not reach the second server or resolve its
  /// name.
  proxyServerUnreachable('proxy_server_unreachable'),

  /// The second server refused the connection opened through the first hop.
  proxyServerRefused('proxy_server_refused'),

  /// The second server did not answer the proxy in time.
  proxyServerTimeout('proxy_server_timeout'),

  /// `[endpoint.p2p]`: the home server is not registered at the rendezvous
  /// services.
  p2pOffline('p2p_offline'),

  /// `[endpoint.p2p]`: no rendezvous service answered.
  p2pNoService('p2p_no_service'),

  /// `[endpoint.p2p]`: the home server is online, but NAT did not allow a
  /// direct path.
  p2pNoPath('p2p_no_path'),

  /// `[endpoint.p2p]`: no rendezvous services are set and the home server did
  /// not answer at `known_addresses`.
  p2pNoAnswer('p2p_no_answer');

  final String value;

  const ConnectFailure(this.value);

  /// Whether this failure came from the P2P (Home) direct-connection path.
  bool get isP2p =>
      this == p2pOffline || this == p2pNoService || this == p2pNoPath || this == p2pNoAnswer;

  /// Whether this failure came from the outbound SOCKS5 hop of a chain.
  bool get isProxy =>
      this == proxyConfig ||
      this == proxyUnreachable ||
      this == proxyAuth ||
      this == proxyError ||
      this == proxyServerUnreachable ||
      this == proxyServerRefused ||
      this == proxyServerTimeout;

  static ConnectFailure? fromValue(Object? value) => values.where((f) => f.value == value).firstOrNull;
}
