import 'package:flutter/material.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/utils/deep_link_uri_normalizer.dart';
import 'package:trusttunnel/common/utils/qr_import.dart';
import 'package:trusttunnel/common/utils/subscription_share_link.dart';
import 'package:trusttunnel/data/repository/deep_link_repository.dart';
import 'package:trusttunnel/widgets/custom_alert_dialog.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';

/// Dialog for importing a server (`tt://`) or subscription
/// (`cattunnel://subscription?...`) by pasting a link.
///
/// Pops with [ServerData], [SubscriptionData] or [QrImportSubscriptionCode]
/// on success, or `null` if the user cancels.
class ImportLinkDialog extends StatefulWidget {
  final DeepLinkRepository repository;

  const ImportLinkDialog({
    super.key,
    required this.repository,
  });

  @override
  State<ImportLinkDialog> createState() => _ImportLinkDialogState();
}

class _ImportLinkDialogState extends State<ImportLinkDialog> {
  final _controller = TextEditingController();
  String? _error;
  bool _loading = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomAlertDialog(
    title: context.ln.importLinkDialogTitle,
    scrollable: true,
    content: CustomTextField(
      controller: _controller,
      hint: context.ln.importLinkHint,
      error: _error,
      autofocus: true,
    ),
    actionsBuilder: (spacing) => [
      TextButton(
        onPressed: context.pop,
        child: Text(context.ln.cancel),
      ),
      TextButton(
        onPressed: _loading ? null : () => _import(context),
        child: Text(context.ln.importHint),
      ),
    ],
  );

  Future<void> _import(BuildContext context) async {
    final text = _controller.text.trim();
    final code = SubscriptionShareLink.tryDecodeCode(text);
    if (code != null) {
      context.pop<Object>(result: QrImportSubscriptionCode(code: code.code, base: code.base));
      return;
    }

    final subscription = SubscriptionShareLink.tryDecode(text);
    if (subscription != null) {
      context.pop<Object>(result: subscription);
      return;
    }

    final normalized = DeepLinkUriNormalizer.normalize(text);

    if (normalized == null) {
      setState(() => _error = context.ln.importLinkInvalidError);

      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final server = await widget.repository.parseDataFromLink(deepLink: normalized);

      if (context.mounted) {
        context.pop<Object>(result: server);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = context.ln.importLinkInvalidError;
        });
      }
    }
  }
}
