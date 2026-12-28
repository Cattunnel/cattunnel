import 'package:flutter/material.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/models/value_data.dart';
import 'package:trusttunnel/data/model/server_p2p_data.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_field_source.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';
import 'package:vpn_plugin/models/p2p_settings.dart';

String? _homeOnly(AppLocalizations ln, KeyView view) => view.isP2p ? null : ln.keySectionP2pHomeOnly;

String _formatLastSeen(DateTime seen) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(seen.day)}.${two(seen.month)} ${two(seen.hour)}:${two(seen.minute)}';
}

final p2pRows = [
  KeyRow(
    id: 'p2p-services',
    section: KeySection.p2p,
    settings: const {},
    label: (ln) => ln.homeServicesLabel,
    keywords: 'дом p2p home службы знакомства rendezvous introduction service',
    value: (ln, view) {
      final p2p = view.data.p2p;
      if (p2p == null) return ln.keySectionP2pHomeOnly;
      return p2p.services.isEmpty
          ? ln.homeServiceNotAdded
          : ln.homeServicesCount(p2p.services.length, ServerP2pData.maxServices);
    },
    block: _homeOnly,
    read: (data) => data.p2p?.services ?? const <String>[],
    hasKeyTag: (data) => data.p2p?.services.isNotEmpty ?? false,
    source: (view) => view.data.p2p == null ? KeyFieldSource.defaultValue : KeyFieldSource.key,
    editor: KeyCustom(
      (context, host) => _P2pAddressListEditor(
        key: const ValueKey('p2p-services-editor'),
        addresses: host.view.data.p2p?.services ?? const [],
        maxCount: ServerP2pData.maxServices,
        itemLabel: (index) => context.ln.homeServiceNumber(index + 1),
        addLabel: context.ln.homeServiceNumber((host.view.data.p2p?.services.length ?? 0) + 1),
        onChanged: (next) {
          final current = host.view.data.p2p;
          if (current == null) return;
          host.change(p2p: ValueData(current.copyWith(services: next)));
        },
      ),
    ),
  ),
  KeyRow(
    id: 'p2p-known',
    section: KeySection.p2p,
    settings: const {},
    label: (ln) => ln.homeKnownAddressLabel,
    detail: (ln) => ln.homeKnownAddressHint,
    keywords: 'известный адрес known address port ipv6 p2p дом home',
    value: (ln, view) {
      final p2p = view.data.p2p;
      if (p2p == null) return ln.keySectionP2pHomeOnly;
      return p2p.known.isEmpty ? ln.keyValueNone : p2p.known.first;
    },
    block: _homeOnly,
    read: (data) => data.p2p?.known ?? const <String>[],
    hasKeyTag: (data) => data.p2p?.known.isNotEmpty ?? false,
    source: (view) => view.data.p2p?.known.isNotEmpty == true ? KeyFieldSource.key : KeyFieldSource.defaultValue,
    editor: KeyCustom(
      (context, host) => _P2pAddressListEditor(
        key: const ValueKey('p2p-known-editor'),
        addresses: host.view.data.p2p?.known ?? const [],
        maxCount: ServerP2pData.maxManualKnown,
        itemLabel: (_) => context.ln.homeKnownAddressLabel,
        addLabel: context.ln.homeKnownAddPrompt,
        onChanged: (next) {
          final current = host.view.data.p2p;
          if (current == null) return;
          host.change(p2p: ValueData(current.copyWith(known: next)));
        },
      ),
    ),
  ),
  KeyRow(
    id: 'p2p-mask',
    section: KeySection.p2p,
    settings: const {},
    label: (ln) => ln.homeMaskLabel,
    detail: (ln) => ln.homeMaskHint,
    keywords: 'маска mask quic p2p дом home',
    value: (ln, view) => onOff(ln, view.data.p2p?.mask ?? true),
    block: _homeOnly,
    read: (data) => data.p2p?.mask ?? true,
    hasKeyTag: (data) => data.p2p != null,
    editor: KeyToggle(
      read: (data) => data.p2p?.mask ?? true,
      write: (host, value) async {
        final current = host.view.data.p2p;
        if (current == null) return;
        host.change(p2p: ValueData(current.copyWith(mask: value)));
      },
    ),
  ),
  KeyRow(
    id: 'p2p-remember',
    section: KeySection.p2p,
    settings: const {},
    label: (ln) => ln.homeRememberAddressLabel,
    keywords: 'запоминать адрес remember forget забыть p2p дом home',
    value: (ln, view) {
      final p2p = view.data.p2p;
      if (p2p == null) return ln.keySectionP2pHomeOnly;
      return onOff(ln, p2p.remember);
    },
    block: _homeOnly,
    read: (data) => data.p2p?.remember ?? true,
    hasKeyTag: (_) => false,
    editor: KeyCustom(
      (context, host) {
        final p2p = host.view.data.p2p;
        if (p2p == null) return const SizedBox.shrink();
        final ln = context.ln;
        final hasSaved = p2p.lastAddress.isNotEmpty;
        final lastText = hasSaved
            ? (p2p.lastSeen != null ? ln.homeRememberLastSeen(_formatLastSeen(p2p.lastSeen!)) : ln.keyValueOn)
            : ln.homeRememberNone;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            SwitchListTile(
              key: const ValueKey('p2p-remember-switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(ln.homeRememberAddressLabel),
              subtitle: Text(
                lastText,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.neutralDark),
              ),
              value: p2p.remember,
              onChanged: (value) => host.change(
                p2p: ValueData(
                  value
                      ? p2p.copyWith(remember: true)
                      : p2p.copyWith(remember: false, lastAddress: '', clearLastSeen: true),
                ),
              ),
            ),
            if (hasSaved)
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  key: const ValueKey('p2p-forget-address-button'),
                  onPressed: () {
                    host.change(p2p: ValueData(p2p.copyWith(lastAddress: '', clearLastSeen: true)));
                    context.showInfoSnackBar(message: ln.homeAddressForgottenSnackbar);
                  },
                  child: Text(ln.homeForgetAddressFull),
                ),
              ),
          ],
        );
      },
      alwaysOpen: true,
    ),
  ),
  KeyRow(
    id: 'p2p-knock-first',
    section: KeySection.p2p,
    settings: const {},
    label: (ln) => ln.homeKnockFirstLabel,
    detail: (ln) => ln.homeKnockFirstHint,
    keywords: 'стучаться сразу knock first p2p дом home',
    value: (ln, view) => onOff(ln, view.data.p2p?.knockFirst ?? true),
    block: _homeOnly,
    read: (data) => data.p2p?.knockFirst ?? true,
    hasKeyTag: (_) => false,
    editor: KeyToggle(
      read: (data) => data.p2p?.knockFirst ?? true,
      write: (host, value) async {
        final current = host.view.data.p2p;
        if (current == null) return;
        host.change(p2p: ValueData(current.copyWith(knockFirst: value)));
      },
    ),
  ),
];

