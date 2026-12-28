import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/utils/routing_profile_utils.dart';
import 'package:trusttunnel/data/model/certificate.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/server_p2p_data.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/feature/server/servers/widget/import_link_dialog.dart';
import 'package:trusttunnel/feature/server/servers/widget/qr_scan_screen.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope.dart';
import 'package:trusttunnel/widgets/custom_app_bar.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';
import 'package:trusttunnel/widgets/scaffold_wrapper.dart';
import 'package:vpn_plugin/domain/cattail_settings.dart';
import 'package:vpn_plugin/models/p2p_settings.dart';

/// «Добавить дом» (P2P home exit): QR / link first, manual fields collapsed.
///
/// Follows `ui-16-design.md` (section Г). Pops with `true` when saved.
class AddHomeScreen extends StatefulWidget {
  const AddHomeScreen({super.key});

  @override
  State<AddHomeScreen> createState() => _AddHomeScreenState();
}

class _AddHomeScreenState extends State<AddHomeScreen> {
  final _nameController = TextEditingController();
  final _keyController = TextEditingController();
  final _domainController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _serviceInputController = TextEditingController();
  final _knownInputController = TextEditingController();

  final List<String> _services = [];
  final List<String> _known = [];
  Certificate? _certificate;
  bool _mask = true;
  bool _manualExpanded = false;
  bool _obscureKey = true;
  bool _obscurePassword = true;
  bool _saving = false;
  bool _seededDefaultName = false;
  String? _formError;

