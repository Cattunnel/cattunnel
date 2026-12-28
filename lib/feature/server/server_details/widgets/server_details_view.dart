import 'package:flutter/material.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/import_duplicate_dialog.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_form_session.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope_aspect.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_form.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_full_screen_view.dart';
import 'package:trusttunnel/widgets/common/scaffold_messenger_provider.dart';
import 'package:trusttunnel/widgets/discard_changes_dialog.dart';
import 'package:trusttunnel/widgets/secure_screen.dart';

class ServerDetailsView extends StatefulWidget {
  const ServerDetailsView({
    super.key,
  });

  @override
  State<ServerDetailsView> createState() => _ServerDetailsViewState();
}

class _ServerDetailsViewState extends State<ServerDetailsView> {
  late bool hasChanges;
  late final KeyFormSession _session;
  bool _duplicatePromptShown = false;
  bool _cancelledImport = false;

  @override
  void initState() {
    super.initState();
    _session = KeyFormSession()..addListener(_onSessionChanged);
    ServerDetailsScope.controllerOf(context, listen: false).fetchServer();
  }

  void _onSessionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChanged);
    _session.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = ServerDetailsScope.controllerOf(context, aspect: ServerDetailsScopeAspect.data);
    hasChanges = scope.hasChanges;
    final duplicateName = scope.pendingDuplicateServerName;
    if (duplicateName != null && !_duplicatePromptShown) {
      _duplicatePromptShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _promptDuplicateChoice(duplicateName));
    }
  }

  Future<void> _promptDuplicateChoice(String serverName) async {
    if (!mounted) return;
    final choice = await ImportDuplicateDialog.show(context, serverName: serverName);
    if (!mounted) return;
    final controller = ServerDetailsScope.controllerOf(context, listen: false);
    switch (choice) {
      case ImportDuplicateChoice.update:
        controller.resolveDuplicateAsUpdate();
      case ImportDuplicateChoice.addNew:
        controller.resolveDuplicateAsNew();
      case ImportDuplicateChoice.cancel:
      case null:
        setState(() => _cancelledImport = true);
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
    }
  }

  @override
  // The form can show the password: no screenshots / Recents thumbnail.
  Widget build(BuildContext context) => SecureScreen(
    child: PopScope(
      canPop: _session.isHome && (!hasChanges || _cancelledImport),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (!_session.isHome) {
            _session.back();
          } else {
            _showNotSavedChangesWarning(context);
          }
        }
      },
      child: ServerDetailsFullScreenView(
        session: _session,
        body: ServerDetailsForm(session: _session),
      ),
    ),
  );

  void _showNotSavedChangesWarning(BuildContext context) {
    final parentScaffoldMessenger = ScaffoldMessenger.maybeOf(context);

    showDialog(
      context: context,
      builder: (innerContext) => ScaffoldMessengerProvider(
        value: parentScaffoldMessenger ?? ScaffoldMessenger.of(innerContext),
        child: DiscardChangesDialog(
          onDiscardPressed: context.pop,
        ),
      ),
    );
  }
}
