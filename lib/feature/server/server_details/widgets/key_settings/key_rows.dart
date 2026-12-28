import 'package:collection/collection.dart';
import 'package:intl/intl.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_field_name.dart';
import 'package:trusttunnel/common/error/model/presentation_field.dart';
import 'package:trusttunnel/common/localization/generated/intl/messages_all.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/common/models/value_data.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_row.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/rows/access_rows.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/rows/bypass_rows.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/rows/cattail_rows.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/rows/dns_rows.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/rows/headers_rows.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/rows/home_rows.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/rows/keepalive_rows.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/rows/look_rows.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/rows/nine_lives_rows.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/rows/p2p_rows.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/rows/pad_rows.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/rows/pool_rows.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/rows/rotation_rows.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';

/// Every row of the 1.6 key settings screen (all 62 settings + sniPool + xhttpServerKey + P2P).
final List<KeyRow> allKeyRows = [
  ...homeOnlyRows,
  ...accessRows,
  ...lookRows,
  ...bypassRows,
  ...nineLivesRows,
  ...padRows,
  ...catTailRows,
  ...poolRows,
  ...keepaliveRows,
  ...rotationRows,
  ...dnsRows,
  ...headersRows,
  ...p2pRows,
];

/// Rows shown on the first screen, in the order of ui-16-design.md.
final List<KeyRow> homeKeyRows = [
  keyRowById('method'),
  keyRowById('antidpi'),
  keyRowById('pad-tech'),
  keyRowById('routing-profile'),
  keyRowById('ru-exit'),
];

KeyRow keyRowById(String id) => allKeyRows.firstWhere((row) => row.id == id);

List<KeyRow> rowsForSection(KeySection section) =>
    allKeyRows.where((row) => row.section == section).toList(growable: false);

String sectionTitle(AppLocalizations ln, KeySection section) => switch (section) {
  KeySection.access => ln.keySectionAccess,
  KeySection.look => ln.keySectionLook,
  KeySection.bypass => ln.keySectionBypass,
  KeySection.nineLives => ln.keySectionNineLives,
  KeySection.pad => ln.keySectionPad,
  KeySection.catTail => ln.keySectionCatTail,
  KeySection.pool => ln.keySectionPool,
  KeySection.keepalive => ln.keySectionKeepalive,
  KeySection.rotation => ln.keySectionRotation,
  KeySection.dns => ln.keySectionDns,
  KeySection.headers => ln.keySectionHeaders,
  KeySection.p2p => ln.keySectionP2p,
};

/// How many rows in [section] were edited compared with [view.initial].
int sectionChangedCount(KeySection section, KeyView view) =>
    rowsForSection(section).where((row) => row.isChanged(view)).length;

/// Total count of edited rows inside «Все настройки ключа» sections.
int allSectionsChangedCount(KeyView view) =>
    allKeyRows.where((row) => row.section != null && row.isChanged(view)).length;

/// Whether [row] has a server-side validation error or a live validation problem.
bool rowHasError(KeyRow row, AppLocalizations ln, KeyView view, List<PresentationField> fieldErrors) {
  if (row.problem(ln, view) != null) return true;
  if (row.errors.isNotEmpty && fieldErrors.any((e) => row.errors.contains(e.fieldName))) return true;

  return false;
}

bool sectionHasError(
  KeySection section,
  AppLocalizations ln,
  KeyView view,
  List<PresentationField> fieldErrors,
) {
  if (rowsForSection(section).any((row) => rowHasError(row, ln, view, fieldErrors))) return true;
  if (fieldErrors.any((e) => e.fieldName == PresentationFieldName.expertSettings)) {
    return rowsForSection(section).any((row) => row.problem(ln, view) != null);
  }

  return false;
}

bool anySectionHasError(AppLocalizations ln, KeyView view, List<PresentationField> fieldErrors) =>
    KeySection.values.any((section) => sectionHasError(section, ln, view, fieldErrors));

