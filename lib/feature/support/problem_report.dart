import 'dart:io';

import 'package:adg_share/adg_share.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/utils/address_cut.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope.dart';
import 'package:trusttunnel/feature/settings/app_logging/widgets/scope/app_logging_scope.dart';
import 'package:trusttunnel/feature/settings/app_logging/widgets/scope/app_logging_scope_controller.dart';
import 'package:trusttunnel/feature/support/desktop_report.dart';
import 'package:trusttunnel/feature/support/detailed_log.dart';
import 'package:trusttunnel/feature/support/windows_environment_check.dart';
import 'package:trusttunnel/feature/vpn/domain/anti_dpi_auto.dart';
import 'package:trusttunnel/feature/vpn/domain/connection_doctor.dart';
import 'package:trusttunnel/feature/vpn/domain/net_diagnostics.dart';
import 'package:trusttunnel/feature/vpn/domain/network_fingerprint.dart';
import 'package:trusttunnel/feature/vpn/domain/network_name.dart';
import 'package:trusttunnel/feature/vpn/widgets/vpn_scope.dart';
import 'package:trusttunnel/widgets/custom_alert_dialog.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';
import 'package:vpn_plugin/vpn_plugin.dart';

/// "Report a problem": what an admin needs to understand why the VPN
/// doesn't work for someone - phone, Android, operator, network, app and
/// engine versions, the settings that change routing, the server (name and
/// address only) and the tail of the engine log - as text plus a .txt file
/// through the share sheet. Nothing is sent anywhere by the app itself (no
/// secrets in the code, works in any build); the person picks the chat.
///
/// Logins, passwords, age keys, tt:// links, subscription tokens and every IP
/// address are cut out ([sanitize]); the person sees the summary before
/// sharing.
abstract final class ProblemReport {
  static const _channel = MethodChannel('cattunnel/apps');
  static const _logLines = 300;

  /// With the detailed log on there is more to look at: the lines about the
  /// attempts are there, so the tail is longer.
  static const _detailedLogLines = 2000;

  /// Builds the report, shows the summary and opens the share sheet.
  /// [diagnosis]: Marsik's verdict, when opened from his dialog.
  static Future<void> share(BuildContext context, {String? diagnosis}) async {
    final preferences = context.dependencyFactory.sharedPreferences;
    final logging = AppLoggingScope.controllerOf(context, listen: false);

    final report = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _ReportDialog(
        diagnosis: diagnosis,
        preferences: preferences,
        logging: logging,
      ),
    );
    if (report == null || !context.mounted) {
      return;
    }

