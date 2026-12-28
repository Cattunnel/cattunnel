import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/models/endpoint.dart';

/// "On" means a ping every 60..240 seconds.
const _defaultSecs = 60;

final keepaliveRows = [
  KeyRow(
    id: 'keepalive',
    section: KeySection.keepalive,
    settings: const {12},
    label: (ln) => ln.expertKeepaliveLabel,
    detail: (ln) => ln.expertKeepaliveDescription,
    keywords: 'пинг ping поддержание',
    value: (ln, view) => onOff(ln, view.data.keepaliveIntervalSecs != 0),
    read: (data) => data.keepaliveIntervalSecs != 0,
    hasKeyTag: (data) => data.keepaliveIntervalSecs > 0,
    editor: KeyToggle(
      read: (data) => data.keepaliveIntervalSecs != 0,
      write: (host, value) async => host.change(keepaliveIntervalSecs: value ? _defaultSecs : 0),
    ),
  ),
  KeyRow(
    id: 'keepalive-interval',
    section: KeySection.keepalive,
    settings: const {13},
    label: (ln) => ln.expertKeepaliveIntervalLabel,
    detail: (ln) => ln.expertKeepaliveIntervalHint,
    value: (ln, view) => '${view.data.keepaliveIntervalSecs}',
    block: _off,
    read: (data) => data.keepaliveIntervalSecs,
    hasKeyTag: (data) => data.keepaliveIntervalSecs > 0,
    editor: KeyNumbers([
      KeyNumber(
        id: 'keepaliveInterval',
        label: (ln) => ln.expertKeepaliveIntervalLabel,
        read: (view) => view.data.keepaliveIntervalSecs,
        min: (_) => 1,
        max: (_) => ConfigurationCodecKeys.keepaliveIntervalSecsMax,
        write: (host, value) async => host.change(keepaliveIntervalSecs: value),
      ),
    ], checked: (view) => view.data.keepaliveIntervalSecs != 0),
  ),
  KeyRow(
    id: 'keepalive-signal',
    section: KeySection.keepalive,
    settings: const {14},
    label: (ln) => ln.expertKeepaliveSignalLabel,
    value: (ln, view) => _signalName(ln, _signal(view)),
    block: _off,
    read: (data) => data.keepaliveSignal,
    hasKeyTag: (data) => data.keepaliveSignal.isNotEmpty,
    editor: KeyChoice<String>(
      options: (_) => [for (final signal in Endpoint.keepaliveSignals) KeyOption(signal, (ln) => _signalName(ln, signal))],
      read: _signal,
      write: (host, signal) async => host.change(keepaliveSignal: signal),
    ),
  ),
  KeyRow(
    id: 'session-lifetime',
    section: KeySection.keepalive,
    settings: const {15},
    label: (ln) => ln.expertSessionLifetimeLabel,
    detail: (ln) => ln.expertSessionLifetimeHint,
    value: (ln, view) => '${view.data.sessionLifetimeSecs}',
    read: (data) => data.sessionLifetimeSecs,
    hasKeyTag: (data) => data.sessionLifetimeSecs > 0,
    editor: KeyNumbers([
      KeyNumber(
        id: 'sessionLifetime',
        label: (ln) => ln.expertSessionLifetimeLabel,
        read: (view) => view.data.sessionLifetimeSecs,
        min: (_) => 0,
        max: (_) => ConfigurationCodecKeys.sessionLifetimeSecsMax,
        write: (host, value) async => host.change(sessionLifetimeSecs: value),
      ),
    ]),
  ),
];

String? _off(AppLocalizations ln, KeyView view) =>
    view.data.keepaliveIntervalSecs == 0 ? ln.keyBlockSwitchedOff(ln.expertKeepaliveLabel) : null;

String _signal(KeyView view) => Endpoint.keepaliveSignals.contains(view.data.keepaliveSignal)
    ? view.data.keepaliveSignal
    : Endpoint.keepaliveSignals.first;

String _signalName(AppLocalizations ln, String signal) =>
    signal == 'ping' ? ln.expertKeepaliveSignalPing : ln.expertKeepaliveSignalCheck;
