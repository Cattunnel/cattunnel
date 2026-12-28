import 'package:flutter/material.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/data/domain/tls_profile_auto.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';

/// What the automatic TLS fingerprint means on this device.
class TlsAutoNote extends StatefulWidget {
  const TlsAutoNote({super.key});

  @override
  State<TlsAutoNote> createState() => _TlsAutoNoteState();
}

class _TlsAutoNoteState extends State<TlsAutoNote> {
  TlsProfileChoice? _choice;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _take(TlsProfileAuto.current());
  }

  Future<void> _take(Future<TlsProfileChoice> pending) {
    final self = WeakReference(this);
    return pending.then((choice) {
      final state = self.target;
      if (state == null || !state.mounted) return;
      state._applyChoice(choice);
    });
  }

  void _applyChoice(TlsProfileChoice choice) {
    setState(() {
      _choice = choice;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final choice = _choice;
    if (choice == null) return const SizedBox.shrink();
    final name = _profileName(choice.profile);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          choice.browser == null ? context.ln.tlsProfileAutoRandom(name) : context.ln.tlsProfileAutoBrowser(name),
          style: context.textTheme.bodySmall,
        ),
        TextButton(
          onPressed: _busy
              ? null
              : () {
                  setState(() => _busy = true);
                  _take(TlsProfileAuto.redetect());
                },
          child: Text(context.ln.tlsProfileRedetect),
        ),
      ],
    );
  }

  static String _profileName(String profile) => switch (profile) {
    'chrome' || 'chrome_canary' => 'Chrome ${ConfigurationCodecKeys.engineChromeMajor}',
    'firefox' => 'Firefox 160',
    'okhttp' => 'Android',
    _ => profile,
  };
}