    if (Platform.isWindows || Platform.isLinux) {
      try {
        final path = await DesktopReport().save(report);
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 20),
            content: Text(context.ln.reportDesktopSaved(path)),
            action: SnackBarAction(
              label: context.ln.reportOpenFolder,
              onPressed: () async {
                try {
                  await DesktopReport.openFolder(path);
                } on Object {
                  if (context.mounted) _showError(context);
                }
              },
            ),
          ),
        );
      } on Object {
        if (context.mounted) _showError(context);
      }
      return;
    }

    final stamp = DateTime.now().toIso8601String().substring(0, 19).replaceAll(':', '-');
    final temp = await getTemporaryDirectory();
    // Earlier reports stay in the cache otherwise (the share target may
    // still be reading the newest one, so only the old ones go).
    await for (final old in temp.list()) {
      if (old is File && old.uri.pathSegments.last.startsWith('cattunnel-report-')) {
        await old.delete().catchError((_) => old);
      }
    }
    final file = File('${temp.path}/cattunnel-report-$stamp.txt');
    await file.writeAsString(report);
    if (!context.mounted) return;
    await const AdgShare().share(
      ShareRequest(
        content: [
          ShareText(report),
          ShareFile(path: file.path, mimeType: 'text/plain'),
        ],
        subject: context.ln.reportTitle,
        chooserTitle: context.ln.share,
      ),
    );
  }

  static void _showError(BuildContext context) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(context.ln.reportExportFailed)),
  );

  static Future<(String, String)> _build(
    BuildContext context, {
    String? diagnosis,
    bool detailed = false,
  }) async {
    final repositories = context.repositoryFactory;
    final dependencies = context.dependencyFactory;
    // The localization is taken before the first await: the context must
    // not be used across an async gap.
    final ln = context.ln;
    final vpnState = VpnScope.vpnControllerOf(context, listen: false).state;
    final selected = ServersScope.controllerOf(context, listen: false).selectedServer;
    final server = selected?.serverData;

    final package = await PackageInfo.fromPlatform();
    final device = await _deviceInfo();
    final ruEnabled = await _orNull(repositories.ruServicesSettingsRepository.isEnabled);
    final ruLists = await _orNull(dependencies.ruListsService.load);
    final splitMode = await _orNull(repositories.appSplitSettingsRepository.getMode);
    final splitApps = splitMode == null
        ? null
        : await _orNull(() => repositories.appSplitSettingsRepository.getApps(splitMode));
    final splitAuto = await _orNull(repositories.appSplitSettingsRepository.getAutoRuCn);
    final killSwitch = await _orNull(repositories.killSwitchSettingsRepository.isEnabled);
    final mtu = await _orNull(repositories.mtuSettingsRepository.getValue);
    final engineVersion = await _orNull(() => rootBundle.loadString('ENGINE_VERSION'));

    // What the engine saw in the last session to this server: the cut, the
    // freeze or the silence. The admin asks about it first, and the report
    // used to say nothing.
    final verdict = selected == null ? null : NetDiagnostics.recent(selected.id, within: NetDiagnostics.freshWindow);

    // The network the person is on, by the name they gave it. The gateway
    // and the DNS servers stay on the phone: only the name goes into the
    // report.
    final fingerprint = await NetworkFingerprints.current(kind: await AntiDpiAuto.networkKind());
    final network = networkName(ln, dependencies.sharedPreferences, fingerprint);

    String? d(String key) => device[key]?.toString();
    final android = defaultTargetPlatform == TargetPlatform.android;
    final adapters = android ? null : await _orNull(_adapterNames);
    final windowsEnv = Platform.isWindows ? await WindowsEnvironmentCheck.run() : const <String>[];
    final now = DateTime.now();
    final lines = <String>[
      'CatTunnel ${package.version} (${package.buildNumber})${engineVersion == null ? '' : ', engine ${engineVersion.trim()}'}',
      if (android) ...[
        '${d('manufacturer') ?? '?'} ${d('model') ?? ''} (${d('device') ?? '?'}), Android ${d('android') ?? '?'} / API ${d('sdk') ?? '?'}',
        if (d('firmware') != null) 'Firmware: ${d('firmware')}, patch ${d('securityPatch') ?? '?'}, ${d('abi') ?? '?'}',
        // Without a SIM the line was "SIM (for reference): - , cellular operator now: - (-)".
        if (_has(d('simOperator')) || _has(d('operator')))
          'SIM (for reference): ${_or(d('simOperator'))} ${d('simCountry') ?? ''}, cellular operator now: '
              '${_or(d('operator'))} (${_or(d('operatorCode'))})${device['roaming'] == true ? ', ROAMING' : ''}'
        else
          'SIM: none',
        'Network: ${d('network') ?? '?'}, private DNS: ${d('privateDns') ?? '?'}'
            '${device['powerSave'] == true ? ', power saving ON' : ''}'
            '${device['batteryUnrestricted'] == false ? ', battery restricted' : ''}',
      ] else ...[
        '${defaultTargetPlatform.name} ${Platform.operatingSystemVersion}, ${Platform.numberOfProcessors} CPU',
        // Names only (no addresses): another VPN or a virtual switch here
        // explains a lot of "doesn't connect".
        'Adapters: ${adapters == null || adapters.isEmpty ? '?' : adapters.join(', ')}',
        ...windowsEnv,
      ],
      'VPN: ${vpnState.name}${diagnosis == null ? '' : ', Marsik: $diagnosis'}',
      'Network name: $network',
      if (verdict != null) 'Engine verdict: ${_verdictText(verdict)}',
      if (server != null)
        'Server: ${server.name} - ${server.domain} / ${server.ipAddress}, ${server.vpnProtocol.name}'
            '${server.antiDpi ? ', anti-DPI ${switch (server.antiDpiMode) {
                    ServerData.antiDpiAuto => 'auto',
                    ServerData.antiDpiCustom => '"${server.antiDpiDesync}"',
                    final mode => mode,
                  }}' : ''}${server.tlsProfile.isNotEmpty ? ', TLS ${server.tlsProfile}' : ''}${server.ruExit ? ', RUSSIAN EXIT' : ''}${(server.customSni ?? '').isNotEmpty ? ', custom SNI' : ''}'
            '${server.ipv6 ? ', IPv6' : ''}${server.subscriptionName == null ? '' : ', subscription "${server.subscriptionName}"'}',
      'Russian services bypass: ${_onOff(ruEnabled)}'
          '${ruLists == null || ruLists.updatedAt == null ? '' : ', lists ${ruLists.networkCount} nets from ${_date(ruLists.updatedAt!)}'}',
      'App split: ${splitMode?.name ?? '?'}${splitApps == null ? '' : ' (${splitApps.length})'}, auto RU/CN: ${_onOff(splitAuto)}',
      'Kill switch: ${_onOff(killSwitch)}, MTU: ${mtu ?? '?'}',
      'Detailed log: ${detailed ? 'on' : 'off'}',
      'Time: ${now.toIso8601String().substring(0, 19)} ${now.timeZoneName}, ${Platform.localeName}',
    ];
    final summary = sanitize(lines.join('\n'));

    final logLines = detailed ? _detailedLogLines : _logLines;
    final log = await _engineLog(dependencies.vpnPlugin, logLines);
    final doctor = DoctorTrace.lines;
    final full =
        '$summary\n\n--- connection steps (this app session) ---\n'
        '${doctor.isEmpty ? '(none)' : sanitize(doctor.join('\n'))}\n\n'
        '--- engine log since the app started, at most $logLines lines'
        '${detailed ? '' : ' (quiet: the detailed log is off)'} ---\n${sanitize(log)}\n';

    return (summary, full);
  }

  /// The engine's verdict in a line an admin can read.
  static String _verdictText(NetDiagnostic verdict) {
    final parts = <String>[verdict.symptom];
    if (verdict.protocol.isNotEmpty) {
      parts.add(verdict.protocol);
    }
    if (verdict.isCut) {
      parts.add('cut after ${verdict.cutBytes} bytes');
    }
    if (verdict.totalBytes > 0) {
      parts.add('${verdict.totalBytes} bytes passed');
    }
    if (verdict.repeat > 1) {
      parts.add('${verdict.repeat} times in a row');
    }
    if (verdict.durationMs > 0) {
      parts.add('${verdict.durationMs} ms');
    }

    return parts.join(', ');
  }

  /// Up network adapters (not loopback), desktop only.
  static Future<List<String>> _adapterNames() async {
    final interfaces = await NetworkInterface.list();

    return interfaces.map((i) => i.name).toSet().toList();
  }

  static Future<Map<Object?, Object?>> _deviceInfo() async {
    if (defaultTargetPlatform != TargetPlatform.android) return const {};
    try {
      return await _channel.invokeMapMethod<Object?, Object?>('deviceInfo') ?? const {};
    } on Object {
      return const {};
    }
  }

  static Future<String> _engineLog(VpnPlugin vpnPlugin, int logLines) async {
    try {
      final all = await vpnPlugin.exportLogsFor(await vpnPlugin.fetchLogsPath());
      // The file keeps weeks of starts and stops; the report of 01.11 was 300
      // lines of October and 4 of the attempt it was about.
      final since = all.lastIndexWhere((r) => r.message.contains('Native logging initialized'));
      final records = since < 0 ? all : all.sublist(since);
      final tail = records.length > logLines ? records.sublist(records.length - logLines) : records;

      return tail.map((r) => '${r.dateTime.toIso8601String()} ${r.level.name} ${r.message}').join('\n');
    } on Object catch (e) {
      return '(no engine log: $e)';
    }
  }

  /// Cuts out what must never leave the phone.
  @visibleForTesting
  static String sanitize(String text) => AddressCut.cut(
    text
        .replaceAll(RegExp(r'AGE-SECRET-KEY-1[0-9A-Z]+'), 'AGE-SECRET-KEY-<cut>')
        .replaceAll(RegExp(r'tt://\S+'), 'tt://<cut>')
        .replaceAllMapped(
          RegExp(
            r'((?:proxy-)?authorization["\x27]?\s*[:=]\s*["\x27]?(?:bearer|basic)\s+)[^\s"\x27,}]+',
            caseSensitive: false,
          ),
          (m) => '${m[1]}<cut>',
        )
        .replaceAllMapped(
          RegExp(
            r'''((?:password|passwd|username|user|login|token|secret|key)["']?\s*[:=]\s*["']?)[^\s"',}]+''',
            caseSensitive: false,
          ),
          (m) => '${m[1]}<cut>',
        )
        .replaceAllMapped(
          RegExp(r'(https?://[^\s/]+)(/[^\s]*)'),
          (m) => '${m[1]}${m[2]!.length > 1 ? '/<path cut>' : ''}',
        ),
  );

  static Future<T?> _orNull<T>(Future<T> Function() read) async {
    try {
      return await read();
    } on Object {
      return null;
    }
  }

  static String _or(String? value) => value == null || value.isEmpty ? '-' : value;

  static bool _has(String? value) => value != null && value.trim().isNotEmpty && value.trim() != '-';

  static String _onOff(bool? value) => value == null ? '?' : (value ? 'on' : 'off');

  static String _date(DateTime t) => '${t.day.toString().padLeft(2, '0')}.${t.month.toString().padLeft(2, '0')}';
}

