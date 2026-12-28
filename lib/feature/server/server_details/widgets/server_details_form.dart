import 'package:flutter/material.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_field_name.dart';
import 'package:trusttunnel/common/error/model/presentation_field.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/utils/validation_utils.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_form_session.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_home_view.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_section_view.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_sections_view.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope_aspect.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope_controller.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/subscription_override_dialog.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope.dart';

/// Two-level 1.6 key settings form:
/// - Level 0 ([KeyHomePage]): name, subscription badge, 5 main settings, and
///   always-visible «Все настройки ключа».
/// - Level 1 ([KeySectionsPage]): RU+EN search, 12 sections, and subscription
///   override / restore controls.
/// - Level 2 ([KeySectionPage]): all rows of one section with source, limits,
///   blocked reasons, shape warning, and section restore.
class ServerDetailsForm extends StatefulWidget {
  final KeyFormSession? session;
  final bool isP2p;

  const ServerDetailsForm({
    super.key,
    this.session,
    this.isP2p = false,
  });

  @override
  State<ServerDetailsForm> createState() => _ServerDetailsFormState();
}

class _ServerDetailsFormState extends State<ServerDetailsForm> implements KeyFormHost {
  late ServerData _formData;
  late ServerData _initialData;
  late List<PresentationField> _fieldErrors;
  late List<RoutingProfile> _routingProfiles;
  KeyFormSession? _ownedSession;
  KeyPage? _lastPage;

  KeyFormSession get _session => widget.session ?? _ownedSession!;

  bool get _hasExternalSession => widget.session != null;

  @override
  void initState() {
    super.initState();
    if (widget.session == null) {
      _ownedSession = KeyFormSession();
    }
    _lastPage = _session.page;
    _session.addListener(_onSessionChanged);
    final controller = ServerDetailsScope.controllerOf(context, listen: false);
    _formData = controller.data;
    _initialData = controller.initialData;
    _fieldErrors = controller.fieldErrors;
    _routingProfiles = controller.routingProfiles;
  }

  void _onSessionChanged() {
    final currentPage = _session.page;
    if (currentPage == _lastPage) return;
    _lastPage = currentPage;
    if (_session.openRows.isNotEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final scrollable = Scrollable.maybeOf(context);
      if (scrollable != null && scrollable.position.hasPixels && scrollable.position.pixels > 0) {
        scrollable.position.jumpTo(0);
      }
    });
  }

  @override
  void didUpdateWidget(covariant ServerDetailsForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      (oldWidget.session ?? _ownedSession)?.removeListener(_onSessionChanged);
      if (widget.session == null && _ownedSession == null) {
        _ownedSession = KeyFormSession();
      } else if (widget.session != null && _ownedSession != null) {
        _ownedSession!.dispose();
        _ownedSession = null;
      }
      _lastPage = _session.page;
      _session.addListener(_onSessionChanged);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dataSpecific = ServerDetailsScope.controllerOf(
      context,
      aspect: ServerDetailsScopeAspect.data,
    );
    final fieldErrors = ServerDetailsScope.controllerOf(
      context,
      aspect: ServerDetailsScopeAspect.fieldErrors,
    ).fieldErrors;

    _formData = dataSpecific.data;
    _initialData = dataSpecific.initialData;
    _routingProfiles = dataSpecific.routingProfiles;
    _fieldErrors = fieldErrors;
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChanged);
    _ownedSession?.dispose();
    _ownedSession = null;
    super.dispose();
  }

  @override
  KeyView get view => KeyView(
    data: _formData,
    initial: _initialData,
    profiles: _routingProfiles,
    padCustomPicked: _session.padCustomPicked,
    isP2p: widget.isP2p || _formData.isP2p,
  );

  @override
  KeyFormSession get session => _session;

  @override
  DataChangedCallback get change => ServerDetailsScope.controllerOf(context, listen: false).changeData;

  @override
  String? errorOf(PresentationFieldName name) => ValidationUtils.getErrorString(context, _fieldErrors, name);

  @override
  bool get asksOverride => SubscriptionChallenge.needsChallenge(_formData);

  @override
  Future<bool> confirmOverride() async {
    if (!asksOverride) return true;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (_) => const SubscriptionOverrideDialog(),
    );

    return accepted == true && mounted;
  }

  @override
  void pickCertificate() => ServerDetailsScope.controllerOf(context, listen: false).pickPemCertificate();

  @override
  void clearCertificate() => ServerDetailsScope.controllerOf(context, listen: false).clearPemCertificate();

  @override
  void restoreCertificate() => ServerDetailsScope.controllerOf(context, listen: false).restorePemCertificate();

  Future<void> _restoreSubscription() async {
    final controller = ServerDetailsScope.controllerOf(context, listen: false);
    final id = controller.id;
    if (id == null) return;
    try {
      await context.dependencyFactory.subscriptionSyncService.restoreServer(
        Server(id: id, serverData: _formData),
      );
      if (!mounted) return;
      controller.fetchServer();
      ServersScope.controllerOf(context, listen: false).fetchServers();
    } on Object {
      if (mounted) {
        context.showInfoSnackBar(message: context.ln.subscriptionRestoreFailed);
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _session,
    builder: (context, _) => Padding(
      padding: const EdgeInsets.all(16),
      child: switch (_session.page) {
        KeyHomePage() => KeyHomeView(
          host: this,
          fieldErrors: _fieldErrors,
        ),
        KeySectionsPage() => KeySectionsView(
          host: this,
          fieldErrors: _fieldErrors,
          onRestoreSubscription: _restoreSubscription,
          showInlineHeader: !_hasExternalSession,
        ),
        KeySectionPage(:final section) => KeySectionView(
          section: section,
          host: this,
          fieldErrors: _fieldErrors,
          showInlineHeader: !_hasExternalSession,
        ),
      },
    ),
  );
}
