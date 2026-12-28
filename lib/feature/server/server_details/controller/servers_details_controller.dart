import 'package:trusttunnel/common/controller/concurrency/sequential_controller_handler.dart';
import 'package:trusttunnel/common/controller/controller/state_controller.dart';
import 'package:trusttunnel/common/error/exception_utils.dart';
import 'package:trusttunnel/common/error/model/presentation_code_exception.dart';
import 'package:trusttunnel/common/error/model/presentation_exception.dart';
import 'package:trusttunnel/common/error/model/presentation_field.dart';
import 'package:trusttunnel/common/models/value_data.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_p2p_data.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/data/repository/routing_repository.dart';
import 'package:trusttunnel/data/repository/server_repository.dart';
import 'package:trusttunnel/feature/server/server_details/controller/servers_details_states.dart';
import 'package:trusttunnel/feature/server/server_details/domain/service/server_details_service.dart';
import 'package:vpn_plugin/domain/desync_string.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';

/// {@template products_controller}
/// Controller for managing products and purchase operations.
/// {@endtemplate}
final class ServerDetailsController extends BaseStateController<ServerDetailsState> with SequentialControllerHandler {
  final ServerRepository _repository;
  final RoutingRepository _routingRepository;
  final ServerDetailsService _detailsService;
  final String? _serverId;

  /// Set when a server being added (e.g. from an imported link) is a new
  /// version of an existing manual server - see
  /// [ServerDetailsService.findServerToReplace]. Saving then updates that
  /// server instead of adding a duplicate.
  String? _replacingServerId;
  String? _replacingServerName;
  String? _replacingServerAddress;

  /// Matching manual server waiting for the user to choose "Update" or "Add as new".
  Server? _pendingDuplicate;
  Set<String> _existingServerNames = const {};

  /// The old address of the manual server a new link is about to update
  /// (null when adding a new server or editing one) - for the "port
  /// updated 8443 -> 9443" snackbar.
  String? get replacedAddress => _replacingServerAddress;

  /// Name of the matching manual server when the import duplicate prompt is pending.
  String? get pendingDuplicateServerName => _pendingDuplicate?.serverData.name;

  /// {@macro products_controller}
  ServerDetailsController({
    required ServerRepository repository,
    required RoutingRepository routingRepository,
    required ServerDetailsService detailsService,
    required String? serverId,
    super.initialState = const ServerDetailsState.initial(),
  }) : _repository = repository,
       _routingRepository = routingRepository,
       _detailsService = detailsService,
       _serverId = serverId;

  /// Make a purchase for the given product ID
  void fetch() {
    handle(
      () async {
        setState(
          ServerDetailsState.loading(
            data: state.data,
            initialData: state.initialData,
            fieldErrors: state.fieldErrors,
            routingProfiles: state.routingProfiles,
          ),
        );

        final profiles = await _routingRepository.getAllProfiles();
        if (_serverId == null) {
          String serverName = state.data.name.trim();
          String routingProfileId = state.data.routingProfileId;
          final servers = await _repository.getAllServers();
          _existingServerNames = servers.map((server) => server.serverData.name).toSet();
          final replacing = _detailsService.findServerToReplace(state.data, servers);

          if (replacing != null) {
            _pendingDuplicate = replacing;
          } else if (serverName.isNotEmpty) {
            serverName = _detailsService.fallbackDuplicateNames(
              serverName,
              _existingServerNames,
            );
          }

          final resolvedData = state.data.copyWith(
            name: serverName,
            routingProfileId: routingProfileId,
          );
          setState(
            ServerDetailsState.idle(
              data: resolvedData,
              initialData: resolvedData,
              fieldErrors: state.fieldErrors,
              routingProfiles: profiles,
            ),
          );

          return;
        }

        final server = await _repository.getServerById(id: _serverId);

        if (server == null) {
          throw const PresentationNotFoundException();
        }

        setState(
          ServerDetailsState.idle(
            data: server.serverData,
            initialData: server.serverData,
            fieldErrors: state.fieldErrors,
            routingProfiles: profiles,
          ),
        );
      },
      errorHandler: _onError,
      completionHandler: _onCompleted,
    );
  }

  void resolveDuplicateAsUpdate() => handle(
    () {
      final replacing = _pendingDuplicate;
      if (replacing == null) return;
      _pendingDuplicate = null;
      _replacingServerId = replacing.id;
      _replacingServerName = replacing.serverData.name;
      _replacingServerAddress = replacing.serverData.ipAddress;
      final incomingName = state.data.name.trim();
      final updatedName = incomingName.isNotEmpty
          ? _detailsService.fallbackDuplicateNames(
              incomingName,
              _existingServerNames.difference({replacing.serverData.name}),
            )
          : replacing.serverData.name;
      final nextData = state.data.copyWith(
        name: updatedName,
        routingProfileId: replacing.serverData.routingProfileId,
      );
      setState(
        ServerDetailsState.idle(
          data: nextData,
          initialData: nextData,
          fieldErrors: state.fieldErrors,
          routingProfiles: state.routingProfiles,
        ),
      );
    },
    errorHandler: _onError,
    completionHandler: _onCompleted,
  );

