import 'package:flutter/material.dart';
import 'package:trusttunnel/common/assets/assets_images.dart';
import 'package:trusttunnel/common/error/model/presentation_field.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_form_session.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row_tile.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_rows.dart';
import 'package:trusttunnel/widgets/y2k/marsik_image.dart';

/// Level 0: the first screen of «Настройки ключа» (5 main rows + name/subscription
/// + always-visible «Все настройки ключа (изменено: N)»).
class KeyHomeView extends StatelessWidget {
  final KeyFormHost host;
  final List<PresentationField> fieldErrors;

  const KeyHomeView({
    super.key,
    required this.host,
    required this.fieldErrors,
  });

  @override
  Widget build(BuildContext context) {
    final ln = context.ln;
    final view = host.view;
    final data = view.data;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final changedCount = allSectionsChangedCount(view);
    final hasAnyError = anySectionHasError(ln, view, fieldErrors);

    return Column(
      key: const ValueKey('key-home-view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        KeyRowTile(
          row: keyRowById('name'),
          host: host,
          fieldErrors: fieldErrors,
          homeStyle: true,
        ),
        if (data.subscriptionName case final subName? when subName.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              ln.keySubscriptionLabel(subName),
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              softWrap: true,
            ),
          ),
        if (data.subscriptionOverride)
          Row(
            children: [
              const MarsikImage(AssetImages.catAlert, height: 28),
              const SizedBox(width: 8),
              Icon(
                Icons.pan_tool_alt_outlined,
                size: 18,
                color: scheme.tertiary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  ln.subscriptionDifferent,
                  style: theme.textTheme.bodySmall,
                  softWrap: true,
                ),
              ),
            ],
          ),
        for (final row in homeKeyRows)
          KeyRowTile(
            row: row,
            host: host,
            fieldErrors: fieldErrors,
            homeStyle: true,
          ),
        const Divider(height: 8),
        _AllSettingsTile(
          changedCount: changedCount,
          hasError: hasAnyError,
          onTap: () => host.session.open(const KeySectionsPage()),
        ),
      ],
    );
  }
}

class _AllSettingsTile extends StatelessWidget {
  final int changedCount;
  final bool hasError;
  final VoidCallback onTap;

  const _AllSettingsTile({
    required this.changedCount,
    required this.hasError,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ln = context.ln;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final radius = BorderRadius.circular(14);

    return DecoratedBox(
      key: const ValueKey('key-all-settings-row'),
      decoration: BoxDecoration(
        color: context.colors.backgroundAdditional,
        borderRadius: radius,
        border: Border.all(
          color: hasError ? scheme.error : scheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    spacing: 2,
                    children: [
                      Text(
                        ln.keyAllSettingsLabel,
                        style: theme.textTheme.titleSmall,
                        softWrap: true,
                      ),
                      if (hasError)
                        Text(
                          ln.serverSectionHasError,
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
                        ),
                    ],
                  ),
                ),
                if (changedCount > 0)
                  Flexible(
                    child: Text(
                      ln.keyChangedCount(changedCount),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: hasError ? scheme.error : scheme.tertiary,
                        fontWeight: FontWeight.w600,
                      ),
                      textAlign: TextAlign.end,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                Icon(Icons.chevron_right_rounded, size: 20, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