/// Short status shown on the right side of each section row in «Все настройки ключа».
String sectionSummary(AppLocalizations ln, KeySection section, KeyView view) {
  if (section == KeySection.p2p) {
    return view.isP2p ? ln.keyValueOn : ln.keySectionP2pHomeOnly;
  }
  if (section == KeySection.headers) {
    return ln.keySectionHeadersEngine;
  }
  final changed = sectionChangedCount(section, view);
  if (changed > 0) {
    return ln.keyChangedCount(changed);
  }

  return switch (section) {
    KeySection.access => view.fromSubscription
        ? (view.data.subscriptionOverride ? ln.keyFieldSourceAboveSubscription : ln.keyFieldSourceSubscription)
        : (view.data.ipAddress.isNotEmpty ? ln.keyFieldSourceKey : ln.keyValueDefault),
    KeySection.look => ln.keyValueDefault,
    KeySection.bypass => keyRowById('antidpi').value(ln, view),
    KeySection.nineLives => onOff(ln, view.isNineLives),
    KeySection.pad => keyRowById('pad-tech').value(ln, view),
    KeySection.catTail => onOff(ln, view.data.cattailEnabled),
    KeySection.pool => isOwnShape(view.data) ? ln.keyValueOwn : ln.keyValueDefault,
    KeySection.keepalive => onOff(ln, view.data.keepaliveIntervalSecs != 0),
    KeySection.rotation => view.data.rotationAddresses.isEmpty
        ? onOff(ln, view.data.rotationEnabled)
        : ln.keyRotationAddressesCount(view.data.rotationAddresses.length),
    KeySection.dns =>
      view.data.dnsServers.isEmpty && view.data.ipv6 ? ln.keyValueDefault : ln.keyValueOwn,
    KeySection.headers => ln.keySectionHeadersEngine,
    KeySection.p2p => view.isP2p ? ln.keyValueOn : ln.keySectionP2pHomeOnly,
  };
}

/// Whether the section should show «Форма трафика с твоими числами не измерялась».
bool sectionShowsShapeWarning(KeySection section, KeyView view) => switch (section) {
  KeySection.pool => isOwnShape(view.data),
  KeySection.pad =>
    rowsForSection(KeySection.pad).any((r) => r.id != 'pad-tech' && r.isChanged(view)) ||
        (padTechOf(view) == PadTech.custom && view.tuning.padScheme.isNotEmpty),
  _ => false,
};

bool sectionCanRestore(KeySection section) =>
    section != KeySection.headers && section != KeySection.p2p;

