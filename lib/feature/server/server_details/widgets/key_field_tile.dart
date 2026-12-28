import 'package:flutter/material.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_field_source.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_field_details_dialog.dart';

/// One visible key setting in the shared key-settings form.
///
/// Draws only from [ThemeData] so every visual style skins it automatically
/// without duplicating the form. Source is always shown as both word and icon.
class KeyFieldTile extends StatelessWidget {
  final KeyFieldMeta meta;
  final Widget value;
  final VoidCallback onTap;

  const KeyFieldTile({
    super.key,
    required this.meta,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ln = AppLocalizations.maybeOf(context);
    final sourcePresentation = KeyFieldSourcePresentation.of(meta.source, ln);
    final radius = BorderRadius.circular(12);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      if (meta.readOnly)
                        Icon(
                          Icons.lock_outline,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                      Flexible(
                        child: Text(
                          meta.label,
                          softWrap: true,
                          style: theme.textTheme.labelLarge,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Semantics(
                        label: sourcePresentation.semanticsLabel,
                        excludeSemantics: true,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: sourcePresentation.background(scheme),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: sourcePresentation.border(scheme)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 4,
                            children: [
                              Icon(
                                sourcePresentation.icon,
                                size: 14,
                                color: sourcePresentation.foreground(scheme),
                              ),
                              Text(
                                sourcePresentation.label,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: sourcePresentation.foreground(scheme),
                                  fontWeight: meta.source == KeyFieldSource.defaultValue
                                      ? FontWeight.w400
                                      : FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ],
              ),
              value,
            ],
          ),
        ),
      ),
    );
  }
}