/// The report dialog: the summary, the switch for the detailed log and the
/// share button. The detailed log is switched on from here, so the person
/// can reproduce the problem and send the report without hunting for the
/// settings.
class _ReportDialog extends StatefulWidget {
  final String? diagnosis;
  final SharedPreferences preferences;
  final AppLoggingScopeController logging;

  const _ReportDialog({
    required this.diagnosis,
    required this.preferences,
    required this.logging,
  });

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  late Future<(String, String)> _report;
  late bool _detailed;

  @override
  void initState() {
    super.initState();
    _detailed = DetailedLog.isOn(widget.preferences);
    _report = _build();
  }

  Future<(String, String)> _build() => ProblemReport._build(
    context,
    diagnosis: widget.diagnosis,
    detailed: _detailed,
  );

  Future<void> _toggleDetailed(bool value) async {
    if (value) {
      await DetailedLog.enable(widget.preferences, widget.logging);
    } else {
      await DetailedLog.disable(widget.preferences, widget.logging);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _detailed = value;
      _report = _build();
    });
  }

  @override
  Widget build(BuildContext context) => CustomAlertDialog(
    title: context.ln.reportTitle,
    scrollable: true,
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.ln.reportDescription),
        const SizedBox(height: 12),
        FutureBuilder<(String, String)>(
          future: _report,
          builder: (context, snapshot) {
            if (snapshot.hasError) return Text(context.ln.reportExportFailed);
            final summary = snapshot.data?.$1;

            return summary == null
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : SelectableText(summary, style: const TextStyle(fontFamily: 'monospace', fontSize: 12));
          },
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          value: _detailed,
          title: Text(context.ln.reportDetailedLog),
          subtitle: Text(context.ln.reportDetailedLogDescription),
          contentPadding: EdgeInsets.zero,
          onChanged: _toggleDetailed,
        ),
      ],
    ),
    actionsBuilder: (_) => [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(context.ln.cancel)),
      TextButton(
        onPressed: () async {
          late (String, String) report;
          try {
            report = await _report;
          } on Object {
            if (context.mounted) ProblemReport._showError(context);
            return;
          }
          if (!context.mounted) {
            return;
          }
          Navigator.of(context).pop(report.$2);
        },
        child: Text(context.ln.share),
      ),
    ],
  );
}
