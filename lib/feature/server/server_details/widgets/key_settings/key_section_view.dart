import 'package:flutter/material.dart';
import 'package:trusttunnel/common/error/model/presentation_field.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row_tile.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_rows.dart';

/// Level 2: all rows of one [KeySection], plus traffic-shape warning and
/// «Вернуть раздел как было».
class KeySectionView extends StatelessWidget {
  final KeySection section;
  final KeyFormHost host;
  final List<PresentationField> fieldErrors;
  final bool showInlineHeader;

  const KeySectionView({
    super.key,
    required this.section,
    required this.host,
    required this.fieldErrors,
    this.showInlineHeader = false,
  });

  @override
  Widget build(BuildContext context) {
    final ln = context.ln;
    final view = host.view;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rows = rowsForSection(section);
    final hasChanges = sectionChangedCount(section, view) > 0;
    final showWarning = sectionShowsShapeWarning(section, view);

    return Column(
      key: ValueKey('key-section-page-${section.name}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (showInlineHeader)
          Row(
            children: [
              IconButton(
                key: const ValueKey('key-subpage-back'),
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: host.session.back,
              ),
              Expanded(
                child: Text(
                  sectionTitle(ln, section),
                  style: theme.textTheme.titleMedium,
                  softWrap: true,
                ),
              ),
            ],
          ),
        for (final row in rows)
          KeyRowTile(
            row: row,
            host: host,
            fieldErrors: fieldErrors,
          ),
        if (showWarning)
          Padding(
            key: const ValueKey('key-shape-not-measured'),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Icon(Icons.info_outline_rounded, size: 18, color: scheme.tertiary),
                Expanded(
                  child: Text(
                    ln.keyShapeNotMeasured,
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    softWrap: true,
                  ),
                ),
              ],
            ),
          ),
        if (sectionCanRestore(section))
          OutlinedButton(
            key: const ValueKey('key-restore-section'),
            onPressed: hasChanges ? () => restoreSection(section, host) : null,
            child: Text(ln.keyRestoreSection),
          ),
      ],
    );
  }
}
