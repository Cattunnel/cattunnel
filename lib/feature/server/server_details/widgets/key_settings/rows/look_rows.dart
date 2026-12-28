import 'dart:io';

import 'package:flutter/material.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_field_name.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/models/value_data.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/rows/tls_auto_note.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';

final lookRows = [
  KeyRow(
    id: 'sni',
    section: KeySection.look,
    settings: const {9},
    label: (ln) => ln.customSniLabel,
    detail: (ln) => ln.keySniDetail,
    keywords: 'имя сервера server name',
    value: (ln, view) => view.data.customSni ?? ln.keyValueNone,
    read: (data) => data.customSni,
    hasKeyTag: (data) => (data.customSni ?? '').isNotEmpty,
    errors: const [PresentationFieldName.sni],
    editor: KeyCustom(
      (context, host) => CustomTextField(
        value: host.view.data.customSni,
        label: context.ln.customSniLabel,
        hint: context.ln.customSniHint,
        keyboardType: TextInputType.url,
        onChanged: (text) => host.change(customSni: ValueData(text.trim().isEmpty ? null : text)),
        error: host.errorOf(PresentationFieldName.sni),
      ),
    ),
  ),
  KeyRow(
    id: 'sni-pool',
    section: KeySection.look,
    settings: const {},
    label: (ln) => ln.keySniPoolLabel,
    detail: (ln) => ln.keySniPoolDetail,
    keywords: 'sni имена names',
    value: (ln, view) => view.data.sniPool.isEmpty ? ln.keyValueNone : '${view.data.sniPool.length}',
    read: (data) => data.sniPool,
    hasKeyTag: (data) => data.sniPool.isNotEmpty,
    editor: KeyCustom(
      (context, host) => SelectableText(
        host.view.data.sniPool.isEmpty ? context.ln.keySniPoolEmpty : host.view.data.sniPool.join('\n'),
        style: context.textTheme.bodyMedium,
      ),
    ),
  ),
  KeyRow(
    id: 'tls-profile',
    section: KeySection.look,
    settings: const {22},
    label: (ln) => ln.tlsProfileLabel,
    detail: (ln) => ln.helpTlsProfileBody,
    keywords: 'ja3 ja4 chrome firefox браузер browser fingerprint',
    value: (ln, view) => _profileText(ln, _shownProfile(view.data)),
    read: (data) => data.tlsProfile,
    hasKeyTag: (data) => data.tlsProfile != ServerData.tlsProfileAuto,
    editor: KeyChoice<String>(
      options: (_) => [for (final profile in _profiles) KeyOption(profile, (ln) => _profileText(ln, profile))],
      read: (view) => _shownProfile(view.data),
      write: (host, profile) async => host.change(tlsProfile: profile),
      below: (view) =>
          view.data.tlsProfile == ServerData.tlsProfileAuto ? const TlsAutoNote() : const SizedBox.shrink(),
    ),
  ),
  KeyRow(
    id: 'block-quic',
    section: KeySection.look,
    settings: const {11},
    label: (ln) => ln.blockQuicLabel,
    detail: (ln) => ln.blockQuicDescription,
    keywords: 'udp 443 http3',
    value: (ln, view) => onOff(ln, view.data.blockQuic),
    read: (data) => data.blockQuic,
    hasKeyTag: (data) => data.blockQuic,
    editor: KeyToggle(
      read: (data) => data.blockQuic,
      write: (host, value) async => host.change(blockQuic: value),
    ),
  ),
];

/// "Like an Android app" (okhttp) only where it is plausible.
final _profiles = [
  ServerData.tlsProfileAuto,
  'chrome',
  'firefox',
  if (Platform.isAndroid) 'okhttp',
];

/// chrome_canary sends the same ClientHello as chrome, so it is shown as chrome.
String _shownProfile(ServerData data) => data.tlsProfile == 'chrome_canary'
    ? 'chrome'
    : _profiles.contains(data.tlsProfile)
    ? data.tlsProfile
    : ServerData.tlsProfileAuto;

String _profileText(AppLocalizations ln, String profile) => switch (profile) {
  'chrome' => ln.tlsProfileChrome,
  'firefox' => ln.tlsProfileFirefox,
  'okhttp' => ln.tlsProfileOkhttp,
  _ => ln.tlsProfileAuto,
};
