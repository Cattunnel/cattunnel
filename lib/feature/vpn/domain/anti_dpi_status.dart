/// One step of the anti-DPI "auto", in words the home screen can show
/// under the connect button.
enum AntiDpiStep { tryingDirect, cut, tryingTechnique, worked, failed }

class AntiDpiStatus {
  final AntiDpiStep step;

  /// The technique being tried: 1-based among the techniques (not the
  /// plain connection).
  final int index;
  final int total;
  final int? mode;

  /// The network as the person knows it: the operator on mobile, the name
  /// or the automatic one elsewhere.
  final String networkName;

  /// The plain connection worked (for [AntiDpiStep.worked]).
  final bool plainWorked;

  /// How many techniques the failed round tried, and whether it tried the
  /// plain connection first.
  final int bypassTried;
  final bool triedPlain;

  const AntiDpiStatus({
    required this.step,
    this.index = 0,
    this.total = 0,
    this.mode,
    this.networkName = '',
    this.plainWorked = false,
    this.bypassTried = 0,
    this.triedPlain = false,
  });
}
