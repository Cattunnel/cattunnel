import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/rows/pad_rows.dart';

/// One way to reach and verify a setting on the 1.6 key form.
sealed class KeyAct {
  const KeyAct();
}

class TypeText extends KeyAct {
  final String rowId;
  final String text;
  final String? fieldKey;
  const TypeText(this.rowId, this.text, {this.fieldKey});
}

class TypeNumber extends KeyAct {
  final String rowId;
  final String numberId;
  final String text;
  const TypeNumber(this.rowId, this.numberId, this.text);
}

class PickChoice extends KeyAct {
  final String rowId;
  final Object value;
  const PickChoice(this.rowId, this.value);
}

class FlipToggle extends KeyAct {
  final String rowId;
  const FlipToggle(this.rowId);
}

class FlipSubscriptionOverride extends KeyAct {
  const FlipSubscriptionOverride();
}

class AttachCertificate extends KeyAct {
  const AttachCertificate();
}

class TypeScheme extends KeyAct {
  final String scheme;
  const TypeScheme(this.scheme);
}

class AddRotationAddress extends KeyAct {
  const AddRotationAddress();
}

class RevealReadOnly extends KeyAct {
  final String rowId;
  final String expectedText;
  final bool tapShowButton;
  const RevealReadOnly(this.rowId, this.expectedText, {this.tapShowButton = false});
}

typedef KeyCase = ({int no, String id, String keyName, KeyAct act, Set<String> changedFields});

