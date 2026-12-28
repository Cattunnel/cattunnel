import 'dart:math' as math;

import 'package:trusttunnel/common/error/model/enum/presentation_field_name.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/pad_scheme_editor.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/domain/pad_scheme.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';
import 'package:vpn_plugin/models/endpoint.dart';

/// Which padding the key uses; «custom» opens the mode and the scheme.
enum PadTech { catWhiskers, custom, off }

PadTech padTechOf(KeyView view) {
  final tuning = view.tuning;
  final nineLives = view.data.xhttpEnabled;
  final mode = PadMode.normalize(tuning.padMode);
  if (nineLives ? !tuning.xhttpTlsPad : mode == PadMode.off) return PadTech.off;
  if (!view.padCustomPicked && (nineLives || mode == PadMode.tls) && PadScheme.isCatWhiskers(tuning.padScheme)) {
    return PadTech.catWhiskers;
  }

  return PadTech.custom;
}

final padRows = [
  KeyRow(
    id: 'pad-tech',
    section: KeySection.pad,
    onHome: true,
    settings: const {26},
    label: (ln) => ln.keyPadLabel,
    detail: (ln) => ln.keyPadTechDetail,
    hint: (ln) => ln.keyPadHint,
    keywords: 'pad catwhiskers технология technology',
    value: (ln, view) => _techName(ln, padTechOf(view)),
    block: _http3,
    read: _padTuning,
    hasKeyTag: (data) => data.xhttpEnabled
        ? data.transportTuning.xhttpTlsPad
        : PadMode.normalize(data.transportTuning.padMode) != PadMode.off,
    editor: KeyChoice<PadTech>(
      options: (_) => [
        KeyOption(PadTech.catWhiskers, (ln) => ln.keyPadTechCatWhiskers),
        KeyOption(PadTech.custom, (ln) => ln.keyPadTechCustom, setupRow: 'pad-scheme'),
        KeyOption(PadTech.off, (ln) => ln.keyPadTechOff),
      ],
      read: padTechOf,
      write: _writeTech,
    ),
  ),
  KeyRow(
    id: 'pad-mode',
    section: KeySection.pad,
    settings: const {27},
    label: (ln) => ln.keyPadModeLabel,
    detail: (ln) => ln.keyPadModeDetail,
    keywords: 'tls http2',
    value: (ln, view) => _modeName(ln, PadMode.normalize(view.tuning.padMode)),
    block: (ln, view) => _http3(ln, view) ?? (view.isNineLives ? ln.keyBlockNineLives : _notCustom(ln, view)),
    read: (data) => PadMode.normalize(data.transportTuning.padMode),
    hasKeyTag: (data) => PadMode.normalize(data.transportTuning.padMode) != PadMode.off,
    editor: KeyChoice<String>(
      options: (_) => [
        for (final mode in const [PadMode.off, PadMode.tls, PadMode.h2]) KeyOption(mode, (ln) => _modeName(ln, mode)),
      ],
      read: (view) => PadMode.normalize(view.tuning.padMode),
      write: (host, mode) async => host.change(transportTuning: host.view.tuning.copyWith(padMode: mode)),
    ),
  ),
  KeyRow(
    id: 'xhttp-tls-pad',
    section: KeySection.pad,
    settings: const {28},
    label: (ln) => ln.keyXhttpTlsPadLabel,
    detail: (ln) => ln.keyXhttpTlsPadDescription,
    value: (ln, view) => onOff(ln, view.tuning.xhttpTlsPad),
    block: (ln, view) => _onlyNineLives(ln, view) ?? _notCustom(ln, view),
    read: (data) => data.transportTuning.xhttpTlsPad,
    hasKeyTag: (data) => data.transportTuning.xhttpTlsPad,
    editor: KeyToggle(
      read: (data) => data.transportTuning.xhttpTlsPad,
      write: (host, value) async => host.change(transportTuning: host.view.tuning.copyWith(xhttpTlsPad: value)),
    ),
  ),
  KeyRow(
    id: 'pad-scheme',
    section: KeySection.pad,
    settings: const {29},
    label: (ln) => ln.keyPadSchemeLabel,
    detail: (ln) => ln.keyPadSchemeDetail,
    keywords: 'hdr data ctrl cap buf sbuf',
    value: (ln, view) => view.tuning.padScheme.isEmpty ? ln.keyValueNone : view.tuning.padScheme,
    block: (ln, view) => _http3(ln, view) ?? _notCustom(ln, view),
    read: (data) => (data.transportTuning.padScheme, data.transportTuning.padSchemeCleared),
    hasKeyTag: (data) => data.transportTuning.padScheme.isNotEmpty,
    errors: const [PresentationFieldName.padScheme],
    editor: KeyCustom((context, host) {
      final view = host.view;
      final mode = PadMode.normalize(view.tuning.padMode);

      return PadSchemeEditor(
        rawScheme: view.tuning.padScheme,
        h2Only: !view.isNineLives && mode == PadMode.h2,
        warnEmptyTls: view.isNineLives ? view.tuning.xhttpTlsPad : mode == PadMode.tls,
        externalError: host.errorOf(PresentationFieldName.padScheme),
        onChanged: (text) => host.change(transportTuning: host.view.tuning.copyWith(padScheme: text.trim())),
      );
    }),
  ),
  KeyRow(
    id: 'pad06',
    section: KeySection.pad,
    settings: const {30},
    label: (ln) => ln.keyXhttpPadSummaryLabel,
    detail: (ln) => ln.keyXhttpPadDescription,
    value: (ln, view) => onOff(ln, view.data.xhttpPadFrames != 0),
    block: _onlyNineLives,
    read: (data) => data.xhttpPadFrames != 0,
    hasKeyTag: (data) => data.xhttpPadFrames > 0,
    editor: KeyToggle(
      read: (data) => data.xhttpPadFrames != 0,
      write: (host, value) async => host.change(xhttpPadFrames: value ? 4 : 0),
    ),
  ),
  KeyRow(
    id: 'pad06-frames',
    section: KeySection.pad,
    settings: const {31},
    label: (ln) => ln.keyXhttpPadFramesLabel,
    value: (ln, view) => '${view.data.xhttpPadFrames}',
    block: _uplinkOff,
    read: (data) => data.xhttpPadFrames,
    hasKeyTag: (data) => data.xhttpPadFrames > 0,
    editor: KeyNumbers([
      KeyNumber(
        id: 'xhttpPadFrames',
        label: (ln) => ln.keyXhttpPadFramesLabel,
        read: (view) => view.data.xhttpPadFrames,
        min: (_) => 0,
        max: (_) => ConfigurationCodecKeys.xhttpPadFramesMax,
        write: (host, value) async => host.change(xhttpPadFrames: value),
      ),
    ], checked: _uplinkChecked),
  ),
  KeyRow(
    id: 'pad06-bytes',
    section: KeySection.pad,
    settings: const {32, 33},
    label: (ln) => ln.keyUplinkBytesLabel,
    value: (ln, view) => '${view.data.xhttpPadMinBytes} - ${view.data.xhttpPadMaxBytes}',
    block: _uplinkOff,
    read: (data) => (data.xhttpPadMinBytes, data.xhttpPadMaxBytes),
    hasKeyTag: (data) =>
        data.xhttpPadMinBytes != Endpoint.xhttpPadMinBytesDefault ||
        data.xhttpPadMaxBytes != Endpoint.xhttpPadMaxBytesDefault,
    editor: KeyNumbers([
      KeyNumber(
        id: 'xhttpPadMinBytes',
        label: (ln) => ln.keyXhttpPadMinBytesLabel,
        read: (view) => view.data.xhttpPadMinBytes,
        min: (_) => 0,
        max: (_) => ConfigurationCodecKeys.xhttpPadBytesMax,
        notAbove: (view) => view.data.xhttpPadMaxBytes,
        write: (host, value) async => host.change(xhttpPadMinBytes: value),
      ),
      KeyNumber(
        id: 'xhttpPadMaxBytes',
        label: (ln) => ln.keyXhttpPadMaxBytesLabel,
        read: (view) => view.data.xhttpPadMaxBytes,
        min: (_) => 0,
        max: (_) => ConfigurationCodecKeys.xhttpPadBytesMax,
        write: (host, value) async => host.change(xhttpPadMaxBytes: value),
      ),
    ], checked: _uplinkChecked),
  ),
  KeyRow(
    id: 'pad06-budget',
    section: KeySection.pad,
    settings: const {34},
    label: (ln) => ln.keyXhttpPadBudgetLabel,
    value: (ln, view) => '${view.data.xhttpPadBudget}',
    block: _uplinkOff,
    read: (data) => data.xhttpPadBudget,
    hasKeyTag: (data) => data.xhttpPadBudget != Endpoint.xhttpPadBudgetDefault,
    editor: KeyNumbers([
      KeyNumber(
        id: 'xhttpPadBudget',
        label: (ln) => ln.keyXhttpPadBudgetLabel,
        read: (view) => view.data.xhttpPadBudget,
        min: (_) => 0,
        max: (_) => ConfigurationCodecKeys.xhttpPadBudgetMax,
        write: (host, value) async => host.change(xhttpPadBudget: value),
      ),
    ], checked: _uplinkChecked),
  ),
  KeyRow(
    id: 'h2pad',
    section: KeySection.pad,
    settings: const {35},
    label: (ln) => ln.h2PaddingLabel,
    detail: (ln) => ln.h2PaddingDescription,
    keywords: 'старая legacy shaper',
    value: (ln, view) => onOff(ln, view.data.h2PaddingFrames != 0),
    block: _sizeMaskUnused,
    read: (data) => data.h2PaddingFrames != 0,
    hasKeyTag: (data) => data.h2PaddingFrames > 0,
    editor: KeyToggle(
      read: (data) => data.h2PaddingFrames != 0,
      write: (host, value) async => host.change(
        h2PaddingFrames: value ? ServerData.h2PaddingDefaultFrames : 0,
        h2PaddingFramesMin: value && host.view.data.h2PaddingFramesMin > ServerData.h2PaddingDefaultFrames
            ? ServerData.h2PaddingDefaultFrames
            : null,
      ),
    ),
  ),
  KeyRow(
    id: 'h2pad-frames',
    section: KeySection.pad,
    settings: const {36, 37},
    label: (ln) => ln.keyMaskFramesLabel,
    value: (ln, view) => '${view.data.h2PaddingFramesMin} - ${view.data.h2PaddingFrames}',
    block: _sizeMaskOff,
    read: (data) => (data.h2PaddingFrames, data.h2PaddingFramesMin),
    hasKeyTag: (data) => data.h2PaddingFrames > 0,
    editor: KeyNumbers([
      KeyNumber(
        id: 'paddingFramesMin',
        label: (ln) => ln.expertPaddingFramesMinLabel,
        read: (view) => view.data.h2PaddingFramesMin,
        min: (_) => 0,
        max: (view) => math.max(0, view.data.h2PaddingFrames),
        write: (host, value) async => host.change(h2PaddingFramesMin: value),
      ),
      KeyNumber(
        id: 'paddingFrames',
        label: (ln) => ln.expertPaddingFramesLabel,
        read: (view) => view.data.h2PaddingFrames,
        min: (_) => 0,
        max: (_) => ConfigurationCodecKeys.h2PaddingFramesMax,
        write: (host, value) async => host.change(
          h2PaddingFrames: value,
          h2PaddingFramesMin: value > 0 && host.view.data.h2PaddingFramesMin > value ? value : null,
        ),
      ),
    ], checked: _sizeMaskChecked),
  ),
  KeyRow(
    id: 'h2pad-per-stream',
    section: KeySection.pad,
    settings: const {38},
    label: (ln) => ln.expertPaddingPerStreamLabel,
    detail: (ln) => ln.expertPaddingPerStreamDescription,
    value: (ln, view) => onOff(ln, view.data.h2PaddingPerStream),
    block: _sizeMaskOff,
    read: (data) => data.h2PaddingPerStream,
    hasKeyTag: (data) => !data.h2PaddingPerStream,
    editor: KeyToggle(
      read: (data) => data.h2PaddingPerStream,
      write: (host, value) async => host.change(h2PaddingPerStream: value),
    ),
  ),
  KeyRow(
    id: 'h2pad-bytes',
    section: KeySection.pad,
    settings: const {39, 40},
    label: (ln) => ln.keyMaskBytesLabel,
    value: (ln, view) => '${view.data.h2PaddingMinBytes} - ${view.data.h2PaddingMaxBytes}',
    block: _sizeMaskOff,
    read: (data) => (data.h2PaddingMinBytes, data.h2PaddingMaxBytes),
    hasKeyTag: (data) =>
        data.h2PaddingMinBytes != Endpoint.h2PaddingMinBytesDefault ||
        data.h2PaddingMaxBytes != Endpoint.h2PaddingMaxBytesDefault,
    editor: KeyNumbers([
      KeyNumber(
        id: 'paddingMinBytes',
        label: (ln) => ln.expertPaddingMinBytesLabel,
        read: (view) => view.data.h2PaddingMinBytes,
        min: (_) => 0,
        max: (view) => math.max(0, view.data.h2PaddingMaxBytes),
        write: (host, value) async => host.change(h2PaddingMinBytes: value),
      ),
      KeyNumber(
        id: 'paddingMaxBytes',
        label: (ln) => ln.expertPaddingMaxBytesLabel,
        read: (view) => view.data.h2PaddingMaxBytes,
        min: (_) => 0,
        max: (_) => ConfigurationCodecKeys.h2PaddingBytesMax,
        write: (host, value) async => host.change(
          h2PaddingMaxBytes: value,
          h2PaddingMinBytes: value >= 0 && host.view.data.h2PaddingMinBytes > value ? value : null,
        ),
      ),
    ], checked: _sizeMaskChecked),
  ),
  KeyRow(
    id: 'h2pad-stream',
    section: KeySection.pad,
    settings: const {41},
    label: (ln) => ln.expertPaddingStreamBytesLabel,
    value: (ln, view) => '${view.data.h2PaddingStreamBytes}',
    block: _sizeMaskOff,
    read: (data) => data.h2PaddingStreamBytes,
    hasKeyTag: (data) => data.h2PaddingStreamBytes != Endpoint.h2PaddingStreamBytesDefault,
    editor: KeyNumbers([
      KeyNumber(
        id: 'paddingStreamBytes',
        label: (ln) => ln.expertPaddingStreamBytesLabel,
        read: (view) => view.data.h2PaddingStreamBytes,
        min: (_) => 0,
        max: (_) => ConfigurationCodecKeys.h2PaddingBytesBudgetMax,
        write: (host, value) async => host.change(h2PaddingStreamBytes: value),
      ),
    ], checked: _sizeMaskChecked),
  ),
  KeyRow(
    id: 'h2pad-session',
    section: KeySection.pad,
    settings: const {42},
    label: (ln) => ln.expertPaddingSessionBytesLabel,
    value: (ln, view) => '${view.data.h2PaddingSessionBytes}',
    block: _sizeMaskOff,
    read: (data) => data.h2PaddingSessionBytes,
    hasKeyTag: (data) => data.h2PaddingSessionBytes != Endpoint.h2PaddingSessionBytesDefault,
    editor: KeyNumbers([
      KeyNumber(
        id: 'paddingSessionBytes',
        label: (ln) => ln.expertPaddingSessionBytesLabel,
        read: (view) => view.data.h2PaddingSessionBytes,
        min: (_) => 0,
        max: (_) => ConfigurationCodecKeys.h2PaddingBytesBudgetMax,
        write: (host, value) async => host.change(h2PaddingSessionBytes: value),
      ),
    ], checked: _sizeMaskChecked),
  ),
];

