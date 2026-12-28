import 'package:flutter/material.dart';
import 'package:trusttunnel/common/localization/localization.dart';

enum ImportDuplicateChoice { update, addNew, cancel }

class ImportDuplicateDialog extends StatelessWidget {
  final String serverName;

  const ImportDuplicateDialog({
    super.key,
    required this.serverName,
  });

  static Future<ImportDuplicateChoice?> show(
    BuildContext context, {
    required String serverName,
  }) => showDialog<ImportDuplicateChoice>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ImportDuplicateDialog(serverName: serverName),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    key: const ValueKey('import-duplicate-dialog'),
    title: Text(context.ln.importDuplicateTitle),
    content: Text(context.ln.importDuplicateMessage(serverName)),
    actions: [
      TextButton(
        key: const ValueKey('import-duplicate-cancel'),
        onPressed: () => Navigator.of(context).pop(ImportDuplicateChoice.cancel),
        child: Text(context.ln.importDuplicateCancel),
      ),
      OutlinedButton(
        key: const ValueKey('import-duplicate-add-new'),
        onPressed: () => Navigator.of(context).pop(ImportDuplicateChoice.addNew),
        child: Text(context.ln.importDuplicateAddNew),
      ),
      FilledButton(
        key: const ValueKey('import-duplicate-update'),
        onPressed: () => Navigator.of(context).pop(ImportDuplicateChoice.update),
        child: Text(context.ln.importDuplicateUpdate),
      ),
    ],
  );
}
