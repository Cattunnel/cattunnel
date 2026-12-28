import 'package:flutter/material.dart';
import 'package:trusttunnel/common/error/model/presentation_field.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_form_session.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_rows.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';

/// Level 1: «Все настройки ключа» — bilingual RU+EN search, 12 sections, and
/// subscription override/restore controls.
class KeySectionsView extends StatelessWidget {
  final KeyFormHost host;
  final List<PresentationField> fieldErrors;
  final Future<void> Function() onRestoreSubscription;
  final bool showInlineHeader;

  const KeySectionsView({
    super.key,
    required this.host,
    required this.fieldErrors,
    required this.onRestoreSubscription,
    this.showInlineHeader = false,
  });

  @override
  Widget build(BuildContext context) {
    final ln = context.ln;
    final view = host.view;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final query = host.session.query.trim();
    final matches = query.isEmpty ? const <KeyRow>[] : searchKeyRows(query, ln);

    return Column(
      key: const ValueKey('key-sections-view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (showInlineHeader)
          _InlineSubHeader(
            title: ln.keyAllSettingsLabel,
            onBack: host.session.back,
          ),
        CustomTextField(
          key: const ValueKey('key-settings-search'),
          value: host.session.query,
          label: ln.keySearchHint,
          hint: ln.keySearchHint,
          onChanged: host.session.search,
        ),
        if (query.isNotEmpty) ...[
          if (matches.isEmpty)
            Padding(
              key: const ValueKey('key-search-empty'),
              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
              child: Text(
                ln.keySearchEmpty,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
            )
          else
            for (final row in matches)
              _SearchResultTile(
                row: row,
                host: host,
                fieldErrors: fieldErrors,
              ),
        ] else ...[
          for (final section in KeySection.values)
            _SectionRowTile(
              section: section,
              host: host,
              fieldErrors: fieldErrors,
            ),
          if (view.fromSubscription) ...[
            const Divider(height: 8),
            DecoratedBox(
              decoration: BoxDecoration(
                color: context.colors.backgroundAdditional,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.65)),
              ),
              child: SwitchListTile(
                key: const ValueKey('key-subscription-override-switch'),
                title: Text(ln.subscriptionOverride),
                subtitle: Text(ln.subscriptionOverrideDescription),
                value: view.data.subscriptionOverride,
                onChanged: (value) async {
                  if (!value) {
                    await onRestoreSubscription();
                    return;
                  }
                  if (await host.confirmOverride()) {
                    host.change(subscriptionOverride: true);
                  }
                },
              ),
            ),
            OutlinedButton(
              key: const ValueKey('key-restore-subscription'),
              onPressed: onRestoreSubscription,
              child: Text(ln.keyRestoreFromSubscription),
            ),
          ],
        ],
      ],
    );
  }
}

class _SectionRowTile extends StatelessWidget {
  final KeySection section;
  final KeyFormHost host;
  final List<PresentationField> fieldErrors;

  const _SectionRowTile({
    required this.section,
    required this.host,
    required this.fieldErrors,
  });

  @override
  Widget build(BuildContext context) {
    final ln = context.ln;
    final view = host.view;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final radius = BorderRadius.circular(14);

    final disabled = section == KeySection.p2p && !view.isP2p;
    final hasError = sectionHasError(section, ln, view, fieldErrors);
    final changed = sectionChangedCount(section, view);
    final summary = hasError ? ln.serverSectionHasError : sectionSummary(ln, section, view);

    final titleStyle = theme.textTheme.bodyLarge?.copyWith(
      color: disabled ? scheme.onSurfaceVariant.withValues(alpha: 0.7) : null,
    );
    final summaryStyle = theme.textTheme.bodySmall?.copyWith(
      color: hasError
          ? scheme.error
          : disabled
          ? scheme.onSurfaceVariant.withValues(alpha: 0.7)
          : changed > 0
          ? scheme.tertiary
          : scheme.onSurfaceVariant,
      fontWeight: hasError || changed > 0 ? FontWeight.w600 : null,
    );

    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            flex: 3,
            child: Text(
              sectionTitle(ln, section),
              style: titleStyle,
              softWrap: true,
            ),
          ),
          Flexible(
            flex: 2,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 4,
              children: [
                Flexible(
                  child: Text(
                    summary,
                    style: summaryStyle,
                    textAlign: TextAlign.end,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (!disabled)
                  Icon(
                    Icons.chevron_right_rounded,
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
      key: ValueKey('key-section-${section.name}'),
      decoration: BoxDecoration(
        color: disabled
            ? scheme.surfaceContainerHighest.withValues(alpha: 0.35)
            : context.colors.backgroundAdditional,
        borderRadius: radius,
        border: Border.all(
          color: hasError ? scheme.error : scheme.outlineVariant.withValues(alpha: disabled ? 0.35 : 0.65),
        ),
      ),
      child: disabled
          ? content
          : Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: radius,
                onTap: () => host.session.open(KeySectionPage(section)),
                child: content,
              ),
            ),
    );
  }
}

class _SearchResultTile extends StatelessWidget {
  final KeyRow row;
  final KeyFormHost host;
  final List<PresentationField> fieldErrors;

  const _SearchResultTile({
    required this.row,
    required this.host,
    required this.fieldErrors,
  });

  @override
  Widget build(BuildContext context) {
    final ln = context.ln;
    final view = host.view;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final radius = BorderRadius.circular(14);
    final blockedReason = row.blockedBy(ln, view);
    final hasError = rowHasError(row, ln, view, fieldErrors);
    final sectionName = row.section == null ? null : sectionTitle(ln, row.section!);

    return DecoratedBox(
      key: ValueKey('key-search-result-${row.id}'),
      decoration: BoxDecoration(
        color: blockedReason != null
            ? scheme.surfaceContainerHighest.withValues(alpha: 0.35)
            : context.colors.backgroundAdditional,
        borderRadius: radius,
        border: Border.all(
          color: hasError ? scheme.error : scheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: () {
            if (row.section == null) {
              host.session.jump(const KeyHomePage(), row: row.id);
            } else {
              host.session.open(KeySectionPage(row.section!), row: row.id);
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                        row.label(ln),
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: blockedReason != null ? scheme.onSurfaceVariant.withValues(alpha: 0.7) : null,
                        ),
                        softWrap: true,
                      ),
                      if (blockedReason != null)
                        Text(
                          blockedReason,
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          softWrap: true,
                        )
                      else if (sectionName != null)
                        Text(
                          sectionName,
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                Flexible(
                  child: Text(
                    row.value(ln, view),
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.primary),
                    textAlign: TextAlign.end,
                    maxLines: 1,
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

class _InlineSubHeader extends StatelessWidget {
  final String title;
  final VoidCallback onBack;

  const _InlineSubHeader({
    required this.title,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        key: const ValueKey('key-subpage-back'),
        icon: const Icon(Icons.arrow_back_rounded),
        onPressed: onBack,
      ),
      Expanded(
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleMedium,
          softWrap: true,
        ),
      ),
    ],
  );
}