/// All 62 settings from ui-16-design.md section А + 2 newly visible key tags
/// (`sni-pool` = 63, `xhttp-server-key` = 64).
final List<KeyCase> keySettingCases = [
  (no: 1, id: 'name', keyName: 'connect', act: const TypeText('name', 'Осло'), changedFields: {'name'}),
  (
    no: 2,
    id: 'override',
    keyName: 'subscription',
    act: const FlipSubscriptionOverride(),
    changedFields: {'subscriptionOverride'},
  ),
  (
    no: 3,
    id: 'address',
    keyName: 'connect',
    act: const TypeText('address', '198.51.100.99:8443'),
    changedFields: {'ipAddress'},
  ),
  (
    no: 4,
    id: 'domain',
    keyName: 'connect',
    act: const TypeText('domain', 'new.example.org'),
    changedFields: {'domain'},
  ),
  (no: 5, id: 'username', keyName: 'connect', act: const TypeText('username', 'bob'), changedFields: {'username'}),
  (no: 6, id: 'password', keyName: 'connect', act: const TypeText('password', 'other'), changedFields: {'password'}),
  (
    no: 7,
    id: 'certificate',
    keyName: 'connect',
    act: const AttachCertificate(),
    changedFields: {'certificate'},
  ),
  (
    no: 8,
    id: 'method-http3',
    keyName: 'connect',
    act: const PickChoice('method', KeyMethod.http3),
    changedFields: {'vpnProtocol'},
  ),
  (
    no: 9,
    id: 'sni',
    keyName: 'connect',
    act: const TypeText('sni', 'cdn2.example.org'),
    changedFields: {'customSni'},
  ),
  (
    no: 10,
    id: 'tls-auth-key',
    keyName: 'connect',
    act: const TypeText('tls-auth-key', 'ffeeddccbbaa99887766554433221100'),
    changedFields: {'tlsAuthKey'},
  ),
  (no: 11, id: 'block-quic', keyName: 'connect', act: const FlipToggle('block-quic'), changedFields: {'blockQuic'}),
  (
    no: 12,
    id: 'keepalive',
    keyName: 'connect',
    act: const FlipToggle('keepalive'),
    changedFields: {'keepaliveIntervalSecs'},
  ),
  (
    no: 13,
    id: 'keepalive-interval',
    keyName: 'full',
    act: const TypeNumber('keepalive-interval', 'keepaliveInterval', '90'),
    changedFields: {'keepaliveIntervalSecs'},
  ),
  (
    no: 14,
    id: 'keepalive-signal',
    keyName: 'full',
    act: const PickChoice('keepalive-signal', 'ping'),
    changedFields: {'keepaliveSignal'},
  ),
  (
    no: 15,
    id: 'session-lifetime',
    keyName: 'full',
    act: const TypeNumber('session-lifetime', 'sessionLifetime', '1800'),
    changedFields: {'sessionLifetimeSecs'},
  ),
  (no: 16, id: 'cattail', keyName: 'cattail', act: const FlipToggle('cattail'), changedFields: {'cattailEnabled'}),
  (
    no: 17,
    id: 'cattail-ports',
    keyName: 'cattail',
    act: const TypeText('cattail-ports', '30000-31000'),
    changedFields: {'cattailPorts'},
  ),
  (
    no: 18,
    id: 'cattail-key',
    keyName: 'cattail',
    act: const TypeText('cattail-key', '//79/Pv6+fj39vX08/Lx8O/u7ezr6uno5+bl5OPi4eA='),
    changedFields: {'cattailKey'},
  ),
  (
    no: 19,
    id: 'cattail-pattern',
    keyName: 'cattail',
    act: const TypeText('cattail-pattern', 'stop=3'),
    changedFields: {'cattailPattern'},
  ),
  (
    no: 20,
    id: 'antidpi',
    keyName: 'connect',
    act: const PickChoice('antidpi', ServerData.antiDpiAuto),
    changedFields: {'antiDpi', 'antiDpiMode'},
  ),
  (
    no: 21,
    id: 'desync',
    keyName: 'full',
    act: const TypeText('desync', '-d7'),
    changedFields: {'antiDpiDesync'},
  ),
  (
    no: 22,
    id: 'tls-profile',
    keyName: 'connect',
    act: const PickChoice('tls-profile', 'firefox'),
    changedFields: {'tlsProfile'},
  ),
  (
    no: 23,
    id: 'method-ninelives',
    keyName: 'connect',
    act: const PickChoice('method', KeyMethod.nineLives),
    changedFields: {'xhttpEnabled'},
  ),
  (
    no: 24,
    id: 'xhttp-path',
    keyName: 'ninelives',
    act: const TypeText('xhttp-path', '/other'),
    changedFields: {'xhttpPath'},
  ),
  (
    no: 25,
    id: 'xhttp-encryption',
    keyName: 'ninelives',
    act: const RevealReadOnly('xhttp-encryption', 'сервер прислал ключ'),
    changedFields: {},
  ),
  (
    no: 26,
    id: 'pad-tech',
    keyName: 'connect',
    act: const PickChoice('pad-tech', PadTech.catWhiskers),
    changedFields: {'padMode', 'padScheme'},
  ),
  (
    no: 27,
    id: 'pad-mode',
    keyName: 'full',
    act: const PickChoice('pad-mode', 'h2'),
    changedFields: {'padMode'},
  ),
  (
    no: 28,
    id: 'xhttp-tls-pad',
    keyName: 'ninelives_custom_pad',
    act: const FlipToggle('xhttp-tls-pad'),
    changedFields: {'xhttpTlsPad'},
  ),
  (
    no: 29,
    id: 'pad-scheme',
    keyName: 'full',
    act: const TypeScheme('v=1;hdr=16-96/2;sbuf=8192;buf=65536'),
    changedFields: {'padScheme'},
  ),
  (
    no: 30,
    id: 'pad06',
    keyName: 'ninelives',
    act: const FlipToggle('pad06'),
    changedFields: {'xhttpPadFrames'},
  ),
  (
    no: 31,
    id: 'pad06-frames',
    keyName: 'ninelives_custom_pad',
    act: const TypeNumber('pad06-frames', 'xhttpPadFrames', '7'),
    changedFields: {'xhttpPadFrames'},
  ),
  (
    no: 32,
    id: 'pad06-min',
    keyName: 'ninelives_custom_pad',
    act: const TypeNumber('pad06-bytes', 'xhttpPadMinBytes', '20'),
    changedFields: {'xhttpPadMinBytes'},
  ),
  (
    no: 33,
    id: 'pad06-max',
    keyName: 'ninelives_custom_pad',
    act: const TypeNumber('pad06-bytes', 'xhttpPadMaxBytes', '900'),
    changedFields: {'xhttpPadMaxBytes'},
  ),
  (
    no: 34,
    id: 'pad06-budget',
    keyName: 'ninelives_custom_pad',
    act: const TypeNumber('pad06-budget', 'xhttpPadBudget', '5000'),
    changedFields: {'xhttpPadBudget'},
  ),
  (
    no: 35,
    id: 'h2pad',
    keyName: 'connect',
    act: const FlipToggle('h2pad'),
    changedFields: {'h2PaddingFrames'},
  ),
  (
    no: 36,
    id: 'h2pad-frames',
    keyName: 'full',
    act: const TypeNumber('h2pad-frames', 'paddingFrames', '8'),
    changedFields: {'h2PaddingFrames'},
  ),
  (
    no: 37,
    id: 'h2pad-frames-min',
    keyName: 'full',
    act: const TypeNumber('h2pad-frames', 'paddingFramesMin', '1'),
    changedFields: {'h2PaddingFramesMin'},
  ),
  (
    no: 38,
    id: 'h2pad-per-stream',
    keyName: 'full',
    act: const FlipToggle('h2pad-per-stream'),
    changedFields: {'h2PaddingPerStream'},
  ),
  (
    no: 39,
    id: 'h2pad-min',
    keyName: 'full',
    act: const TypeNumber('h2pad-bytes', 'paddingMinBytes', '5'),
    changedFields: {'h2PaddingMinBytes'},
  ),
  (
    no: 40,
    id: 'h2pad-max',
    keyName: 'full',
    act: const TypeNumber('h2pad-bytes', 'paddingMaxBytes', '64'),
    changedFields: {'h2PaddingMaxBytes'},
  ),
  (
    no: 41,
    id: 'h2pad-stream',
    keyName: 'full',
    act: const TypeNumber('h2pad-stream', 'paddingStreamBytes', '3000'),
    changedFields: {'h2PaddingStreamBytes'},
  ),
  (
    no: 42,
    id: 'h2pad-session',
    keyName: 'full',
    act: const TypeNumber('h2pad-session', 'paddingSessionBytes', '9000'),
    changedFields: {'h2PaddingSessionBytes'},
  ),
  (
    no: 43,
    id: 'upload-frame',
    keyName: 'xmux_limits',
    act: const TypeNumber('upload-frame', 'uploadFrame', '4096'),
    changedFields: {'connectUploadFrame'},
  ),
  (
    no: 44,
    id: 'conns-min',
    keyName: 'xmux_limits',
    act: const TypeNumber('conns', 'XmuxConnsMin', '2'),
    changedFields: {'connectXmux'},
  ),
  (
    no: 45,
    id: 'conns-max',
    keyName: 'xmux_limits',
    act: const TypeNumber('conns', 'XmuxConnsMax', '1'),
    changedFields: {'connectXmux'},
  ),
  (
    no: 46,
    id: 'streams-min',
    keyName: 'xmux_limits',
    act: const TypeNumber('streams', 'XmuxStreamsMin', '8'),
    changedFields: {'connectXmux'},
  ),
  (
    no: 47,
    id: 'streams-max',
    keyName: 'xmux_limits',
    act: const TypeNumber('streams', 'XmuxStreamsMax', '12'),
    changedFields: {'connectXmux'},
  ),
  (
    no: 48,
    id: 'pause-min',
    keyName: 'xmux_limits',
    act: const TypeNumber('pause', 'XmuxPauseMin', '3500'),
    changedFields: {'connectXmux'},
  ),
  (
    no: 49,
    id: 'pause-max',
    keyName: 'xmux_limits',
    act: const TypeNumber('pause', 'XmuxPauseMax', '8000'),
    changedFields: {'connectXmux'},
  ),
  (
    no: 50,
    id: 'handshakes',
    keyName: 'xmux_limits',
    act: const TypeNumber('handshakes', 'XmuxHpm', '2'),
    changedFields: {'connectXmux'},
  ),
  (
    no: 51,
    id: 'lifetime-min',
    keyName: 'xmux_limits',
    act: const TypeNumber('lifetime', 'XmuxLifetimeMin', '700'),
    changedFields: {'connectXmux'},
  ),
  (
    no: 52,
    id: 'lifetime-max',
    keyName: 'xmux_limits',
    act: const TypeNumber('lifetime', 'XmuxLifetimeMax', '1100'),
    changedFields: {'connectXmux'},
  ),
  (
    no: 53,
    id: 'headers',
    keyName: 'connect',
    act: const RevealReadOnly('headers', 'user-agent'),
    changedFields: {},
  ),
  (
    no: 54,
    id: 'profile',
    keyName: 'connect',
    act: const PickChoice('routing-profile', '77'),
    changedFields: {'routingProfileId'},
  ),
  (
    no: 55,
    id: 'dns',
    keyName: 'connect',
    act: const TypeText('dns', '192.0.2.1\n192.0.2.2'),
    changedFields: {'dnsServers'},
  ),
  (no: 56, id: 'ipv6', keyName: 'connect', act: const FlipToggle('ipv6'), changedFields: {'ipv6'}),
  (no: 57, id: 'ru-exit', keyName: 'connect', act: const FlipToggle('ru-exit'), changedFields: {'ruExit'}),
  (
    no: 58,
    id: 'rotation',
    keyName: 'rotation',
    act: const FlipToggle('rotation'),
    changedFields: {'rotationEnabled'},
  ),
  (
    no: 59,
    id: 'rotation-address',
    keyName: 'rotation',
    act: const TypeText('rotation-addresses', '198.51.100.30:443', fieldKey: 'rotation-address-0'),
    changedFields: {'rotationAddresses'},
  ),
  (
    no: 60,
    id: 'rotation-sni',
    keyName: 'rotation',
    act: const TypeText('rotation-addresses', 'd.example.org', fieldKey: 'rotation-sni-0'),
    changedFields: {'rotationAddresses'},
  ),
  (
    no: 61,
    id: 'rotation-min',
    keyName: 'rotation',
    act: const TypeNumber('rotation-term', 'rotationMin', '300'),
    changedFields: {'rotationMinSecs'},
  ),
  (
    no: 62,
    id: 'rotation-max',
    keyName: 'rotation',
    act: const TypeNumber('rotation-term', 'rotationMax', '3000'),
    changedFields: {'rotationMaxSecs'},
  ),
  (
    no: 63,
    id: 'sni-pool',
    keyName: 'full',
    act: const RevealReadOnly('sni-pool', 'a.example.org\nb.example.org'),
    changedFields: {},
  ),
  (
    no: 64,
    id: 'xhttp-server-key',
    keyName: 'ninelives',
    act: const RevealReadOnly(
      'xhttp-server-key',
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
      tapShowButton: true,
    ),
    changedFields: {},
  ),
];
