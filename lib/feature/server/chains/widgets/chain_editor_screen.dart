import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:trusttunnel/common/assets/asset_icons.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/data/domain/chain_hop_eligibility.dart';
import 'package:trusttunnel/data/model/chain.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope.dart';
import 'package:trusttunnel/feature/vpn/widgets/vpn_scope.dart';
import 'package:trusttunnel/widgets/buttons/custom_icon_button.dart';
import 'package:trusttunnel/widgets/custom_alert_dialog.dart';
import 'package:trusttunnel/widgets/custom_app_bar.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';
import 'package:trusttunnel/widgets/scaffold_wrapper.dart';

/// Create or edit a two-hop chain (`first` -> `second`).
///
/// Follows the layout in `ui-16-design.md` (section В): name field, sequential
/// hop 1 -> hop 2 pickers, second-hop padding toggle, and save/delete.
/// and Save action. Pops with `true` when saved or deleted.
class ChainEditorScreen extends StatefulWidget {
  final Chain? existing;

  const ChainEditorScreen({
    super.key,
    this.existing,
  });

  @override
  State<ChainEditorScreen> createState() => _ChainEditorScreenState();
}

class _ChainEditorScreenState extends State<ChainEditorScreen> {
  late final TextEditingController _nameController;
  bool _nameEditedByUser = false;
  Server? _firstServer;
  Server? _secondServer;
  bool _secondPaddingEnabled = true;
  bool _saving = false;
  bool _initialized = false;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.existing?.name ?? '');
    _nameEditedByUser = widget.existing != null && widget.existing!.name.trim().isNotEmpty;
    _secondPaddingEnabled = !(widget.existing?.secondHop?.padOff ?? false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;

    final servers = ServersScope.controllerOf(context).servers;
    if (servers.isEmpty) return;
    _initialized = true;

    final existing = widget.existing;
    if (existing != null) {
      final firstId = existing.firstHop?.serverId;
      final secondId = existing.secondHop?.serverId;
      _firstServer = firstId == null ? null : servers.firstWhereOrNull((s) => s.id == firstId);
      _secondServer = secondId == null ? null : servers.firstWhereOrNull((s) => s.id == secondId);
    } else {
      _firstServer = servers.first;
      _secondServer = servers.firstWhereOrNull(
        (candidate) => ChainHopEligibility.canBeSecondHop(first: _firstServer, candidate: candidate),
      );
      _syncDefaultName();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _syncDefaultName() {
    if (_nameEditedByUser) return;
    final first = _firstServer;
    final second = _secondServer;
    if (first != null && second != null) {
      _nameController.text = context.ln.chainDefaultName(first.serverData.name, second.serverData.name);
    }
  }

  bool get _canSave {
    if (_saving) return false;
    final first = _firstServer;
    final second = _secondServer;
    if (first == null || second == null) return false;
    if (!ChainHopEligibility.canBeSecondHop(first: first, candidate: second)) return false;

    return _nameController.text.trim().isNotEmpty;
  }

  Future<void> _pickFirst(List<Server> servers) async {
    final chosen = await Navigator.of(context).push<Server>(
      MaterialPageRoute<Server>(
        builder: (_) => _ChainHopPickerScreen(
          title: context.ln.chainFirstPickerTitle,
          servers: servers,
          currentId: _firstServer?.id,
          ineligibilityFor: (_) => null,
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _firstServer = chosen;
      if (_secondServer != null &&
          !ChainHopEligibility.canBeSecondHop(first: _firstServer, candidate: _secondServer)) {
        _secondServer = null;
      }
      _syncDefaultName();
    });
  }

  Future<void> _pickSecond(List<Server> servers) async {
    final chosen = await Navigator.of(context).push<Server>(
      MaterialPageRoute<Server>(
        builder: (_) => _ChainHopPickerScreen(
          title: context.ln.chainSecondPickerTitle,
          servers: servers,
          currentId: _secondServer?.id,
          ineligibilityFor: (candidate) => ChainHopEligibility.secondHopIssue(first: _firstServer, candidate: candidate),
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _secondServer = chosen;
      _syncDefaultName();
    });
  }

  Future<void> _save() async {
    if (!_canSave) return;
    final first = _firstServer!;
    final second = _secondServer!;
    final name = _nameController.text.trim();
    final repo = context.repositoryFactory.chainRepository;

    setState(() => _saving = true);
    try {
      final data = ChainData(
        name: name,
        hops: [
          ChainHop(position: 0, serverId: first.id, serverName: first.serverData.name),
          ChainHop(
            position: 1,
            serverId: second.id,
            serverName: second.serverData.name,
            padOff: !_secondPaddingEnabled,
          ),
        ],
        position: widget.existing?.position ?? 0,
        selected: widget.existing?.selected ?? false,
      );

      if (_editing) {
        await repo.updateChain(id: widget.existing!.id, request: data);
      } else {
        await repo.addChain(request: data);
      }
      if (!mounted) return;
      ServersScope.controllerOf(context, listen: false).fetchServers();
      context.showInfoSnackBar(message: context.ln.chainSavedSnackbar);
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final existing = widget.existing;
    if (existing == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => CustomAlertDialog(
        title: dialogContext.ln.chainDeleteTitle,
        content: Text(dialogContext.ln.chainDeleteDescription(existing.name)),
        actionsBuilder: (_) => [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.ln.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              dialogContext.ln.delete,
              style: TextStyle(color: dialogContext.colors.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    if (existing.selected) {
      await VpnScope.vpnControllerOf(context, listen: false).stop();
    }
    if (!mounted) return;
    await context.repositoryFactory.chainRepository.removeChain(id: existing.id);
    if (!mounted) return;
    ServersScope.controllerOf(context, listen: false).fetchServers();
    context.showInfoSnackBar(message: context.ln.chainDeletedSnackbar);
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final ln = context.ln;
    final theme = Theme.of(context);
    final colors = context.colors;
    final servers = ServersScope.controllerOf(context).servers;
    final missingFirst = _editing && _firstServer == null ? widget.existing?.firstHop?.serverName : null;
    final missingSecond = _editing && _secondServer == null ? widget.existing?.secondHop?.serverName : null;

    return ScaffoldWrapper(
      child: Scaffold(
        appBar: CustomAppBar(
          title: _editing ? widget.existing!.name : ln.chainNewTitle,
          leadingIconType: AppBarLeadingIconType.back,
          centerTitle: true,
          actions: [
            if (_editing)
              CustomIconButton.square(
                icon: AssetIcons.delete,
                color: colors.error,
                size: 24,
                onPressed: _delete,
              ),
          ],
        ),
        body: servers.length < 2 && !_editing
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    ln.chainNeedTwoServers,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        CustomTextField(
                          key: const ValueKey('chain-name-field'),
                          controller: _nameController,
                          label: ln.chainNameLabel,
                          onChanged: (_) {
                            _nameEditedByUser = true;
                            setState(() {});
                          },
                        ),
                        const SizedBox(height: 16),
                        _HopSelectorTile(
                          key: const ValueKey('chain-hop-1'),
                          stepLabel: ln.chainStepFirstLabel,
                          serverName: _firstServer?.serverData.name,
                          missingText: missingFirst == null ? null : ln.chainServerMissing(missingFirst),
                          actionLabel: _firstServer == null ? ln.chainChooseServer : ln.chainChangeServer,
                          onTap: () => _pickFirst(servers),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Center(
                            child: Icon(
                              Icons.arrow_downward_rounded,
                              size: 20,
                              color: colors.neutralDark,
                            ),
                          ),
                        ),
                        _HopSelectorTile(
                          key: const ValueKey('chain-hop-2'),
                          stepLabel: ln.chainStepSecondLabel,
                          serverName: _secondServer?.serverData.name,
                          missingText: missingSecond == null ? null : ln.chainServerMissing(missingSecond),
                          actionLabel: _secondServer == null ? ln.chainChooseServer : ln.chainChangeServer,
                          onTap: () => _pickSecond(servers),
                        ),
                        const SizedBox(height: 12),
                        SwitchListTile(
                          key: const ValueKey('chain-second-padding-switch'),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                          title: Text(ln.chainSecondPaddingLabel),
                          subtitle: _firstServer == null
                              ? null
                              : Text(
                                  ln.chainSecondPaddingHint(_firstServer!.serverData.name),
                                  style: theme.textTheme.bodySmall?.copyWith(color: colors.neutralDark),
                                ),
                          value: _secondPaddingEnabled,
                          onChanged: (value) => setState(() => _secondPaddingEnabled = value),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: FilledButton(
                        key: const ValueKey('chain-save-button'),
                        onPressed: _canSave ? _save : null,
                        child: Text(ln.save),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _HopSelectorTile extends StatelessWidget {
  final String stepLabel;
  final String? serverName;
  final String? missingText;
  final String actionLabel;
  final VoidCallback onTap;

  const _HopSelectorTile({
    super.key,
    required this.stepLabel,
    required this.serverName,
    required this.missingText,
    required this.actionLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.colors;
    final radius = BorderRadius.circular(14);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.backgroundAdditional,
        borderRadius: radius,
        border: Border.all(
          color: missingText != null
              ? colors.error
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              spacing: 12,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        stepLabel,
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.neutralDark),
                      ),
                      Text(
                        serverName ?? missingText ?? actionLabel,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: missingText != null
                              ? colors.error
                              : serverName == null
                              ? colors.neutralDark
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  actionLabel,
                  style: theme.textTheme.labelLarge?.copyWith(color: colors.accent),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChainHopPickerScreen extends StatelessWidget {
  final String title;
  final List<Server> servers;
  final String? currentId;
  final ChainSecondHopIneligibility? Function(Server candidate) ineligibilityFor;

  const _ChainHopPickerScreen({
    required this.title,
    required this.servers,
    required this.currentId,
    required this.ineligibilityFor,
  });

  @override
  Widget build(BuildContext context) {
    final ln = context.ln;
    final theme = Theme.of(context);
    final colors = context.colors;

    final eligible = <Server>[];
    final ineligible = <(Server, ChainSecondHopIneligibility)>[];
    for (final server in servers) {
      final issue = ineligibilityFor(server);
      if (issue == null) {
        eligible.add(server);
      } else {
        ineligible.add((server, issue));
      }
    }

    return ScaffoldWrapper(
      child: Scaffold(
        appBar: CustomAppBar(
          title: title,
          leadingIconType: AppBarLeadingIconType.back,
          centerTitle: true,
        ),
        body: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            for (final server in eligible)
              ListTile(
                key: ValueKey('chain-pick-eligible-${server.id}'),
                leading: Icon(
                  server.id == currentId ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  color: server.id == currentId ? colors.accent : colors.neutralDark,
                ),
                title: Text(server.serverData.name),
                onTap: () => Navigator.of(context).pop(server),
              ),
            if (ineligible.isNotEmpty) ...[
              const Divider(height: 24),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  ln.chainNotEligibleSection,
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.neutralDark),
                ),
              ),
              for (final (server, issue) in ineligible)
                ListTile(
                  key: ValueKey('chain-pick-ineligible-${server.id}'),
                  enabled: false,
                  title: Text(
                    server.serverData.name,
                    style: theme.textTheme.bodyLarge?.copyWith(color: colors.neutralDark),
                  ),
                  trailing: Text(
                    _ineligibilityText(ln, issue),
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.neutralDark),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  static String _ineligibilityText(AppLocalizations ln, ChainSecondHopIneligibility issue) => switch (issue) {
    ChainSecondHopIneligibility.http3 => ln.chainIneligibleHttp3,
    ChainSecondHopIneligibility.catTail => ln.chainIneligibleCatTail,
    ChainSecondHopIneligibility.p2pOnlyFirst => ln.chainIneligibleP2p,
    ChainSecondHopIneligibility.sameAsFirst => ln.chainIneligibleSameAsFirst,
    ChainSecondHopIneligibility.serverMissing => ln.chainIneligibleSameAsFirst,
  };
}
