import 'package:flutter/material.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/widgets/custom_alert_dialog.dart';

/// Extracts the server host (and non-default port) shown to the user before
/// contacting [base].
String subscriptionImportDisplayHost(String base) {
  final uri = Uri.tryParse(base.trim());
  if (uri == null || uri.host.isEmpty) {
    return base.trim();
  }
  final defaultPort = uri.scheme == 'https' ? 443 : 80;
  if (uri.hasPort && uri.port != defaultPort) {
    return '${uri.host}:${uri.port}';
  }

  return uri.host;
}

/// Asks the user to confirm before contacting [base] to exchange a one-time
/// subscription code. Returns `true` only when the user taps Add; cancel or
/// dismissal returns `false` so no request or DB write happens.
Future<bool> confirmSubscriptionImport(BuildContext context, {required String base}) async {
  final host = subscriptionImportDisplayHost(base);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => CustomAlertDialog(
      title: dialogContext.ln.subscriptionImportConfirmTitle,
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: Theme.of(dialogContext).colorScheme.outlineVariant,
              ),
            ),
            child: SelectableText(
              host,
              style: Theme.of(dialogContext).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(dialogContext.ln.subscriptionImportConfirmBody),
        ],
      ),
      actionsBuilder: (_) => [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(dialogContext.ln.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(dialogContext.ln.subscriptionImportConfirmAction),
        ),
      ],
    ),
  );

  return confirmed == true;
}
