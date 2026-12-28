import 'package:flutter/material.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_field_source.dart';

/// Shows what a key setting does, its allowed values, who sets it, and where
/// the current value came from.
///
/// Honors [MediaQuery.disableAnimationsOf]: when reduced motion is on, opens
/// immediately with zero transition duration.
class KeyFieldDetailsDialog extends StatelessWidget {
  final KeyFieldMeta meta;

  const KeyFieldDetailsDialog({
    super.key,
    required this.meta,
  });

  static Future<void> show(
    BuildContext context, {
    required KeyFieldMeta meta,
  }) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
        transitionDuration: Duration.zero,
        pageBuilder: (dialogContext, _, _) => KeyFieldDetailsDialog(meta: meta),
      );
    }

    return showDialog<void>(
      context: context,
      builder: (_) => KeyFieldDetailsDialog(meta: meta),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ln = AppLocalizations.maybeOf(context);
    final sourcePresentation = KeyFieldSourcePresentation.of(meta.source, ln);

    return AlertDialog(
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          if (meta.readOnly)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(Icons.lock_outline, size: 20, color: scheme.onSurfaceVariant),
            ),
          Expanded(
            child: Text(meta.label, softWrap: true),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            _DetailBlock(
              heading: ln?.keyFieldDetailsSource ?? 'Источник значения',
              child: Semantics(
                label: sourcePresentation.semanticsLabel,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    Icon(sourcePresentation.icon, size: 16, color: sourcePresentation.foreground(scheme)),
                    Flexible(
                      child: Text(
                        sourcePresentation.label,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: sourcePresentation.foreground(scheme),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (meta.detail case final detail? when detail.trim().isNotEmpty)
              _DetailBlock(
                heading: ln?.keyFieldDetailsWhatItDoes ?? 'Что делает',
                child: Text(detail, softWrap: true, style: theme.textTheme.bodyMedium),
              ),
            if (meta.allowedValues case final allowed? when allowed.trim().isNotEmpty)
              _DetailBlock(
                heading: ln?.keyFieldDetailsAllowedValues ?? 'Допустимые значения',
                child: Text(allowed, softWrap: true, style: theme.textTheme.bodyMedium),
              ),
            if (meta.ownerNote case final owner? when owner.trim().isNotEmpty)
              _DetailBlock(
                heading: ln?.keyFieldDetailsOwner ?? 'Кто задаёт',
                child: Text(owner, softWrap: true, style: theme.textTheme.bodyMedium),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(ln?.keyFieldDetailsClose ?? 'Закрыть'),
        ),
      ],
    );
  }
}

class _DetailBlock extends StatelessWidget {
  final String heading;
  final Widget child;

  const _DetailBlock({required this.heading, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(
          heading,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        child,
      ],
    );
  }
}

/// Visual and semantic mapping for [KeyFieldSource] using word + icon (never color alone).
@immutable
class KeyFieldSourcePresentation {
  final String label;
  final String semanticsLabel;
  final IconData icon;
  final KeyFieldSource source;

  const KeyFieldSourcePresentation._({
    required this.label,
    required this.semanticsLabel,
    required this.icon,
    required this.source,
  });

  static KeyFieldSourcePresentation of(KeyFieldSource source, AppLocalizations? ln) => switch (source) {
    KeyFieldSource.defaultValue => KeyFieldSourcePresentation._(
      source: source,
      label: ln?.keyFieldSourceDefault ?? 'по умолчанию',
      semanticsLabel: ln?.keyFieldSourceDefaultSemantics ?? 'по умолчанию',
      icon: Icons.tune_outlined,
    ),
    KeyFieldSource.key => KeyFieldSourcePresentation._(
      source: source,
      label: ln?.keyFieldSourceKey ?? 'из ключа',
      semanticsLabel: ln?.keyFieldSourceKeySemantics ?? 'из ключа',
      icon: Icons.vpn_key_rounded,
    ),
    KeyFieldSource.subscription => KeyFieldSourcePresentation._(
      source: source,
      label: ln?.keyFieldSourceSubscription ?? 'из подписки',
      semanticsLabel: ln?.keyFieldSourceSubscriptionSemantics ?? 'из подписки',
      icon: Icons.bolt_rounded,
    ),
    KeyFieldSource.aboveSubscription => KeyFieldSourcePresentation._(
      source: source,
      label: ln?.keyFieldSourceAboveSubscription ?? 'выше подписки',
      semanticsLabel: ln?.keyFieldSourceAboveSubscriptionSemantics ?? 'выше подписки',
      icon: Icons.pan_tool_alt_outlined,
    ),
    KeyFieldSource.user => KeyFieldSourcePresentation._(
      source: source,
      label: ln?.keyFieldSourceUser ?? 'изменено',
      semanticsLabel: ln?.keyFieldSourceUserSemantics ?? 'изменено вами',
      icon: Icons.pan_tool_alt_outlined,
    ),
  };

  Color foreground(ColorScheme scheme) => switch (source) {
    KeyFieldSource.defaultValue => scheme.onSurfaceVariant,
    KeyFieldSource.key || KeyFieldSource.subscription => scheme.primary,
    KeyFieldSource.aboveSubscription || KeyFieldSource.user => scheme.tertiary,
  };

  Color background(ColorScheme scheme) => switch (source) {
    KeyFieldSource.defaultValue => Colors.transparent,
    KeyFieldSource.key || KeyFieldSource.subscription => scheme.primaryContainer.withValues(alpha: 0.45),
    KeyFieldSource.aboveSubscription || KeyFieldSource.user => scheme.tertiaryContainer.withValues(alpha: 0.55),
  };

  Color border(ColorScheme scheme) => switch (source) {
    KeyFieldSource.defaultValue => scheme.outlineVariant,
    KeyFieldSource.key || KeyFieldSource.subscription => scheme.primary.withValues(alpha: 0.5),
    KeyFieldSource.aboveSubscription || KeyFieldSource.user => scheme.tertiary.withValues(alpha: 0.6),
  };
}
