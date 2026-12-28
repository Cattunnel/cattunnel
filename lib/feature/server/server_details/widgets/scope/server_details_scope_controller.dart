import 'package:flutter/foundation.dart';
import 'package:trusttunnel/common/error/model/presentation_exception.dart';
import 'package:trusttunnel/common/error/model/presentation_field.dart';
import 'package:trusttunnel/common/models/value_data.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/server_p2p_data.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';

typedef DataChangedCallback =
    void Function({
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
    });

abstract class ServerDetailsScopeController {
  abstract final ServerData data;
  abstract final ServerData initialData;
  abstract final List<RoutingProfile> routingProfiles;
  abstract final List<PresentationField> fieldErrors;

  abstract final String? id;

  abstract final bool loading;

  abstract final bool editing;

  /// Set when the new server (e.g. from an imported link) updates an
  /// existing manual one: that server's old address.
  abstract final String? replacedAddress;

  /// Name of the matching manual server waiting for "Update or add as new".
  abstract final String? pendingDuplicateServerName;

  abstract final bool hasChanges;

  abstract final PresentationException? error;

  abstract final void Function() fetchServer;

  abstract final void Function() resolveDuplicateAsUpdate;

  abstract final void Function() resolveDuplicateAsNew;

  abstract final DataChangedCallback changeData;

  abstract final void Function(ValueChanged<String> onSaved) submit;

  abstract final void Function(ValueChanged<String> onSaved) delete;

  abstract final void Function() pickPemCertificate;

  abstract final void Function() clearPemCertificate;

  abstract final void Function() restorePemCertificate;
}
