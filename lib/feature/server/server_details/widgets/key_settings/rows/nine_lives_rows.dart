import 'package:flutter/material.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_field_source.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';

final nineLivesRows = [
  KeyRow(
    id: 'method',
    section: KeySection.nineLives,
    onHome: true,
    settings: const {8, 23},
    label: (ln) => ln.keyMethodLabel,
    detail: (ln) => ln.keyMethodDetail,
    hint: (ln) => ln.keyMethodHint,
    keywords: 'протокол protocol http2 http3 quic xhttp connect транспорт transport',
    value: (ln, view) => _methodName(ln, view.method),
    read: (data) => (data.vpnProtocol, data.xhttpEnabled),
    hasKeyTag: (data) => KeyMethod.of(data) != KeyMethod.connect,
    editor: KeyChoice<KeyMethod>(
      options: (_) => [
        KeyOption(KeyMethod.connect, (ln) => ln.keyMethodConnect, hint: (ln) => ln.keyMethodConnectHint),
        KeyOption(KeyMethod.nineLives, (ln) => ln.keyMethodNineLives, hint: (ln) => ln.expertXhttpDescription),
        KeyOption(KeyMethod.http3, (ln) => ln.keyMethodHttp3, hint: (ln) => ln.keyMethodHttp3Hint),
      ],
      read: (view) => view.method,
      // HTTP/3 leaves the NineLives switch of the key as it was.
      write: (host, method) async => host.change(
        protocol: method == KeyMethod.http3 ? VpnProtocol.quic : VpnProtocol.http2,
        xhttpEnabled: method == KeyMethod.http3 ? null : method == KeyMethod.nineLives,
      ),
    ),
  ),
  KeyRow(
    id: 'xhttp-path',
    section: KeySection.nineLives,
    settings: const {24},
    label: (ln) => ln.expertXhttpPathLabel,
    detail: (ln) => ln.keyXhttpPathDetail,
    keywords: 'xhttp path url',
    value: (ln, view) => view.data.xhttpPath.isEmpty ? ln.keyValueDefault : view.data.xhttpPath,
    block: _notNineLives,
    read: (data) => data.xhttpPath,
    hasKeyTag: (data) => data.xhttpPath.isNotEmpty,
    liveError: (ln, view) => view.isNineLives && _wrongPath(view.data.xhttpPath) ? ln.expertPathWrong : null,
    editor: KeyCustom(
      (context, host) => CustomTextField(
        value: host.view.data.xhttpPath,
        label: context.ln.expertXhttpPathLabel,
        hint: context.ln.expertXhttpPathHint,
        onChanged: (text) => host.change(xhttpPath: text.trim()),
        error: _wrongPath(host.view.data.xhttpPath) ? context.ln.expertPathWrong : null,
      ),
    ),
  ),
  KeyRow(
    id: 'xhttp-encryption',
    section: KeySection.nineLives,
    settings: const {25},
    label: (ln) => ln.expertNineLivesEncryptionLabel,
    keywords: 'encryption tls',
    value: (ln, view) => onOff(ln, view.data.xhttpServerKey.isNotEmpty),
    block: _notNineLives,
    read: (data) => data.xhttpServerKey,
    hasKeyTag: (data) => data.xhttpServerKey.isNotEmpty,
    source: _serverKeySource,
    editor: KeyCustom(
      (context, host) => Text(
        host.view.data.xhttpServerKey.isNotEmpty
            ? context.ln.expertNineLivesEncryptionDescription
            : context.ln.expertNineLivesEncryptionNoKey,
        style: context.textTheme.bodyMedium,
      ),
    ),
  ),
  KeyRow(
    id: 'xhttp-server-key',
    section: KeySection.nineLives,
    settings: const {},
    label: (ln) => ln.keyServerKeyLabel,
    detail: (ln) => ln.keyServerKeyDetail,
    keywords: 'публичный public key xhttp',
    value: (ln, view) => view.data.xhttpServerKey.isEmpty ? ln.keyValueNone : ln.keyValueHidden,
    secret: true,
    block: _notNineLives,
    read: (data) => data.xhttpServerKey,
    hasKeyTag: (data) => data.xhttpServerKey.isNotEmpty,
    source: _serverKeySource,
    editor: KeyCustom((context, host) => _HiddenKey(value: host.view.data.xhttpServerKey)),
  ),
];

String? _notNineLives(AppLocalizations ln, KeyView view) {
  if (view.isP2p) return ln.keyBlockP2p;

  return switch (view.method) {
    KeyMethod.nineLives => null,
    KeyMethod.connect => ln.keyBlockConnect,
    KeyMethod.http3 => ln.keyBlockHttp3,
  };
}

KeyFieldSource _serverKeySource(KeyView view) => KeyFieldSource.resolve(
  hasKeyTag: view.data.xhttpServerKey.isNotEmpty,
  fromSubscription: view.fromSubscription,
);

bool _wrongPath(String path) => path.isNotEmpty && !path.startsWith('/');

String _methodName(AppLocalizations ln, KeyMethod method) => switch (method) {
  KeyMethod.connect => ln.keyMethodConnect,
  KeyMethod.nineLives => ln.keyMethodNineLives,
  KeyMethod.http3 => ln.keyMethodHttp3,
};

/// Read-only, and out of sight until the person asks for it.
class _HiddenKey extends StatefulWidget {
  final String value;

  const _HiddenKey({required this.value});

  @override
  State<_HiddenKey> createState() => _HiddenKeyState();
}

class _HiddenKeyState extends State<_HiddenKey> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    if (widget.value.isEmpty) return Text(context.ln.keyServerKeyNone, style: context.textTheme.bodyMedium);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_shown)
          SelectableText(
            widget.value,
            style: context.textTheme.bodyMedium?.copyWith(fontFamily: 'monospace'),
          ),
        TextButton(
          onPressed: () => setState(() => _shown = !_shown),
          child: Text(_shown ? context.ln.keyHideValue : context.ln.keyShowValue),
        ),
      ],
    );
  }
}