  static bool get _isDesktop =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.linux || defaultTargetPlatform == TargetPlatform.windows);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_seededDefaultName) {
      _seededDefaultName = true;
      _nameController.text = context.ln.homeDefaultName;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _keyController.dispose();
    _domainController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _serviceInputController.dispose();
    _knownInputController.dispose();
    super.dispose();
  }

  Future<void> _scanQr() async {
    final scanned = await context.push<Object>(
      QrScanScreen(repository: context.repositoryFactory.deepLinkRepository),
    );
    if (!mounted || scanned == null) return;
    _applyImported(scanned);
  }

  Future<void> _pasteLink() async {
    final imported = await showDialog<Object>(
      context: context,
      builder: (_) => ImportLinkDialog(repository: context.repositoryFactory.deepLinkRepository),
    );
    if (!mounted || imported == null) return;
    _applyImported(imported);
  }

  void _applyImported(Object imported) {
    if (imported is! ServerData || !imported.isP2p) {
      context.showInfoSnackBar(message: context.ln.homeLinkNotHomeError);
      return;
    }
    final p2p = imported.p2p!;
    setState(() {
      _nameController.text = imported.name.isNotEmpty ? imported.name : context.ln.homeDefaultName;
      _keyController.text = p2p.key;
      _domainController.text = imported.domain;
      _usernameController.text = imported.username;
      _passwordController.text = imported.password;
      _services
        ..clear()
        ..addAll(p2p.services);
      _known
        ..clear()
        ..addAll(p2p.known);
      _mask = p2p.mask;
      _certificate = imported.certificate;
      _manualExpanded = true;
      _formError = null;
    });
  }

  void _addService() {
    final normalized = P2pSettings.normalizeAddress(_serviceInputController.text);
    if (normalized == null) {
      setState(() => _formError = context.ln.homeValidationAddressFormat);
      return;
    }
    if (_services.length >= ServerP2pData.maxServices || _services.contains(normalized)) return;
    setState(() {
      _services.add(normalized);
      _serviceInputController.clear();
      _formError = null;
    });
  }

  void _addKnown() {
    final normalized = P2pSettings.normalizeAddress(_knownInputController.text);
    if (normalized == null) {
      setState(() => _formError = context.ln.homeValidationAddressFormat);
      return;
    }
    if (_known.length >= ServerP2pData.maxManualKnown || _known.contains(normalized)) return;
    setState(() {
      _known.add(normalized);
      _knownInputController.clear();
      _formError = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final ln = context.ln;
    final key = _keyController.text.trim();
    final domain = _domainController.text.trim();
    final username = _usernameController.text.trim();
    final password = _passwordController.text.trim();
    final name = _nameController.text.trim().isEmpty ? ln.homeDefaultName : _nameController.text.trim();

    // Commit any typed but un-submitted service/known input before validating.
    if (_serviceInputController.text.trim().isNotEmpty) {
      final norm = P2pSettings.normalizeAddress(_serviceInputController.text);
      if (norm == null) {
        setState(() => _formError = ln.homeValidationAddressFormat);
        return;
      }
      if (!_services.contains(norm) && _services.length < ServerP2pData.maxServices) {
        _services.add(norm);
        _serviceInputController.clear();
      }
    }
    if (_knownInputController.text.trim().isNotEmpty) {
      final norm = P2pSettings.normalizeAddress(_knownInputController.text);
      if (norm == null) {
        setState(() => _formError = ln.homeValidationAddressFormat);
        return;
      }
      if (!_known.contains(norm) && _known.length < ServerP2pData.maxManualKnown) {
        _known.add(norm);
        _knownInputController.clear();
      }
    }

    if (!CattailSettings.isValidKey(key)) {
      setState(() {
        _manualExpanded = true;
        _formError = ln.homeValidationKeyInvalid;
      });
      return;
    }
    if (_services.isEmpty && _known.isEmpty) {
      setState(() {
        _manualExpanded = true;
        _formError = ln.homeValidationServicesOrKnown;
      });
      return;
    }
    if (domain.isEmpty || username.isEmpty || password.isEmpty) {
      setState(() {
        _manualExpanded = true;
        _formError = ln.pleaseFillField;
      });
      return;
    }

    setState(() {
      _saving = true;
      _formError = null;
    });

    try {
      final serverData = ServerData(
        name: name,
        ipAddress: '',
        domain: domain,
        username: username,
        password: password,
        vpnProtocol: VpnProtocol.quic,
        dnsServers: const [],
        routingProfileId: RoutingProfileUtils.defaultRoutingProfileId,
        ipv6: true,
        certificate: _certificate,
        p2p: ServerP2pData(
          key: key,
          services: List<String>.unmodifiable(_services),
          mask: _mask,
          known: List<String>.unmodifiable(_known),
        ),
      );

      await context.repositoryFactory.serverRepository.addNewServer(request: serverData);
      if (!mounted) return;
      ServersScope.controllerOf(context, listen: false).fetchServers();
      context.showInfoSnackBar(message: ln.homeSavedSnackbar);
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ln = context.ln;
    final colors = context.colors;
    final theme = Theme.of(context);

    return ScaffoldWrapper(
      child: Scaffold(
        appBar: CustomAppBar(
          title: ln.homeAddTitle,
          leadingIconType: AppBarLeadingIconType.back,
          centerTitle: true,
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (!_isDesktop) ...[
                    FilledButton.icon(
                      key: const ValueKey('home-scan-qr-button'),
                      onPressed: _scanQr,
                      icon: const Icon(Icons.qr_code_scanner),
                      label: Text(ln.homeScanQrButton),
                    ),
                    const SizedBox(height: 10),
                  ],
                  OutlinedButton.icon(
                    key: const ValueKey('home-paste-link-button'),
                    onPressed: _pasteLink,
                    icon: const Icon(Icons.link_rounded),
                    label: Text(ln.homePasteLinkButton),
                  ),
                  const SizedBox(height: 16),
                  const Divider(),
                  ExpansionTile(
                    key: const ValueKey('home-manual-expansion'),
                    initiallyExpanded: _manualExpanded,
                    onExpansionChanged: (expanded) => setState(() => _manualExpanded = expanded),
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(top: 8, bottom: 8),
                    title: Text(ln.homeManualExpand, style: theme.textTheme.titleSmall),
                    children: [
                      CustomTextField(
                        key: const ValueKey('home-name-field'),
                        controller: _nameController,
                        label: ln.serverName,
                      ),
                      const SizedBox(height: 12),
                      CustomTextField.customSuffixIcon(
                        key: const ValueKey('home-key-field'),
                        controller: _keyController,
                        label: ln.homeKeyLabel,
                        obscureText: _obscureKey,
                        suffixIcon: IconButton(
                          icon: Icon(_obscureKey ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                          onPressed: () => setState(() => _obscureKey = !_obscureKey),
                        ),
                      ),
                      const SizedBox(height: 12),
                      CustomTextField(
                        key: const ValueKey('home-domain-field'),
                        controller: _domainController,
                        label: ln.homeCertNameLabel,
                        hint: 'home.example.org',
                        keyboardType: TextInputType.url,
                      ),
                      const SizedBox(height: 12),
                      CustomTextField(
                        key: const ValueKey('home-username-field'),
                        controller: _usernameController,
                        label: ln.username,
                      ),
                      const SizedBox(height: 12),
                      CustomTextField.customSuffixIcon(
                        key: const ValueKey('home-password-field'),
                        controller: _passwordController,
                        label: ln.password,
                        obscureText: _obscurePassword,
                        suffixIcon: IconButton(
                          icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(ln.homeServicesLabel, style: theme.textTheme.titleSmall),
                          Text(
                            ln.homeServicesCount(_services.length, ServerP2pData.maxServices),
                            style: theme.textTheme.bodySmall?.copyWith(color: colors.neutralDark),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      for (final (i, addr) in _services.indexed)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(addr),
                          trailing: IconButton(
                            icon: Icon(Icons.close_rounded, size: 20, color: colors.neutralDark),
                            onPressed: () => setState(() => _services.removeAt(i)),
                          ),
                        ),
                      if (_services.length < ServerP2pData.maxServices)
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: CustomTextField(
                                key: const ValueKey('home-service-input'),
                                controller: _serviceInputController,
                                label: ln.homeServiceNumber(_services.length + 1),
                                hint: '192.0.2.1:3000',
                              ),
                            ),
                            IconButton(
                              key: const ValueKey('home-service-add'),
                              icon: Icon(Icons.add_rounded, color: colors.accent),
                              onPressed: _addService,
                            ),
                          ],
                        ),
                      const SizedBox(height: 16),
                      Text(ln.homeKnownAddPrompt, style: theme.textTheme.titleSmall),
                      const SizedBox(height: 4),
                      Text(
                        ln.homeKnownAddressHint,
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.neutralDark),
                      ),
                      const SizedBox(height: 8),
                      for (final (i, addr) in _known.indexed)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(addr),
                          trailing: IconButton(
                            icon: Icon(Icons.close_rounded, size: 20, color: colors.neutralDark),
                            onPressed: () => setState(() => _known.removeAt(i)),
                          ),
                        ),
                      if (_known.length < ServerP2pData.maxManualKnown)
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: CustomTextField(
                                key: const ValueKey('home-known-input'),
                                controller: _knownInputController,
                                label: ln.homeKnownAddressLabel,
                                hint: '198.51.100.7:443',
                              ),
                            ),
                            IconButton(
                              key: const ValueKey('home-known-add'),
                              icon: Icon(Icons.add_rounded, color: colors.accent),
                              onPressed: _addKnown,
                            ),
                          ],
                        ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        key: const ValueKey('home-mask-switch'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(ln.homeMaskLabel),
                        subtitle: Text(
                          ln.homeMaskHint,
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.neutralDark),
                        ),
                        value: _mask,
                        onChanged: (value) => setState(() => _mask = value),
                      ),
                    ],
                  ),
                  if (_formError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _formError!,
                      key: const ValueKey('home-form-error'),
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  key: const ValueKey('home-save-button'),
                  onPressed: _saving ? null : _save,
                  child: Text(ln.homeSaveButton),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
