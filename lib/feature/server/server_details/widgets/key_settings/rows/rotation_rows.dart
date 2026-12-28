import 'package:flutter/material.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_field_name.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';
import 'package:vpn_plugin/domain/rotation_addresses.dart';

final rotationRows = [
  KeyRow(
    id: 'rotation',
    section: KeySection.rotation,
    settings: const {58},
    label: (ln) => ln.rotationSwitch,
    detail: (ln) => ln.rotationHint,
    keywords: 'ротация ip rotation адреса switch',
    value: (ln, view) => onOff(ln, view.data.rotationEnabled),
    block: _p2pBlock,
    read: (data) => data.rotationEnabled,
    hasKeyTag: (data) => data.rotationEnabled,
    editor: KeyToggle(
      read: (data) => data.rotationEnabled,
      write: (host, value) async {
        final asks = host.asksOverride;
        if (!await host.confirmOverride()) return;
        host.change(
          rotationEnabled: value,
          subscriptionOverride: asks ? true : null,
        );
      },
    ),
  ),
  KeyRow(
    id: 'rotation-addresses',
    section: KeySection.rotation,
    settings: const {59, 60},
    label: (ln) => ln.keyRotationAddressesLabel,
    detail: (ln) => ln.rotationHint,
    keywords: 'ротация адреса sni ip rotation addresses names',
    value: (ln, view) => view.data.rotationAddresses.isEmpty
        ? ln.keyValueNone
        : ln.keyRotationAddressesCount(view.data.rotationAddresses.length),
    block: _rotationOff,
    read: (data) => data.rotationAddresses,
    hasKeyTag: (data) => data.rotationAddresses.isNotEmpty,
    errors: const [PresentationFieldName.rotationAddresses],
    liveError: _addressesError,
    editor: const KeyCustom(_rotationAddressesEditor),
  ),
  KeyRow(
    id: 'rotation-term',
    section: KeySection.rotation,
    settings: const {61, 62},
    label: (ln) => ln.rotationTermTitle,
    detail: (ln) => ln.rotationTermHint,
    keywords: 'срок ротации мин макс rotation term interval seconds',
    value: (ln, view) => '${view.data.rotationMinSecs} - ${view.data.rotationMaxSecs}',
    block: _rotationOff,
    read: (data) => (data.rotationMinSecs, data.rotationMaxSecs),
    hasKeyTag: (data) => data.rotationMinSecs > 0 || data.rotationMaxSecs > 0,
    errors: const [PresentationFieldName.rotationTerm],
    liveError: _termError,
    editor: KeyNumbers([
      KeyNumber(
        id: 'rotationMin',
        label: (ln) => ln.rotationMinLabel,
        read: (view) => view.data.rotationMinSecs,
        min: (_) => 0,
        max: (_) => RotationAddresses.maxSecs,
        write: (host, value) async {
          final asks = host.asksOverride;
          if (!await host.confirmOverride()) return;
          host.change(
            rotationMinSecs: value,
            subscriptionOverride: asks ? true : null,
          );
        },
      ),
      KeyNumber(
        id: 'rotationMax',
        label: (ln) => ln.rotationMaxLabel,
        read: (view) => view.data.rotationMaxSecs,
        min: (_) => 0,
        max: (_) => RotationAddresses.maxSecs,
        write: (host, value) async {
          final asks = host.asksOverride;
          if (!await host.confirmOverride()) return;
          host.change(
            rotationMaxSecs: value,
            subscriptionOverride: asks ? true : null,
          );
        },
      ),
    ], checked: (view) => view.data.rotationEnabled),
  ),
];

String? _p2pBlock(AppLocalizations ln, KeyView view) => view.isP2p ? ln.keyBlockP2p : null;

String? _rotationOff(AppLocalizations ln, KeyView view) =>
    _p2pBlock(ln, view) ?? (view.data.rotationEnabled ? null : ln.keyBlockSwitchedOff(ln.rotationSwitch));