Object _padTuning(ServerData data) {
  final tuning = data.transportTuning;

  return (PadMode.normalize(tuning.padMode), tuning.padScheme, tuning.xhttpTlsPad);
}

Future<void> _writeTech(KeyFormHost host, PadTech tech) async {
  final tuning = host.view.tuning;
  final nineLives = host.view.data.xhttpEnabled;
  host.session.padCustomPicked = tech == PadTech.custom;
  host.change(
    transportTuning: switch (tech) {
      PadTech.off => nineLives ? tuning.copyWith(xhttpTlsPad: false) : tuning.copyWith(padMode: PadMode.off),
      PadTech.catWhiskers =>
        nineLives
            ? tuning.copyWith(xhttpTlsPad: true, padScheme: PadScheme.catWhiskersScheme)
            : tuning.copyWith(padMode: PadMode.tls, padScheme: PadScheme.catWhiskersScheme),
      PadTech.custom =>
        nineLives
            ? tuning.copyWith(xhttpTlsPad: true)
            : tuning.copyWith(padMode: PadMode.normalize(tuning.padMode) == PadMode.off ? PadMode.tls : tuning.padMode),
    },
  );
}

String _techName(AppLocalizations ln, PadTech tech) => switch (tech) {
  PadTech.catWhiskers => ln.keyPadTechCatWhiskers,
  PadTech.custom => ln.keyPadTechCustom,
  PadTech.off => ln.keyPadTechOff,
};

