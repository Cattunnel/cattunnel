import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:trusttunnel/common/controller/widget/state_consumer.dart';
import 'package:trusttunnel/common/error/model/presentation_exception.dart';
import 'package:trusttunnel/common/error/model/presentation_field.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/models/value_data.dart';
import 'package:trusttunnel/common/utils/routing_profile_utils.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/server_p2p_data.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/feature/server/server_details/controller/servers_details_controller.dart';
import 'package:trusttunnel/feature/server/server_details/controller/servers_details_states.dart';
import 'package:trusttunnel/feature/server/server_details/domain/service/server_details_service.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope_aspect.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope_controller.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';

/// {@template products_scope_template}
/// Provides Products controller to the widget tree
/// {@endtemplate}
class ServerDetailsScope extends StatefulWidget {
  final Widget child;
  final ServerData? initialData;
  final String? serverId;

  /// {@macro products_scope_template}
  const ServerDetailsScope({
    required this.child,
    required this.serverId,
    this.initialData,
    super.key,
  });

  /// Get the controller from context
  static ServerDetailsScopeController controllerOf(
    BuildContext context, {
    bool listen = true,
    ServerDetailsScopeAspect? aspect,
  }) => _InheritedServerDetailsScope.serversControllerOf(context, listen: listen, aspect: aspect);

  /// Lightweight scope for widget tests without repository or database wiring.
  @visibleForTesting
  static Widget forTest({
    required ServerData data,
    required List<RoutingProfile> routingProfiles,
    required Widget child,
    ServerData? initialData,
    List<PresentationField> fieldErrors = const [],
    bool editing = true,
    bool isUnsavedImport = false,
    String? id = 'test-server',
    String? pendingDuplicateServerName,
    VoidCallback? resolveDuplicateAsUpdate,
    VoidCallback? resolveDuplicateAsNew,
    DataChangedCallback? changeData,
  }) => _InheritedServerDetailsScope(
    state: ServerDetailsState.idle(
      data: data,
      initialData: initialData ?? data,
      fieldErrors: fieldErrors,
      routingProfiles: routingProfiles,
    ),
    changeData: changeData ?? ({
      String? serverName,
      String? ipAddress,
      String? domain,
      String? username,
      String? password,
      bool? enableIpv6,
      bool? subscriptionOverride,
      bool? antiDpi,
      int? antiDpiMode,
      String? tlsProfile,
      String? tlsAuthKey,
      String? antiDpiDesync,
      int? h2PaddingFrames,
      int? h2PaddingFramesMin,
      bool? h2PaddingPerStream,
      int? h2PaddingMinBytes,
      int? h2PaddingMaxBytes,
      int? h2PaddingStreamBytes,
      int? h2PaddingSessionBytes,
      int? keepaliveIntervalSecs,
      String? keepaliveSignal,
      int? sessionLifetimeSecs,
      List<String>? rotationAddresses,
      bool? rotationEnabled,
      int? rotationMinSecs,
      int? rotationMaxSecs,
      bool? cattailEnabled,
      String? cattailPorts,
      String? cattailKey,
      String? cattailPattern,
      bool? xhttpEnabled,
      String? xhttpPath,
      bool? xhttpEncryptionEnabled,
      int? xhttpPadFrames,
      int? xhttpPadMinBytes,
      int? xhttpPadMaxBytes,
      int? xhttpPadBudget,
      TransportTuning? transportTuning,
      bool? blockQuic,
      bool? ruExit,
      String? pathToPemFile,
      VpnProtocol? protocol,
      String? routingProfileId,
      List<String>? dnsServers,
      ValueData<String>? clientRandom,
      ValueData<String>? customSni,
      ValueData<ServerP2pData?>? p2p,
    }) {},
    fetchServer: () {},
    resolveDuplicateAsUpdate: resolveDuplicateAsUpdate ?? () {},
    resolveDuplicateAsNew: resolveDuplicateAsNew ?? () {},
    delete: (_) {},
    submit: (_) {},
    editing: editing,
    isUnsavedImport: isUnsavedImport,
    replacedAddress: null,
    pendingDuplicateServerName: pendingDuplicateServerName,
    id: id,
    pickPemCertificate: () {},
    clearPemCertificate: () {},
    restorePemCertificate: () {},
    child: child,
  );

  @override
  State<ServerDetailsScope> createState() => _ServerDetailsScopeState();
}

class _ServerDetailsScopeState extends State<ServerDetailsScope> {
  late final ServerDetailsController _controller;

