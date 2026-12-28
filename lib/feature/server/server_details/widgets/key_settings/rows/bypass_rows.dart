import 'package:flutter/material.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_field_name.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';
import 'package:vpn_plugin/domain/desync_string.dart';

const _off = -1;
const _basic = 0;

final bypassRows = [
  KeyRow(
    id: 'antidpi',
    section: KeySection.bypass,
    onHome: true,
    settings: const {20},
    label: (ln) => ln.serverSectionBypass,
    detail: (ln) => ln.helpAntiDpiBody,
    hint: (ln) => ln.keyBypassHint,
    keywords: 'анти-dpi anti-dpi тспу byedpi',
    value: (ln, view) => _shortName(ln, _mode(view.data)),
    block: (ln, view) => view.method == KeyMethod.http3 ? ln.keyBlockHttp3 : null,
    read: (data) => (data.antiDpi, data.antiDpiMode),
    hasKeyTag: (data) => data.antiDpi,
    editor: KeyChoice<int>(
      options: (_) => [
        KeyOption(ServerData.antiDpiAuto, (ln) => ln.antiDpiModeAuto),
        KeyOption(_basic, (ln) => ln.antiDpiModeBasic),
        KeyOption(1, (ln) => ln.antiDpiMode1),
        KeyOption(2, (ln) => ln.antiDpiMode2),
        KeyOption(3, (ln) => ln.antiDpiMode3),
        KeyOption(ServerData.antiDpiCustom, (ln) => ln.antiDpiModeCustom, setupRow: 'desync'),
        KeyOption(_off, (ln) => ln.antiDpiModeOff),
      ],
      read: (view) => _mode(view.data),
      write: (host, mode) async {
        final asks = host.asksOverride;
        if (!await host.confirmOverride()) return;
        host.change(
          antiDpi: mode != _off,
          antiDpiMode: mode == _off ? null : mode,
          subscriptionOverride: asks ? true : null,
        );
      },
    ),
  ),
  KeyRow(
    id: 'desync',
    section: KeySection.bypass,
    settings: const {21},
    label: (ln) => ln.antiDpiDesyncLabel,
    detail: (ln) => ln.antiDpiDesyncHelper,
    keywords: 'byedpi oob ttl split',
    value: (ln, view) => view.data.antiDpiDesync.isEmpty ? ln.keyValueNone : view.data.antiDpiDesync,
    block: (ln, view) => view.method == KeyMethod.http3
        ? ln.keyBlockHttp3
        : _mode(view.data) != ServerData.antiDpiCustom
        ? ln.keyBlockDesync
        : null,
    read: (data) => data.antiDpiDesync,
    hasKeyTag: (data) => data.antiDpiDesync.isNotEmpty,
    errors: const [PresentationFieldName.antiDpiDesync],
    liveError: (ln, view) => _mode(view.data) == ServerData.antiDpiCustom && view.data.antiDpiDesync.trim().isNotEmpty
        ? _desyncError(ln, DesyncString.validate(view.data.antiDpiDesync))
        : null,
    editor: const KeyCustom(_desyncEditor),
  ),
];

int _mode(ServerData data) {
  if (!data.antiDpi) return _off;
  const known = {_basic, 1, 2, 3, ServerData.antiDpiAuto, ServerData.antiDpiCustom};

  return known.contains(data.antiDpiMode) ? data.antiDpiMode : _basic;
}

String _shortName(AppLocalizations ln, int mode) => switch (mode) {
  _off => ln.antiDpiModeOff,
  ServerData.antiDpiAuto => ln.keyBypassAuto,
  ServerData.antiDpiCustom => ln.keyBypassCustom,
  _basic => ln.keyBypassBasic,
  _ => ln.keyBypassNumber(mode),
};

const _examples = ['-o1+s -d3+s', '-d7', '-o3 -d7', '-s1 -d3+s'];

Widget _desyncEditor(BuildContext context, KeyFormHost host) {
  final text = host.view.data.antiDpiDesync;

  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      CustomTextField(
        value: text,
        label: context.ln.antiDpiDesyncLabel,
        hint: context.ln.antiDpiDesyncHint,
        onChanged: (value) => host.change(antiDpiDesync: value),
        // An empty string is only flagged on save.
        error: text.trim().isEmpty
            ? host.errorOf(PresentationFieldName.antiDpiDesync)
            : _desyncError(context.ln, DesyncString.validate(text)),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(context.ln.antiDpiDesyncExamples, style: context.textTheme.bodySmall),
          for (final example in _examples)
            ActionChip(
              label: Text(example, style: const TextStyle(fontFamily: 'monospace')),
              onPressed: () => host.change(antiDpiDesync: example),
            ),
        ],
      ),
    ],
  );
}

String? _desyncError(AppLocalizations ln, DesyncStringError? error) => switch (error?.reason) {
  null => null,
  DesyncStringErrorReason.unknown => ln.antiDpiDesyncErrorUnknown(error!.token),
  DesyncStringErrorReason.recordSplit => ln.antiDpiDesyncErrorRecordSplit(error!.token),
  DesyncStringErrorReason.position => ln.antiDpiDesyncErrorPosition(error!.token),
  DesyncStringErrorReason.tooMany => ln.antiDpiDesyncErrorTooMany,
  DesyncStringErrorReason.oobWithoutTtl => ln.antiDpiDesyncErrorOobWithoutTtl,
  DesyncStringErrorReason.ttl => ln.antiDpiDesyncErrorTtl(error!.token),
};