class _P2pAddressListEditor extends StatefulWidget {
  final List<String> addresses;
  final int maxCount;
  final String Function(int index) itemLabel;
  final String addLabel;
  final ValueChanged<List<String>> onChanged;

  const _P2pAddressListEditor({
    super.key,
    required this.addresses,
    required this.maxCount,
    required this.itemLabel,
    required this.addLabel,
    required this.onChanged,
  });

  @override
  State<_P2pAddressListEditor> createState() => _P2pAddressListEditorState();
}

class _P2pAddressListEditorState extends State<_P2pAddressListEditor> {
  final _addController = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _addController.dispose();
    super.dispose();
  }

  void _add() {
    final normalized = P2pSettings.normalizeAddress(_addController.text);
    if (normalized == null) {
      setState(() => _error = context.ln.homeValidationAddressFormat);
      return;
    }
    if (widget.addresses.contains(normalized)) {
      _addController.clear();
      setState(() => _error = null);
      return;
    }
    final next = [...widget.addresses, normalized];
    _addController.clear();
    setState(() => _error = null);
    widget.onChanged(next);
  }

  void _removeAt(int index) {
    final next = [...widget.addresses]..removeAt(index);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        for (final (index, address) in widget.addresses.indexed)
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.itemLabel(index),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.neutralDark),
                    ),
                    Text(address, style: Theme.of(context).textTheme.bodyMedium),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(Icons.close_rounded, size: 20, color: colors.neutralDark),
                onPressed: () => _removeAt(index),
              ),
            ],
          ),
        if (widget.addresses.length < widget.maxCount)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Expanded(
                child: CustomTextField(
                  controller: _addController,
                  label: widget.addLabel,
                  hint: '192.0.2.1:3000',
                  error: _error,
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: IconButton(
                  icon: Icon(Icons.add_rounded, color: colors.accent),
                  onPressed: _add,
                ),
              ),
            ],
          ),
      ],
    );
  }
}