String _modeName(AppLocalizations ln, String mode) => switch (mode) {
  PadMode.tls => ln.keyPadModeTls,
  PadMode.h2 => ln.keyPadModeH2,
  _ => ln.keyPadModeOff,
};

String? _http3(AppLocalizations ln, KeyView view) => view.method == KeyMethod.http3 ? ln.keyBlockHttp3 : null;

String? _onlyNineLives(AppLocalizations ln, KeyView view) => switch (view.method) {
  KeyMethod.nineLives => null,
  KeyMethod.connect => ln.keyBlockConnect,
  KeyMethod.http3 => ln.keyBlockHttp3,
};

String? _notCustom(AppLocalizations ln, KeyView view) => switch (padTechOf(view)) {
  PadTech.custom => null,
  PadTech.catWhiskers => ln.keyBlockPadPreset,
  PadTech.off => ln.keyBlockPadOff,
};

String? _uplinkOff(AppLocalizations ln, KeyView view) =>
    _onlyNineLives(ln, view) ??
    (view.data.xhttpPadFrames == 0 ? ln.keyBlockSwitchedOff(ln.keyXhttpPadSummaryLabel) : null);

bool _uplinkChecked(KeyView view) => view.isNineLives && view.data.xhttpPadFrames != 0;

/// In the HTTP/2 mode a scheme replaces the older size masking.
String? _sizeMaskUnused(AppLocalizations ln, KeyView view) {
  final byScheme =
      view.method == KeyMethod.connect &&
      PadMode.normalize(view.tuning.padMode) == PadMode.h2 &&
      (PadScheme.tryParse(view.tuning.padScheme)?.isEnabled ?? false);

  return _http3(ln, view) ?? (byScheme ? ln.keyBlockScheme : null);
}

String? _sizeMaskOff(AppLocalizations ln, KeyView view) =>
    _sizeMaskUnused(ln, view) ??
    (view.data.h2PaddingFrames == 0 ? ln.keyBlockSwitchedOff(ln.h2PaddingLabel) : null);

bool _sizeMaskChecked(KeyView view) => view.data.h2PaddingFrames != 0;
