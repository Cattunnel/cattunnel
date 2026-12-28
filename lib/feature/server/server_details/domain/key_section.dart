import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';

/// The list behind «Все настройки ключа», in the order it is shown.
enum KeySection { access, look, bypass, nineLives, pad, catTail, pool, keepalive, rotation, dns, headers, p2p }

/// How the data travels: one choice for the person, two fields in the key.
enum KeyMethod {
  connect,
  nineLives,
  http3
  ;

  static KeyMethod of(ServerData data) => data.vpnProtocol == VpnProtocol.quic
      ? http3
      : data.xhttpEnabled
      ? nineLives
      : connect;
}