  void resolveDuplicateAsNew() => handle(
    () {
      if (_pendingDuplicate == null) return;
      _pendingDuplicate = null;
      _replacingServerId = null;
      _replacingServerName = null;
      _replacingServerAddress = null;
      var serverName = state.data.name.trim();
      if (serverName.isNotEmpty) {
        serverName = _detailsService.fallbackDuplicateNames(serverName, _existingServerNames);
      }
      final nextData = state.data.copyWith(name: serverName);
      setState(
        ServerDetailsState.idle(
          data: nextData,
          initialData: nextData,
          fieldErrors: state.fieldErrors,
          routingProfiles: state.routingProfiles,
        ),
      );
    },
    errorHandler: _onError,
    completionHandler: _onCompleted,
  );

  void pickPemCertificate() => handle(
    () async {
      setState(
        ServerDetailsState.loading(
          data: state.data,
          initialData: state.initialData,
          fieldErrors: state.fieldErrors,
          routingProfiles: state.routingProfiles,
        ),
      );
      final certificate = await _repository.pickCertificate();
      if (certificate == null) {
        return;
      }
      setState(
        ServerDetailsState.idle(
          data: state.data.copyWith(
            certificate: ValueData(
              certificate,
            ),
          ),
          initialData: state.initialData,
          fieldErrors: state.fieldErrors,
          routingProfiles: state.routingProfiles,
        ),
      );
    },
    errorHandler: _onError,
    completionHandler: _onCompleted,
  );

  void clearPemCertificate() => handle(
    () async {
      setState(
        ServerDetailsState.idle(
          data: state.data.copyWith(
            certificate: const ValueData(null),
          ),
          initialData: state.initialData,
          fieldErrors: state.fieldErrors,
          routingProfiles: state.routingProfiles,
        ),
      );
    },
    errorHandler: _onError,
    completionHandler: _onCompleted,
  );

  void restorePemCertificate() => handle(
    () async {
      setState(
        ServerDetailsState.idle(
          data: state.data.copyWith(
            certificate: ValueData(state.initialData.certificate),
          ),
          initialData: state.initialData,
          fieldErrors: state.fieldErrors,
          routingProfiles: state.routingProfiles,
        ),
      );
    },
    errorHandler: _onError,
    completionHandler: _onCompleted,
  );

  void dataChanged({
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
  }) => handle(
    () {
      final normalizedP2p = p2p == null
          ? null
          : ValueData(
              p2p.value == null
                  ? null
                  : (p2p.value!.remember ? p2p.value : p2p.value!.copyWith(lastAddress: '', clearLastSeen: true)),
            );
      setState(
        ServerDetailsState.idle(
          fieldErrors: state.fieldErrors,
          initialData: state.initialData,
          routingProfiles: state.routingProfiles,
          data: state.data.copyWith(
            name: serverName ?? state.data.name,
            ipAddress: (ipAddress ?? state.data.ipAddress).trim(),
            domain: (domain ?? state.data.domain).trim(),
            username: (username ?? state.data.username).trim(),
            password: (password ?? state.data.password).trim(),
            vpnProtocol: protocol ?? state.data.vpnProtocol,
            routingProfileId: routingProfileId ?? state.data.routingProfileId,
            dnsServers: (dnsServers ?? state.data.dnsServers).map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
            ipv6: enableIpv6 ?? state.data.ipv6,
            subscriptionOverride: subscriptionOverride ?? state.data.subscriptionOverride,
            antiDpi: antiDpi ?? state.data.antiDpi,
            antiDpiMode: antiDpiMode ?? state.data.antiDpiMode,
            tlsProfile: tlsProfile ?? state.data.tlsProfile,
            tlsAuthKey: (tlsAuthKey ?? state.data.tlsAuthKey).trim(),
            antiDpiDesync: antiDpiDesync ?? state.data.antiDpiDesync,
            h2PaddingFrames: h2PaddingFrames ?? state.data.h2PaddingFrames,
            h2PaddingFramesMin: h2PaddingFramesMin ?? state.data.h2PaddingFramesMin,
            h2PaddingPerStream: h2PaddingPerStream ?? state.data.h2PaddingPerStream,
            h2PaddingMinBytes: h2PaddingMinBytes ?? state.data.h2PaddingMinBytes,
            h2PaddingMaxBytes: h2PaddingMaxBytes ?? state.data.h2PaddingMaxBytes,
            h2PaddingStreamBytes: h2PaddingStreamBytes ?? state.data.h2PaddingStreamBytes,
            h2PaddingSessionBytes: h2PaddingSessionBytes ?? state.data.h2PaddingSessionBytes,
            keepaliveIntervalSecs: keepaliveIntervalSecs ?? state.data.keepaliveIntervalSecs,
            keepaliveSignal: keepaliveSignal ?? state.data.keepaliveSignal,
            sessionLifetimeSecs: sessionLifetimeSecs ?? state.data.sessionLifetimeSecs,
            rotationAddresses: rotationAddresses ?? state.data.rotationAddresses,
            rotationEnabled: rotationEnabled ?? state.data.rotationEnabled,
            rotationMinSecs: rotationMinSecs ?? state.data.rotationMinSecs,
            rotationMaxSecs: rotationMaxSecs ?? state.data.rotationMaxSecs,
            cattailEnabled: cattailEnabled ?? state.data.cattailEnabled,
            cattailPorts: cattailPorts ?? state.data.cattailPorts,
            cattailKey: cattailKey ?? state.data.cattailKey,
            cattailPattern: cattailPattern ?? state.data.cattailPattern,
            xhttpEnabled: xhttpEnabled ?? state.data.xhttpEnabled,
            xhttpPath: xhttpPath ?? state.data.xhttpPath,
            xhttpEncryptionEnabled: xhttpEncryptionEnabled ?? state.data.xhttpEncryptionEnabled,
            xhttpPadFrames: xhttpPadFrames ?? state.data.xhttpPadFrames,
            xhttpPadMinBytes: xhttpPadMinBytes ?? state.data.xhttpPadMinBytes,
            xhttpPadMaxBytes: xhttpPadMaxBytes ?? state.data.xhttpPadMaxBytes,
            xhttpPadBudget: xhttpPadBudget ?? state.data.xhttpPadBudget,
            transportTuning: transportTuning ?? state.data.transportTuning,
            blockQuic: blockQuic ?? state.data.blockQuic,
            ruExit: ruExit ?? state.data.ruExit,
            tlsPrefix: const ValueData(null),
            customSni: customSni == null ? null : ValueData(customSni.value?.trim()),
            p2p: normalizedP2p,
          ),
        ),
      );
    },
    errorHandler: _onError,
    completionHandler: _onCompleted,
  );

