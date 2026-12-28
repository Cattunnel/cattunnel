import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:vpn_plugin/models/connect_failure.dart';

/// Main-screen status copy for a Home (P2P) server.
final class HomeServerPresentation {
  final String serverSubtitle;
  final String? statusTitle;
  final String? statusDetail;

  const HomeServerPresentation({
    required this.serverSubtitle,
    this.statusTitle,
    this.statusDetail,
  });
}

/// Computes main-screen status and subtitle copy for a Home (P2P) server.
HomeServerPresentation describeHomeStatus(
  AppLocalizations ln, {
  required VpnState state,
  ConnectFailure? lastFailure,
}) {
  if (state == VpnState.connected) {
    return HomeServerPresentation(serverSubtitle: ln.homeStatusConnectedSub);
  }

  if (state == VpnState.connecting) {
    return HomeServerPresentation(
      serverSubtitle: ln.homeStatusConnectedSub,
      statusDetail: ln.homeStatusSearching,
    );
  }

  if (state == VpnState.recovering || state == VpnState.waitingForRecovery) {
    return HomeServerPresentation(
      serverSubtitle: ln.homeStatusConnectedSub,
      statusTitle: ln.chainStatusNoConnection,
      statusDetail: ln.homeStatusReconnecting,
    );
  }

  if (lastFailure != null && lastFailure.isP2p) {
    final (detail, sub) = switch (lastFailure) {
      ConnectFailure.p2pOffline => (ln.homeFailureOffline, ln.homeFailureOfflineHint),
      ConnectFailure.p2pNoService => (ln.homeFailureNoService, ln.homeStatusConnectedSub),
      ConnectFailure.p2pNoPath => (ln.homeFailureNoPath, ln.homeStatusConnectedSub),
      ConnectFailure.p2pNoAnswer => (ln.homeFailureNoAnswer, ln.homeStatusConnectedSub),
      _ => (ln.homeFailureOffline, ln.homeFailureOfflineHint),
    };
    return HomeServerPresentation(
      serverSubtitle: sub,
      statusTitle: ln.chainStatusNoConnection,
      statusDetail: detail,
    );
  }

  return HomeServerPresentation(serverSubtitle: ln.homeStatusConnectedSub);
}