/// Restores only the fields owned by [section] back to [host.view.initial].
void restoreSection(KeySection section, KeyFormHost host) {
  final init = host.view.initial;
  final tuning = host.view.tuning;
  final initTuning = init.transportTuning;

  for (final row in rowsForSection(section)) {
    if (row.editor case KeyNumbers(:final numbers)) {
      for (final n in numbers) {
        host.session.numberDrafts.remove(n.id);
      }
    }
  }

  switch (section) {
    case KeySection.access:
      host.change(
        ipAddress: init.ipAddress,
        domain: init.domain,
        username: init.username,
        password: init.password,
        tlsAuthKey: init.tlsAuthKey,
      );
      if (host.view.data.certificate != init.certificate) {
        host.restoreCertificate();
      }
    case KeySection.look:
      host.change(
        customSni: ValueData(init.customSni),
        tlsProfile: init.tlsProfile,
        blockQuic: init.blockQuic,
      );
    case KeySection.bypass:
      host.change(
        antiDpi: init.antiDpi,
        antiDpiMode: init.antiDpiMode,
        antiDpiDesync: init.antiDpiDesync,
      );
    case KeySection.nineLives:
      host.change(
        protocol: init.vpnProtocol,
        xhttpEnabled: init.xhttpEnabled,
        xhttpPath: init.xhttpPath,
      );
    case KeySection.pad:
      host.session.padCustomPicked = false;
      host.change(
        transportTuning: TransportTuning(
          connectUploadFrame: tuning.connectUploadFrame,
          xhttpUploadFrame: tuning.xhttpUploadFrame,
          connectXmux: tuning.connectXmux,
          xhttpXmux: tuning.xhttpXmux,
          padMode: initTuning.padMode,
          padScheme: initTuning.padScheme,
          padSchemeCleared: initTuning.padSchemeCleared,
          xhttpTlsPad: initTuning.xhttpTlsPad,
        ),
        xhttpPadFrames: init.xhttpPadFrames,
        xhttpPadMinBytes: init.xhttpPadMinBytes,
        xhttpPadMaxBytes: init.xhttpPadMaxBytes,
        xhttpPadBudget: init.xhttpPadBudget,
        h2PaddingFrames: init.h2PaddingFrames,
        h2PaddingFramesMin: init.h2PaddingFramesMin,
        h2PaddingPerStream: init.h2PaddingPerStream,
        h2PaddingMinBytes: init.h2PaddingMinBytes,
        h2PaddingMaxBytes: init.h2PaddingMaxBytes,
        h2PaddingStreamBytes: init.h2PaddingStreamBytes,
        h2PaddingSessionBytes: init.h2PaddingSessionBytes,
      );
    case KeySection.catTail:
      host.change(
        cattailEnabled: init.cattailEnabled,
        cattailPorts: init.cattailPorts,
        cattailKey: init.cattailKey,
        cattailPattern: init.cattailPattern,
      );
    case KeySection.pool:
      host.change(
        transportTuning: TransportTuning(
          connectUploadFrame: initTuning.connectUploadFrame,
          xhttpUploadFrame: initTuning.xhttpUploadFrame,
          connectXmux: initTuning.connectXmux,
          xhttpXmux: initTuning.xhttpXmux,
          padMode: tuning.padMode,
          padScheme: tuning.padScheme,
          padSchemeCleared: tuning.padSchemeCleared,
          xhttpTlsPad: tuning.xhttpTlsPad,
        ),
      );
    case KeySection.keepalive:
      host.change(
        keepaliveIntervalSecs: init.keepaliveIntervalSecs,
        keepaliveSignal: init.keepaliveSignal,
        sessionLifetimeSecs: init.sessionLifetimeSecs,
      );
    case KeySection.rotation:
      host.change(
        rotationEnabled: init.rotationEnabled,
        rotationAddresses: [...init.rotationAddresses],
        rotationMinSecs: init.rotationMinSecs,
        rotationMaxSecs: init.rotationMaxSecs,
      );
    case KeySection.dns:
      host.change(
        dnsServers: [...init.dnsServers],
        enableIpv6: init.ipv6,
      );
    case KeySection.headers:
      break;
    case KeySection.p2p:
      host.change(p2p: ValueData(init.p2p));
  }
}

bool _searchLocalesReady = false;

void _ensureSearchLocales() {
  if (_searchLocalesReady) return;
  _searchLocalesReady = true;
  initializeMessages('ru');
  initializeMessages('en');
}

/// Searches every key row by Russian and English label, section title, and keywords.
List<KeyRow> searchKeyRows(String query, AppLocalizations ln) {
  final tokens = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList(growable: false);
  if (tokens.isEmpty) return const [];

  _ensureSearchLocales();
  final probe = AppLocalizations();

  return allKeyRows.where((row) {
    final ruLabel = Intl.withLocale('ru', () => row.label(probe));
    final enLabel = Intl.withLocale('en', () => row.label(probe));
    final ruSection = row.section == null ? '' : Intl.withLocale('ru', () => sectionTitle(probe, row.section!));
    final enSection = row.section == null ? '' : Intl.withLocale('en', () => sectionTitle(probe, row.section!));
    final haystack = '$ruLabel $enLabel $ruSection $enSection ${row.keywords}'.toLowerCase();

    return tokens.every(haystack.contains);
  }).toList(growable: false);
}

/// Finds the first page that has a server-side validation error so a failed save
/// can guide the user there.
KeySection? firstErrorSection(AppLocalizations ln, KeyView view, List<PresentationField> fieldErrors) =>
    KeySection.values.firstWhereOrNull((s) => sectionHasError(s, ln, view, fieldErrors));
