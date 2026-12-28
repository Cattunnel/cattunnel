import 'package:flutter/material.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_field_name.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/sections/server_form_number_field.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';
import 'package:trusttunnel/widgets/menu/custom_dropdown_menu.dart';
import 'package:vpn_plugin/domain/cattail_settings.dart';
import 'package:vpn_plugin/domain/rotation_addresses.dart';

typedef ServerFieldErrorReader = String? Function(PresentationFieldName name);

typedef ServerRotationUpdater =
    Future<void> Function({
      List<String>? addresses,
      bool? enabled,
      int? min,
      int? max,
    });

typedef ServerCatTailUpdater =
    void Function({
      bool? enabled,
      String? ports,
      String? key,
      String? pattern,
    });

List<Widget> buildServerRotationFields(
  BuildContext context, {
  required ServerData formData,
  required Map<String, String> numberDrafts,
  required ServerFieldErrorReader errorOf,
  required ServerRotationUpdater onRotationChanged,
}) {
  final rotation = formData.rotationConfig;
  final entries = rotation.addresses;
  final port = RotationAddresses.portOf(formData.ipAddress);

  String addressOf(String entry) => entry.trim().split(RegExp(r'\s+')).first;
  String namesOf(String entry) => entry.trim().split(RegExp(r'\s+')).skip(1).join(' ');
  List<String> replaced(int index, String address, String names) =>
      [...entries]..[index] = [address.trim(), names.trim()].where((part) => part.isNotEmpty).join(' ');

  return [
    SwitchListTile(
      value: rotation.enabled,
      title: Text(context.ln.rotationSwitch),
      subtitle: Text(context.ln.rotationHint),
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      onChanged: (enabled) => onRotationChanged(enabled: enabled),
    ),
    if (entries.isEmpty)
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(context.ln.rotationEmpty),
      ),
    for (var index = 0; index < entries.length; index++)
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CustomTextField(
                  key: ValueKey('rotation-address-$index'),
                  value: addressOf(entries[index]),
                  label: '${context.ln.rotationAddressLabel} ${index + 1}',
                  hint: context.ln.rotationAddressHint,
                  error:
                      rotation.enabled && RotationAddresses.normalize(addressOf(entries[index]), port) == null
                      ? context.ln.rotationAddressError
                      : null,
                  onChanged: (value) =>
                      onRotationChanged(addresses: replaced(index, value, namesOf(entries[index]))),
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
                  onChanged: (value) =>
                      onRotationChanged(addresses: replaced(index, addressOf(entries[index]), value)),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: context.ln.rotationRemoveAddress,
            onPressed: () => onRotationChanged(addresses: [...entries]..removeAt(index)),
            icon: const Icon(Icons.remove_circle_outline),
          ),
        ],
      ),
    if (errorOf(PresentationFieldName.rotationAddresses) case final error?)
      Text(error, style: context.textTheme.bodySmall?.copyWith(color: context.colors.error)),
    TextButton.icon(
      onPressed: entries.length >= RotationAddresses.maxCount
          ? null
          : () => onRotationChanged(addresses: [...entries, '']),
      icon: const Icon(Icons.add),
      label: Text(context.ln.rotationAddAddress),
    ),
    if (entries.length >= RotationAddresses.maxCount)
      Text(context.ln.rotationMaxAddresses, style: context.textTheme.bodySmall),
    const SizedBox(height: 8),
    Text(context.ln.rotationTermTitle, style: context.textTheme.titleSmall),
    Text(context.ln.rotationTermHint, style: context.textTheme.bodySmall),
    buildServerNumberField(
      context,
      drafts: numberDrafts,
      key: 'rotationMin',
      label: context.ln.rotationMinLabel,
      value: rotation.minSecs,
      min: 0,
      max: RotationAddresses.maxSecs,
      onChanged: (value) => onRotationChanged(min: value),
    ),
    buildServerNumberField(
      context,
      drafts: numberDrafts,
      key: 'rotationMax',
      label: context.ln.rotationMaxLabel,
      value: rotation.maxSecs,
      min: 0,
      max: RotationAddresses.maxSecs,
      onChanged: (value) => onRotationChanged(max: value),
    ),
    if (errorOf(PresentationFieldName.rotationTerm) case final error?)
      Text(error, style: context.textTheme.bodySmall?.copyWith(color: context.colors.error)),
  ];
}

Widget buildServerDisguiseMenu(
  BuildContext context, {
  required ServerData formData,
  required ServerFieldErrorReader errorOf,
  required ServerCatTailUpdater onCatTailChanged,
}) => CustomDropdownMenu<bool>.expanded(
  value: formData.catTailConfig.enabled,
  values: const [false, true],
  toText: (cattail) => cattail ? context.ln.disguiseCattail : context.ln.disguiseQuiet,
  labelText: context.ln.serverDisguiseLabel,
  errorText: errorOf(PresentationFieldName.cattail),
  onChanged: (cattail) => onCatTailChanged(enabled: cattail ?? false),
);

List<Widget> buildServerCattailFields(
  BuildContext context, {
  required ServerData formData,
  required ServerCatTailUpdater onCatTailChanged,
}) {
  final cattail = formData.catTailConfig;

  return [
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        formData.nineLivesConfig.enabled ? context.ln.disguiseCattailNoNineLives : context.ln.disguiseCattailHint,
        style: context.textTheme.bodySmall,
      ),
    ),
    CustomTextField(
      value: cattail.ports,
      label: context.ln.cattailPortsLabel,
      hint: context.ln.cattailPortsHint,
      error: CattailSettings.normalizePorts(cattail.ports) == null ? context.ln.cattailPortsError : null,
      onChanged: (value) => onCatTailChanged(ports: value.trim()),
    ),
    CustomTextField(
      value: cattail.key,
      label: context.ln.cattailKeyLabel,
      hint: context.ln.cattailKeyHint,
      error: CattailSettings.isValidKey(cattail.key.trim()) ? null : context.ln.cattailKeyError,
      onChanged: (value) => onCatTailChanged(key: value.trim()),
    ),
    CustomTextField(
      value: cattail.pattern,
      label: context.ln.cattailPatternLabel,
      hint: context.ln.cattailPatternHint,
      maxLines: 4,
      minLines: 1,
      error: CattailSettings.normalizePattern(cattail.pattern) == null ? context.ln.cattailPatternError : null,
      onChanged: (value) => onCatTailChanged(pattern: value),
    ),
  ];
}