  @override
  void initState() {
    super.initState();
    final repositoryFactory = context.repositoryFactory;

    final initialServerData =
        widget.initialData ??
        const ServerData.empty().copyWith(
          routingProfileId: RoutingProfileUtils.defaultRoutingProfileId,
        );

    _controller = ServerDetailsController(
      routingRepository: repositoryFactory.routingRepository,
      repository: repositoryFactory.serverRepository,
      detailsService: ServerDetailsServiceImpl(),
      serverId: widget.serverId,
      initialState: ServerDetailsState.initial(
        data: initialServerData,
        initialData: initialServerData,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => StateConsumer<ServerDetailsController, ServerDetailsState>(
    controller: _controller,
    builder: (context, state, _) => _InheritedServerDetailsScope(
      state: state,
      changeData: _controller.dataChanged,
      delete: _controller.delete,
      fetchServer: _controller.fetch,
      resolveDuplicateAsUpdate: _controller.resolveDuplicateAsUpdate,
      resolveDuplicateAsNew: _controller.resolveDuplicateAsNew,
      submit: _controller.submit,
      editing: widget.serverId != null,
      isUnsavedImport: widget.serverId == null && widget.initialData != null,
      replacedAddress: _controller.replacedAddress,
      pendingDuplicateServerName: _controller.pendingDuplicateServerName,
      id: widget.serverId,
      pickPemCertificate: _controller.pickPemCertificate,
      clearPemCertificate: _controller.clearPemCertificate,
      restorePemCertificate: _controller.restorePemCertificate,
      child: widget.child,
    ),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

class _InheritedServerDetailsScope extends InheritedModel<ServerDetailsScopeAspect>
    implements ServerDetailsScopeController {
  @override
  final bool editing;

  final bool isUnsavedImport;

  @override
  final String? id;

  @override
  final String? replacedAddress;

  @override
  final String? pendingDuplicateServerName;

  @override
  final DataChangedCallback changeData;

  @override
  final void Function() fetchServer;

  @override
  final void Function() resolveDuplicateAsUpdate;

  @override
  final void Function() resolveDuplicateAsNew;

  @override
  final void Function() pickPemCertificate;

  @override
  final void Function() clearPemCertificate;

  @override
  final void Function() restorePemCertificate;

  @override
  final void Function(ValueChanged<String> onSaved) delete;

  @override
  final void Function(ValueChanged<String> onSaved) submit;

  final ServerDetailsState _state;

  const _InheritedServerDetailsScope({
    required ServerDetailsState state,
    required this.changeData,
    required this.fetchServer,
    required this.resolveDuplicateAsUpdate,
    required this.resolveDuplicateAsNew,
    required this.delete,
    required this.submit,
    required this.editing,
    required this.isUnsavedImport,
    required this.replacedAddress,
    required this.pendingDuplicateServerName,
    required this.id,
    required this.pickPemCertificate,
    required this.clearPemCertificate,
    required this.restorePemCertificate,
    required super.child,
  }) : _state = state;

  static _InheritedServerDetailsScope serversControllerOf(
    BuildContext context, {
    bool listen = true,
    ServerDetailsScopeAspect? aspect,
  }) => _productsScope(context, listen: listen, aspect: aspect) ?? _notFoundInheritedWidgetOfExactType();

  @override
  bool updateShouldNotify(_InheritedServerDetailsScope oldWidget) =>
      _state != oldWidget._state ||
      isUnsavedImport != oldWidget.isUnsavedImport ||
      replacedAddress != oldWidget.replacedAddress ||
      pendingDuplicateServerName != oldWidget.pendingDuplicateServerName;

  @override
  bool updateShouldNotifyDependent(
    covariant _InheritedServerDetailsScope oldWidget,
    Set<ServerDetailsScopeAspect> dependencies,
  ) {
    if (dependencies.isEmpty) return updateShouldNotify(oldWidget);

    bool hasAnyChanges = false;

    for (final aspect in dependencies) {
      hasAnyChanges |= switch (aspect) {
        ServerDetailsScopeAspect.loading => loading != oldWidget.loading,
        ServerDetailsScopeAspect.exception => error != oldWidget.error,
        ServerDetailsScopeAspect.fieldErrors => !listEquals(fieldErrors, oldWidget.fieldErrors),
        ServerDetailsScopeAspect.data =>
          _state.data != oldWidget._state.data ||
              isUnsavedImport != oldWidget.isUnsavedImport ||
              !listEquals(routingProfiles, oldWidget.routingProfiles) ||
              replacedAddress != oldWidget.replacedAddress ||
              pendingDuplicateServerName != oldWidget.pendingDuplicateServerName,
      };

      if (hasAnyChanges) {
        return hasAnyChanges;
      }
    }

    return false;
  }

  static _InheritedServerDetailsScope? _productsScope(
    BuildContext context, {
    bool listen = true,
    ServerDetailsScopeAspect? aspect,
  }) => (listen
      ? InheritedModel.inheritFrom<_InheritedServerDetailsScope>(
          context,
          aspect: aspect,
        )
      : context.getElementForInheritedWidgetOfExactType<_InheritedServerDetailsScope>()?.widget
            as _InheritedServerDetailsScope?);

  static Never _notFoundInheritedWidgetOfExactType<T extends InheritedModel<ServerDetailsScopeAspect>>() =>
      throw ArgumentError(
        'Inherited widget out of scope and not found of $T exact type',
        'out_of_scope',
      );

  @override
  ServerData get data => _state.data;

  @override
  ServerData get initialData => _state.initialData;

  @override
  List<PresentationField> get fieldErrors => [..._state.fieldErrors];

  @override
  List<RoutingProfile> get routingProfiles => [..._state.routingProfiles];

  @override
  PresentationException? get error => _state.error;

  @override
  bool get loading => _state.loading || routingProfiles.isEmpty;

  @override
  bool get hasChanges => _state.data != _state.initialData || isUnsavedImport;
}