  void submit(void Function(String name) onSaved) => handle(
    () async {
      setState(
        ServerDetailsState.loading(
          data: state.data.copyWith(
            name: state.data.name.trim(),
            ipAddress: state.data.ipAddress.trim(),
            domain: state.data.domain.trim(),
            username: state.data.username.trim(),
            password: state.data.password.trim(),
            dnsServers: state.data.dnsServers.map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
            ipv6: state.data.ipv6,
            tlsPrefix: const ValueData(null),
            customSni: ValueData(state.data.customSni?.trim()),
            tlsAuthKey: state.data.tlsAuthKey.trim().toLowerCase(),
            antiDpiDesync: DesyncString.normalize(state.data.antiDpiDesync),
          ),
          initialData: state.initialData,
          fieldErrors: state.fieldErrors,
          routingProfiles: state.routingProfiles,
        ),
      );

      final servers = await _repository.getAllServers();

      final otherNames = servers.map((server) => server.serverData.name).toSet();
      if (_serverId != null) {
        otherNames.remove(state.initialData.name);
      }
      if (_replacingServerName != null) {
        otherNames.remove(_replacingServerName);
      }
      final List<PresentationField> filedErrors = _detailsService.validateData(
        data: state.data,
        otherServersNames: otherNames,
      );

      if (filedErrors.isEmpty) {
        final targetId = _serverId ?? _replacingServerId;
        if (targetId != null) {
          await _repository.setNewServer(
            id: targetId,
            request: state.data,
          );
        } else {
          await _repository.addNewServer(
            request: state.data,
          );
        }
        onSaved(
          state.data.name,
        );
      }

      setState(
        ServerDetailsState.idle(
          data: state.data,
          initialData: state.initialData,
          fieldErrors: filedErrors,
          routingProfiles: state.routingProfiles,
        ),
      );
    },
    errorHandler: _onError,
    completionHandler: _onCompleted,
  );

  void delete(
    void Function(String name) onDeleted,
  ) => handle(
    () async {
      setState(
        ServerDetailsState.loading(
          data: state.data,
          initialData: state.initialData,
          fieldErrors: state.fieldErrors,
          routingProfiles: state.routingProfiles,
        ),
      );

      await _repository.removeServer(serverId: _serverId!);

      setState(
        ServerDetailsState.idle(
          data: state.data,
          initialData: state.initialData,
          fieldErrors: state.fieldErrors,
          routingProfiles: state.routingProfiles,
        ),
      );

      onDeleted(
        state.data.name,
      );
    },
    errorHandler: _onError,
    completionHandler: _onCompleted,
  );

  PresentationException _parseException(Object? exception) =>
      ExceptionUtils.toPresentationException(exception: exception);

  Future<void> _onError(Object? error, StackTrace _) async {
    final presentationException = _parseException(error);

    setState(
      ServerDetailsState.exception(
        exception: presentationException,
        data: state.data,
        initialData: state.initialData,
        fieldErrors: state.fieldErrors,
        routingProfiles: state.routingProfiles,
      ),
    );
  }

  Future<void> _onCompleted() async {
    if (state.error != null) return;
    setState(
      ServerDetailsState.idle(
        data: state.data,
        initialData: state.initialData,
        fieldErrors: state.fieldErrors,
        routingProfiles: state.routingProfiles,
      ),
    );
  }
}
