import 'package:flutter/material.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/data/repository/server_address_repository.dart';
import 'package:trusttunnel/feature/security/domain/security_settings.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope.dart';
import 'package:trusttunnel/feature/vpn/domain/connection_diagnostics.dart';
import 'package:trusttunnel/feature/vpn/domain/network_check.dart';
import 'package:trusttunnel/feature/vpn/widgets/connection_diagnosis_dialog.dart';
import 'package:trusttunnel/feature/vpn/widgets/vpn_scope.dart';
import 'package:trusttunnel/widgets/custom_app_bar.dart';
import 'package:trusttunnel/widgets/scaffold_wrapper.dart';

class NetworkCheckScreen extends StatefulWidget {
  const NetworkCheckScreen({super.key});
  @override
  State<NetworkCheckScreen> createState() => _NetworkCheckScreenState();
}

class _NetworkCheckScreenState extends State<NetworkCheckScreen> {
  NetworkCheck? _check;
  final _results = <NetworkCheckResult>[];
  bool _running = false;

  @override
  void dispose() {
    _check?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    final vpn = VpnScope.vpnControllerOf(context, listen: false);
    if (vpn.state != VpnState.disconnected) {
      context.showInfoSnackBar(message: context.ln.networkCheckStopVpn);
      return;
    }
    final servers = ServersScope.controllerOf(
      context,
      listen: false,
    ).servers.where((s) => s.serverData.subscriptionId != null || s.serverData.subscriptionName != null).toList();
    if (servers.isEmpty) {
      context.showInfoSnackBar(message: context.ln.networkCheckNoServers);
      return;
    }
    final preferences = context.dependencyFactory.sharedPreferences;
    final addresses = ServerAddressRepository(addresses: context.dependencyFactory.serverAddressDataSource);
    final diagnostics = ConnectionDiagnostics(
      subscriptionRepository: context.repositoryFactory.subscriptionRepository,
      serverRepository: context.repositoryFactory.serverRepository,
      trustUserCas: SecuritySettings(preferences).trustUserCas,
      preferences: preferences,
      lastAddress: addresses.lastAddress,
    );
    final check = NetworkCheck(
      diagnose: (server, {required ip}) =>
          diagnostics.run(server, otherServers: const [], onStep: (_, _) {}, ip: ip),
      lastAddress: addresses.lastAddress,
      saveAddress: addresses.saveAddress,
    );
    _check = check;
    setState(() {
      _running = true;
      _results.clear();
    });
    try {
      await check.run(
        servers,
        onResult: (result) {
          if (mounted) setState(() => _results.add(result));
        },
      );
    } on Object {
      if (mounted) context.showInfoSnackBar(message: context.ln.networkCheckFailed);
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  String _dnsText(DnsCheck dns) => switch (dns) {
    DnsCheck.match || DnsCheck.moved => context.ln.networkCheckDnsMatch,
    DnsCheck.different => context.ln.networkCheckDnsDifferent,
    DnsCheck.silent => context.ln.networkCheckDnsSilent,
    DnsCheck.lies => context.ln.networkCheckDnsLies,
    DnsCheck.unknown => context.ln.networkCheckDnsUnknown,
  };

  @override
  Widget build(BuildContext context) => ScaffoldWrapper(
    child: Scaffold(
      appBar: CustomAppBar(title: context.ln.networkCheckTitle),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(context.ln.networkCheckDescription),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _running ? () => _check?.cancel() : _start,
            child: Text(_running ? context.ln.cancel : context.ln.networkCheckTitle),
          ),
          if (_running) const LinearProgressIndicator(),
          for (final result in _results)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(result.server.serverData.name, style: Theme.of(context).textTheme.titleMedium),
                    if (result.frozen)
                      Text(context.ln.diagVerdictAddressFrozen)
                    else ...[
                      Text(_dnsText(result.dns)),
                      for (final port in result.tcp.entries)
                        Text(
                          'TCP ${port.key}: ${port.value ? context.ln.networkCheckReachable : context.ln.networkCheckUnreachable}',
                        ),
                      if (result.sharedWith case final shared?)
                        Text(context.ln.networkCheckSameAddress(shared.serverData.name)),
                      if (result.diagnosis != null)
                        TextButton(
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (dialogContext) => ConnectionDiagnosisDialog(
                              server: result.server,
                              otherServers: const [],
                              completedDiagnosis: result.diagnosis,
                              onOpenNetworks: () {
                                Navigator.of(dialogContext).pop();
                                if (mounted) Navigator.of(context).pop();
                              },
                            ),
                          ),
                          child: Text(context.ln.networkCheckDiagnosis),
                        ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
