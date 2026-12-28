import 'package:trusttunnel/common/error/model/enum/presentation_field_name.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';
import 'package:vpn_plugin/domain/cattail_settings.dart';

final catTailRows = [
  KeyRow(
    id: 'cattail',
    section: KeySection.catTail,
    settings: const {16},
    label: (ln) => ln.keySectionCatTail,
    detail: (ln) => ln.disguiseCattailHint,
    keywords: 'маскировка disguise шум noise',
    value: (ln, view) => onOff(ln, view.data.cattailEnabled),
    block: _notConnect,
    read: (data) => data.cattailEnabled,
    hasKeyTag: (data) => data.cattailEnabled,
    editor: KeyToggle(
      read: (data) => data.cattailEnabled,
      write: (host, value) async => host.change(cattailEnabled: value),
    ),
  ),
  KeyRow(
    id: 'cattail-ports',
    section: KeySection.catTail,
    settings: const {17},
    label: (ln) => ln.cattailPortsLabel,
    keywords: 'порт port',
    value: (ln, view) => view.data.cattailPorts.isEmpty ? ln.keyValueNone : view.data.cattailPorts,
    block: _catTailOff,
    read: (data) => data.cattailPorts,
    hasKeyTag: (data) => data.cattailPorts.isNotEmpty,
    errors: const [PresentationFieldName.cattail],
    liveError: (ln, view) =>
        _works(view) && CattailSettings.normalizePorts(view.data.cattailPorts) == null ? ln.cattailPortsError : null,
    editor: KeyCustom(
      (context, host) => CustomTextField(
        value: host.view.data.cattailPorts,
        label: context.ln.cattailPortsLabel,
        hint: context.ln.cattailPortsHint,
        error: CattailSettings.normalizePorts(host.view.data.cattailPorts) == null
            ? context.ln.cattailPortsError
            : null,
        onChanged: (text) => host.change(cattailPorts: text.trim()),
      ),
    ),
  ),
  KeyRow(
    id: 'cattail-key',
    section: KeySection.catTail,
    settings: const {18},
    label: (ln) => ln.cattailKeyLabel,
    value: (ln, view) => view.data.cattailKey.isEmpty ? ln.keyValueNone : ln.keyValueHidden,
    secret: true,
    block: _catTailOff,
    read: (data) => data.cattailKey,
    hasKeyTag: (data) => data.cattailKey.isNotEmpty,
    errors: const [PresentationFieldName.cattail],
    liveError: (ln, view) =>
        _works(view) && !CattailSettings.isValidKey(view.data.cattailKey.trim()) ? ln.cattailKeyError : null,
    editor: KeyCustom(
      (context, host) => CustomTextField(
        value: host.view.data.cattailKey,
        label: context.ln.cattailKeyLabel,
        hint: context.ln.cattailKeyHint,
        error: CattailSettings.isValidKey(host.view.data.cattailKey.trim()) ? null : context.ln.cattailKeyError,
        onChanged: (text) => host.change(cattailKey: text.trim()),
      ),
    ),
  ),
  KeyRow(
    id: 'cattail-pattern',
    section: KeySection.catTail,
    settings: const {19},
    label: (ln) => ln.cattailPatternLabel,
    value: (ln, view) => view.data.cattailPattern.isEmpty ? ln.keyValueDefault : ln.keyValueOwn,
    block: _catTailOff,
    read: (data) => data.cattailPattern,
    hasKeyTag: (data) => data.cattailPattern.isNotEmpty,
    errors: const [PresentationFieldName.cattail],
    liveError: (ln, view) => _works(view) && CattailSettings.normalizePattern(view.data.cattailPattern) == null
        ? ln.cattailPatternError
        : null,
    editor: KeyCustom(
      (context, host) => CustomTextField(
        value: host.view.data.cattailPattern,
        label: context.ln.cattailPatternLabel,
        hint: context.ln.cattailPatternHint,
        maxLines: 4,
        minLines: 1,
        error: CattailSettings.normalizePattern(host.view.data.cattailPattern) == null
            ? context.ln.cattailPatternError
            : null,
        onChanged: (text) => host.change(cattailPattern: text),
      ),
    ),
  ),
];

bool _works(KeyView view) => view.method == KeyMethod.connect && view.data.cattailEnabled;

String? _notConnect(AppLocalizations ln, KeyView view) {
  if (view.isP2p) return ln.keyBlockP2p;

  return switch (view.method) {
    KeyMethod.connect => null,
    KeyMethod.nineLives => ln.keyBlockNineLives,
    KeyMethod.http3 => ln.keyBlockHttp3,
  };
}

String? _catTailOff(AppLocalizations ln, KeyView view) =>
    _notConnect(ln, view) ?? (view.data.cattailEnabled ? null : ln.keyBlockSwitchedOff(ln.keySectionCatTail));
