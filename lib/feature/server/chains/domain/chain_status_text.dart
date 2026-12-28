import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/data/model/active_target.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/feature/vpn/domain/chain_hop_status.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/connect_failure.dart';

/// Status and server-row lines for a selected [ChainTarget] on the main screen.
final class ChainHomePresentation {
  /// Primary title for the server row (`Осло > Рейкьявик`).
  final String serverTitle;

  /// Subtitle under the server row (`Цепочка, сайты видят Рейкьявик`,
  /// or `Интернет закрыт до восстановления` on drop, or missing-server error).
  final String serverSubtitle;

  /// Main connection status headline override, or `null` to use default.
  final String? statusTitle;

  /// Detail line under the connection status headline, or `null` to use default.
  final String? statusDetail;

  const ChainHomePresentation({
    required this.serverTitle,
    required this.serverSubtitle,
    this.statusTitle,
    this.statusDetail,
  });
}

/// Computes main-screen copy for a two-hop [ChainTarget].
ChainHomePresentation describeChainHome(
  AppLocalizations ln, {
  required ChainTarget target,
  required VpnState state,
  ChainHopStatus? hopStatus,
}) {
  final first = target.firstHopDisplayName;
  final second = target.secondHopDisplayName;
  final serverTitle = '$first > $second';

  final missingName = target.missingServerName;
  if (missingName != null) {
    return ChainHomePresentation(
      serverTitle: serverTitle,
      serverSubtitle: ln.chainServerMissing(missingName),
    );
  }

  final activeStatus = hopStatus != null && hopStatus.chainId == target.chain.id ? hopStatus : null;
  final isTrouble =
      state == VpnState.waitingForRecovery || state == VpnState.recovering || state == VpnState.waitingForNetwork;

  if (state == VpnState.connected) {
    return ChainHomePresentation(
      serverTitle: serverTitle,
      serverSubtitle: ln.chainSubtitleExit(second),
    );
  }

  final failure = activeStatus?.lastFailure;
  if (failure != null && (isTrouble || state == VpnState.disconnected)) {
    final detail = _failureLine(ln, failure, first: first, second: second);
    return ChainHomePresentation(
      serverTitle: serverTitle,
      serverSubtitle: isTrouble ? ln.chainInternetBlocked : ln.chainSubtitleExit(second),
      statusTitle: ln.chainStatusNoConnection,
      statusDetail: detail,
    );
  }

  if (state == VpnState.connecting) {
    final hop1Up = activeStatus?.hop1State == VpnState.connected;
    return ChainHomePresentation(
      serverTitle: serverTitle,
      serverSubtitle: ln.chainSubtitleExit(second),
      statusDetail: hop1Up ? ln.chainStatusConnectingSecond(first, second) : ln.chainStatusConnectingFirst(first),
    );
  }

  if (isTrouble) {
    final hop1Up = activeStatus?.hop1State == VpnState.connected;
    return ChainHomePresentation(
      serverTitle: serverTitle,
      serverSubtitle: ln.chainInternetBlocked,
      statusTitle: ln.chainStatusNoConnection,
      statusDetail: hop1Up ? ln.chainErrorSecondDown(first, second) : ln.chainErrorFirstDown(first, second),
    );
  }

  return ChainHomePresentation(
    serverTitle: serverTitle,
    serverSubtitle: ln.chainSubtitleExit(second),
  );
}

String _failureLine(
  AppLocalizations ln,
  ChainHopFailure event, {
  required String first,
  required String second,
}) {
  if (event.hop == ChainHopFailure.firstHop) {
    return ln.chainErrorFirstDown(first, second);
  }

  return switch (event.failure) {
    ConnectFailure.proxyServerRefused => ln.chainErrorSecondRefused(second),
    ConnectFailure.proxyAuth => ln.chainErrorKeyRejected(second),
    _ => ln.chainErrorSecondDown(first, second),
  };
}
