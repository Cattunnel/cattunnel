import 'package:flutter/material.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/feature/vpn/domain/connection_doctor.dart';
import 'package:trusttunnel/feature/vpn/widgets/vpn_scope.dart';

/// What the anti-DPI "auto" is doing, right under the connect button.
///
/// The automation tries several handshakes in a row, and without a word the
/// person sees only a spinner for a minute. The words are plain on purpose:
/// no TTL, no SNI, no mode numbers - "the filter cuts the connection",
/// "I remembered: this network needs the bypass".
class AntiDpiStatusLine extends StatelessWidget {
  /// Over a picture the theme's grey may not read; the picture's own colour.
  final Color? color;

  const AntiDpiStatusLine({super.key, this.color});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([VpnScope.antiDpiStatus, ConnectionDoctor.marsikOpen]),
    builder: (context, _) => AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      // While Marsik's window is open he says it: two voices with two
      // wordings of one moment contradicted each other.
      child: _shown == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _text(context, _shown!),
                textAlign: TextAlign.center,
                style: context.textTheme.bodySmall?.copyWith(color: color ?? context.colors.neutralDark),
              ),
            ),
    ),
  );

  AntiDpiStatus? get _shown => ConnectionDoctor.marsikOpen.value ? null : VpnScope.antiDpiStatus.value;

  String _text(BuildContext context, AntiDpiStatus status) => switch (status.step) {
    AntiDpiStep.tryingDirect => context.ln.antiDpiStatusDirect,
    AntiDpiStep.cut => context.ln.antiDpiStatusCut,
    AntiDpiStep.tryingTechnique =>
      status.total == 1
          ? context.ln.antiDpiStatusTechniqueSingle
          : context.ln.antiDpiStatusTechnique(status.index, status.total),
    AntiDpiStep.worked =>
      status.plainWorked
          ? context.ln.antiDpiStatusWorkedPlain(status.networkName)
          : context.ln.antiDpiStatusWorkedBypass(status.networkName),
    AntiDpiStep.failed =>
      status.triedPlain
          ? context.ln.antiDpiStatusFailedPlain(status.bypassTried)
          : context.ln.antiDpiStatusFailedModes(status.bypassTried),
  };
}