String? _addressesError(AppLocalizations ln, KeyView view) {
  if (!view.data.rotationEnabled) return null;
  final entries = view.data.rotationAddresses;
  final port = RotationAddresses.portOf(view.data.ipAddress);
  if (entries.isEmpty || entries.length > RotationAddresses.maxCount) return ln.rotationAddressError;
  for (final entry in entries) {
    final address = entry.trim().split(RegExp(r'\s+')).first;
    if (RotationAddresses.normalize(address, port) == null) return ln.rotationAddressError;
    if (RotationAddresses.parseEntry(entry, port) == null) return ln.rotationSniError;
  }

  return null;
}

String? _termError(AppLocalizations ln, KeyView view) {
  if (!view.data.rotationEnabled) return null;
  final minSecs = view.data.rotationMinSecs;
  final maxSecs = view.data.rotationMaxSecs;
  bool ok(int secs) => secs == 0 || (secs >= RotationAddresses.minSecs && secs <= RotationAddresses.maxSecs);
  if (!ok(minSecs) || !ok(maxSecs) || (minSecs > 0 && maxSecs > 0 && minSecs > maxSecs)) {
    return ln.rotationTermError;
  }

  return null;
}

Widget _rotationAddressesEditor(BuildContext context, KeyFormHost host) {
  final formData = host.view.data;
  final rotation = formData.rotationConfig;
  final entries = rotation.addresses;
  final port = RotationAddresses.portOf(formData.ipAddress);

  String addressOf(String entry) => entry.trim().split(RegExp(r'\s+')).first;
  String namesOf(String entry) => entry.trim().split(RegExp(r'\s+')).skip(1).join(' ');
  List<String> replaced(int index, String address, String names) =>
      [...entries]..[index] = [address.trim(), names.trim()].where((part) => part.isNotEmpty).join(' ');

  Future<void> updateAddresses(List<String> next) async {
    final asks = host.asksOverride;
    if (!await host.confirmOverride()) return;
    host.change(
      rotationAddresses: next,
      subscriptionOverride: asks ? true : null,
    );
  }

  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      if (entries.isEmpty) Text(context.ln.rotationEmpty, style: context.textTheme.bodySmall),
      for (var index = 0; index < entries.length; index++)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  CustomTextField(
                    key: ValueKey('rotation-address-$index'),
                    value: addressOf(entries[index]),
                    label: '${context.ln.rotationAddressLabel} ${index + 1}',
                    hint: context.ln.rotationAddressHint,
                    error: rotation.enabled && RotationAddresses.normalize(addressOf(entries[index]), port) == null
                        ? context.ln.rotationAddressError
                        : null,
                    onChanged: (value) => updateAddresses(replaced(index, value, namesOf(entries[index]))),
                  ),
                  CustomTextField(
                    key: ValueKey('rotation-sni-$index'),
                    value: namesOf(entries[index]),
                    label: context.ln.rotationSniLabel,
                    hint: context.ln.rotationSniHint,
                    error:
                        rotation.enabled &&
                            RotationAddresses.parseEntry(entries[index], port) == null &&
                            RotationAddresses.normalize(addressOf(entries[index]), port) != null
                        ? context.ln.rotationSniError
                        : null,
                    onChanged: (value) => updateAddresses(replaced(index, addressOf(entries[index]), value)),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: context.ln.rotationRemoveAddress,
              onPressed: () => updateAddresses([...entries]..removeAt(index)),
              icon: const Icon(Icons.remove_circle_outline),
            ),
          ],
        ),
      if (host.errorOf(PresentationFieldName.rotationAddresses) case final error?)
        Text(error, style: context.textTheme.bodySmall?.copyWith(color: context.colors.error)),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: entries.length >= RotationAddresses.maxCount ? null : () => updateAddresses([...entries, '']),
          icon: const Icon(Icons.add),
          label: Text(context.ln.rotationAddAddress),
        ),
      ),
      if (entries.length >= RotationAddresses.maxCount)
        Text(context.ln.rotationMaxAddresses, style: context.textTheme.bodySmall),
    ],
  );
}
