import 'package:flutter/material.dart';
import 'package:trusttunnel/common/error/model/presentation_field.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_field_details_dialog.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_form_session.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_rows.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/sections/server_form_number_field.dart';

/// Renders one [KeyRow] in either compact home style or full section-detail style.
class KeyRowTile extends StatefulWidget {
  final KeyRow row;
  final KeyFormHost host;
  final List<PresentationField> fieldErrors;
  final bool homeStyle;

  const KeyRowTile({
    super.key,
    required this.row,
    required this.host,
    required this.fieldErrors,
    this.homeStyle = false,
  });

  @override
  State<KeyRowTile> createState() => _KeyRowTileState();
}

class _KeyRowTileState extends State<KeyRowTile> {
  @override
  void initState() {
    super.initState();
    _scheduleScrollIfTargeted();
  }

  @override
  void didUpdateWidget(covariant KeyRowTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scheduleScrollIfTargeted();
  }

  void _scheduleScrollIfTargeted() {
    if (!widget.host.session.takeScrollTo(widget.row.id)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0.2,
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final host = widget.host;
    final view = host.view;
    final ln = context.ln;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final blockedReason = row.blockedBy(ln, view);
    final blocked = blockedReason != null;
    final errorText = _errorText(ln, view);
    final hasError = errorText != null;

    final editor = row.editor;
    final alwaysOpen = editor is KeyCustom && editor.alwaysOpen;
    final isToggle = editor is KeyToggle;
    final open = !blocked && (alwaysOpen || host.session.openRows.contains(row.id) || hasError);

    if (alwaysOpen && !blocked && widget.homeStyle) {
      return KeyedSubtree(
        key: ValueKey('key-row-${row.id}'),
        child: editor.build(context, host),
      );
    }

    final radius = BorderRadius.circular(14);
    final borderColor = hasError
        ? scheme.error
        : blocked
        ? scheme.outlineVariant.withValues(alpha: 0.35)
        : scheme.outlineVariant.withValues(alpha: 0.65);

    final labelStyle = (widget.homeStyle ? theme.textTheme.titleSmall : theme.textTheme.bodyLarge)?.copyWith(
      color: blocked ? scheme.onSurfaceVariant.withValues(alpha: 0.7) : null,
    );
    final valueStyle = theme.textTheme.bodyMedium?.copyWith(
      color: blocked
          ? scheme.onSurfaceVariant.withValues(alpha: 0.7)
          : hasError
          ? scheme.error
          : scheme.primary,
      fontWeight: FontWeight.w500,
    );

    final subtitle = _subtitleText(ln, view, blockedReason);
    final subtitleColor = blocked
        ? scheme.onSurfaceVariant.withValues(alpha: 0.75)
        : scheme.onSurfaceVariant;

    final header = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              spacing: 2,
              children: [
                Text(row.label(ln), style: labelStyle, softWrap: true),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(color: subtitleColor),
                    softWrap: true,
                  ),
                if (errorText != null)
                  Text(
                    errorText,
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
                    softWrap: true,
                  ),
              ],
            ),
          ),
          if (isToggle)
            Switch(
              key: ValueKey('key-switch-${row.id}'),
              value: editor.read(view.data),
              onChanged: blocked ? null : (value) => editor.write(host, value),
            )
          else if (!alwaysOpen)
            Flexible(
              flex: 2,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 2,
                children: [
                  Flexible(
                    child: Text(
                      row.value(ln, view),
                      style: valueStyle,
                      textAlign: TextAlign.end,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (!blocked)
                    Icon(
                      open ? Icons.expand_less_rounded : Icons.chevron_right_rounded,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                ],
              ),
            ),
        ],
      ),
    );

    return DecoratedBox(
      key: ValueKey('key-row-${row.id}'),
      decoration: BoxDecoration(
        color: blocked
            ? scheme.surfaceContainerHighest.withValues(alpha: 0.35)
            : context.colors.backgroundAdditional,
        borderRadius: radius,
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isToggle || alwaysOpen || blocked)
            header
          else
            Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: radius,
                onTap: () => host.session.toggleRow(row.id),
                child: header,
              ),
            ),
          if (open && !isToggle)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  const Divider(height: 1),
                  if (row.detail != null)
                    Text(
                      row.detail!(ln),
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      softWrap: true,
                    ),
                  _buildEditor(context, editor),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String? _errorText(AppLocalizations ln, KeyView view) {
    final live = widget.row.problem(ln, view);
    if (live != null) return live;
    for (final name in widget.row.errors) {
      final err = widget.host.errorOf(name);
      if (err != null) return err;
    }

    return null;
  }

  String? _subtitleText(AppLocalizations ln, KeyView view, String? blockedReason) {
    if (blockedReason != null) return blockedReason;

    if (widget.homeStyle) {
      return widget.row.hint?.call(ln);
    }

    final parts = <String>[];
    final source = widget.row.sourceOf(view);
    final sourceLabel = KeyFieldSourcePresentation.of(source, ln).label;
    parts.add(sourceLabel);

    if (widget.row.isChanged(view) && !widget.row.secret) {
      final oldVal = widget.row.value(ln, view.before);
      if (oldVal.isNotEmpty) {
        parts.add(ln.keyWasValue(oldVal));
      }
    }

    final limitText = widget.row.limit?.call(ln, view);
    if (limitText != null) {
      parts.add(limitText);
    }

    return parts.isEmpty ? null : parts.join(' · ');
  }

  Widget _buildEditor(BuildContext context, KeyEditor editor) {
    final ln = context.ln;
    final view = widget.host.view;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return switch (editor) {
      KeyToggle() => const SizedBox.shrink(),
      KeyCustom(:final build) => build(context, widget.host),
      KeyChoice(:final options, :final read, :final below) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          for (final option in options(view))
            _ChoiceOptionRow(
              key: ValueKey('key-option-${widget.row.id}-${option.value}'),
              selected: read(view) == option.value,
              label: option.label(ln),
              hint: option.hint?.call(ln),
              onTap: () => editor.pick(widget.host, option.value),
              setupLabel: widget.homeStyle && option.setupRow != null && read(view) == option.value
                  ? ln.keySetupRowAction
                  : null,
              onSetup: option.setupRow == null
                  ? null
                  : () {
                      final target = keyRowById(option.setupRow!);
                      if (target.section != null) {
                        widget.host.session.open(KeySectionPage(target.section!), row: target.id);
                      }
                    },
            ),
          if (below != null) below(view),
        ],
      ),
      KeyNumbers(:final numbers) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          for (final n in numbers)
            buildServerNumberField(
              context,
              drafts: widget.host.session.numberDrafts,
              key: n.id,
              fieldKey: ValueKey('key-number-${n.id}'),
              label: n.label(ln),
              hint: n.hint?.call(ln),
              value: n.read(view),
              min: n.min(view),
              max: n.max(view),
              onChanged: (value) => n.write(widget.host, value),
            ),
          if (widget.row.problem(ln, view) case final problem?)
            Text(
              problem,
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
            ),
        ],
      ),
    };
  }
}

class _ChoiceOptionRow extends StatelessWidget {
  final bool selected;
  final String label;
  final String? hint;
  final VoidCallback onTap;
  final String? setupLabel;
  final VoidCallback? onSetup;

  const _ChoiceOptionRow({
    super.key,
    required this.selected,
    required this.label,
    required this.onTap,
    this.hint,
    this.setupLabel,
    this.onSetup,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Material(
      color: selected ? scheme.primaryContainer.withValues(alpha: 0.35) : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            spacing: 8,
            children: [
              Icon(
                selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                size: 20,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label, style: theme.textTheme.bodyMedium, softWrap: true),
                    if (hint != null)
                      Text(
                        hint!,
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        softWrap: true,
                      ),
                  ],
                ),
              ),
              if (setupLabel != null && onSetup != null)
                TextButton(
                  onPressed: onSetup,
                  child: Text(setupLabel!),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
