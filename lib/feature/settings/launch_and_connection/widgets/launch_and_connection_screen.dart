import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:trusttunnel/common/assets/asset_icons.dart';
import 'package:trusttunnel/common/assets/assets_images.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/data/domain/post_quantum_preferences.dart';
import 'package:trusttunnel/feature/app/controller/window_close_preferences.dart';
import 'package:trusttunnel/feature/server/servers/domain/server_connection_actions.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope_aspect.dart';
import 'package:trusttunnel/feature/settings/launch_and_connection/controller/mtu_controller.dart';
import 'package:trusttunnel/feature/settings/launch_and_connection/widgets/scope/launch_and_connection_scope.dart';
import 'package:trusttunnel/feature/settings/launch_and_connection/widgets/scope/launch_and_connection_scope_controller.dart';
import 'package:trusttunnel/feature/settings/ru_services/widgets/ru_services_rules_screen.dart';
import 'package:trusttunnel/feature/vpn/domain/daily_bypass_preferences.dart';
import 'package:trusttunnel/feature/vpn/widgets/auto_failover_scope.dart';
import 'package:trusttunnel/widgets/common/custom_switch_tile.dart';
import 'package:trusttunnel/widgets/custom_app_bar.dart';
import 'package:trusttunnel/widgets/custom_icon.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';
import 'package:trusttunnel/widgets/scaffold_wrapper.dart';
import 'package:trusttunnel/widgets/y2k/marsik_image.dart';

class LaunchAndConnectionScreen extends StatefulWidget {
  const LaunchAndConnectionScreen({super.key});

  @override
  State<LaunchAndConnectionScreen> createState() => _LaunchAndConnectionScreenState();
}

class _LaunchAndConnectionScreenState extends State<LaunchAndConnectionScreen> {
  late LaunchAndConnectionScopeController _controller;
  late bool _isLaunchAtLoginEnabled;
  late bool _isLaunchAtLoginLoading;
  late bool _isOpenMainWindowOnLoginEnabled;
  late bool _isOpenMainWindowOnLoginLoading;
  late bool _isAutoConnectOnLaunchEnabled;
  late bool _isAutoConnectOnLaunchLoading;
  late bool _isKillSwitchEnabled;
  late bool _isKillSwitchLoading;
  late bool _isServersListEmpty;
  bool _isChainSelected = false;
  bool _isRuServicesBypassEnabled = true;
  bool _isConnectionNotificationsEnabled = true;
  late bool _isAutoFailoverEnabled = AutoFailoverPreferences.enabled(context.dependencyFactory.sharedPreferences);
  late bool _isPostQuantumEnabled = PostQuantumPreferences.enabled(context.dependencyFactory.sharedPreferences);
  Timer? _bypassExpiry;
  late final TextEditingController _mtuTextController;
  final FocusNode _mtuFocusNode = FocusNode();
  int? _mtuBeforeEdit;
  late final TextEditingController _testTimeoutTextController;

  @override
  void initState() {
    super.initState();
    _scheduleBypassExpiry();
    final initialMtu = LaunchAndConnectionScope.controllerOf(context, listen: false).mtuValue;
    _mtuTextController = TextEditingController(text: initialMtu.toString());
    _mtuFocusNode.addListener(_onMtuFocusChanged);

    _testTimeoutTextController = TextEditingController();
    context.repositoryFactory.serverTestTimeoutRepository.getValueSeconds().then((value) {
      if (mounted) {
        _testTimeoutTextController.text = value.toString();
      }
    });

    context.repositoryFactory.ruServicesSettingsRepository.isEnabled().then((value) {
      if (mounted) {
        setState(() => _isRuServicesBypassEnabled = value);
      }
    });

    context.repositoryFactory.connectionNotificationsSettingsRepository.isEnabled().then((value) {
      if (mounted) {
        setState(() => _isConnectionNotificationsEnabled = value);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller = LaunchAndConnectionScope.controllerOf(context);
    _isLaunchAtLoginEnabled = _controller.isLaunchAtLoginEnabled;
    _isLaunchAtLoginLoading = _controller.isLaunchAtLoginLoading;
    _isOpenMainWindowOnLoginEnabled = _controller.isOpenMainWindowOnLoginEnabled;
    _isOpenMainWindowOnLoginLoading = _controller.isOpenMainWindowOnLoginLoading;
    _isAutoConnectOnLaunchEnabled = _controller.isAutoConnectOnLaunchEnabled;
    _isAutoConnectOnLaunchLoading = _controller.isAutoConnectOnLaunchLoading;
    _isKillSwitchEnabled = _controller.isKillSwitchEnabled;
    _isKillSwitchLoading = _controller.isKillSwitchLoading;
    // The saved value arrives after initState; never overwrite what is being typed.
    final savedMtu = _controller.mtuValue.toString();
    if (!_controller.isMtuLoading && !_mtuFocusNode.hasFocus && _mtuTextController.text != savedMtu) {
      _mtuTextController.text = savedMtu;
    }
    _isServersListEmpty = ServersScope.controllerOf(
      context,
      aspect: ServersScopeAspect.servers,
    ).servers.isEmpty;
    _isChainSelected = ServersScope.controllerOf(
      context,
      aspect: ServersScopeAspect.selectedServer,
    ).selectedChain != null;
  }

  @override
  void dispose() {
    _bypassExpiry?.cancel();
    _mtuFocusNode.dispose();
    _mtuTextController.dispose();
    _testTimeoutTextController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaffoldWrapper(
    child: Scaffold(
      appBar: CustomAppBar(
        title: context.ln.launchAndConnection,
        centerTitle: true,
        leadingIconType: AppBarLeadingIconType.back,
        actions: [
          const Padding(
            padding: EdgeInsets.only(right: 16),
            child: MarsikImage(AssetImages.catShield, height: 36),
          ),
        ],
      ),
      body: ListView(
        children: [
          if (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux)
            ListTile(
              title: Text(context.ln.onWindowClose),
              trailing: DropdownButton<WindowCloseAction>(
                value: WindowClosePreferences.read(context.dependencyFactory.sharedPreferences),
                items: [
                  DropdownMenuItem(value: WindowCloseAction.ask, child: Text(context.ln.closeAsk)),
                  DropdownMenuItem(value: WindowCloseAction.tray, child: Text(context.ln.minimizeToTray)),
                  DropdownMenuItem(value: WindowCloseAction.exit, child: Text(context.ln.quit)),
                ],
                onChanged: (value) async {
                  if (value == null) return;
                  await WindowClosePreferences.write(context.dependencyFactory.sharedPreferences, value);
                  if (mounted) setState(() {});
                },
              ),
            ),
          if (defaultTargetPlatform == TargetPlatform.macOS) ...[
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                context.ln.launch,
                style: context.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            CustomSwitchTile(
              title: context.ln.launchAppAtSystemLogin,
              value: _isLaunchAtLoginEnabled,
              onChanged: _isLaunchAtLoginLoading ? null : _setLaunchAtSystemLogin,
            ),
            CustomSwitchTile(
              title: context.ln.openHomeScreenAutomatically,
              value: _isOpenMainWindowOnLoginEnabled,
              onChanged: _isLaunchAtLoginEnabled && !_isOpenMainWindowOnLoginLoading
                  ? _setOpenHomeScreenAutomatically
                  : null,
            ),
            const Divider(),
          ],
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              context.ln.connection,
              style: context.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          CustomSwitchTile(
            title: context.ln.autoConnectOnAppLaunch,
            subtitle: _isAutoConnectOnLaunchEnabled && _isServersListEmpty
                ? context.ln.autoConnectNoServersAdded
                : null,
            subtitleColor: context.colors.orange1,
            value: _isAutoConnectOnLaunchEnabled,
            onChanged: _isAutoConnectOnLaunchLoading ? null : _setAutoConnectOnAppLaunch,
          ),
          CustomSwitchTile(
            key: const ValueKey('settings-killswitch-tile'),
            title: context.ln.killSwitch,
            subtitle: _isChainSelected ? context.ln.chainKillSwitchSettingsNote : context.ln.killSwitchDescription,
            value: _isChainSelected || _isKillSwitchEnabled,
            onChanged: (_isKillSwitchLoading || _isChainSelected) ? null : _setKillSwitchEnabled,
          ),
          CustomSwitchTile(
            title: context.ln.automaticBypass,
            subtitle: DailyBypassPreferences.enabled(context.dependencyFactory.sharedPreferences)
                ? context.ln.automaticBypassUntilMidnight
                : context.ln.automaticBypassDescription,
            value: DailyBypassPreferences.enabled(context.dependencyFactory.sharedPreferences),
            onChanged: (value) async {
              await DailyBypassPreferences.setEnabled(context.dependencyFactory.sharedPreferences, value);
              if (mounted) {
                setState(() {});
                _scheduleBypassExpiry();
              }
            },
          ),
          CustomSwitchTile(
            title: context.ln.automaticBypassPersonal,
            subtitle: context.ln.automaticBypassPersonalDescription,
            value: DailyBypassPreferences.personalEnabled(context.dependencyFactory.sharedPreferences),
            onChanged: (value) async {
              await DailyBypassPreferences.setPersonalEnabled(context.dependencyFactory.sharedPreferences, value);
              if (mounted) setState(() {});
            },
          ),
          CustomSwitchTile(
            title: context.ln.autoFailover,
            subtitle: context.ln.autoFailoverDescription,
            value: _isAutoFailoverEnabled,
            onChanged: _setAutoFailoverEnabled,
          ),
          CustomSwitchTile(
            title: context.ln.ruServicesBypass,
            subtitle: context.ln.ruServicesBypassDescription,
            value: _isRuServicesBypassEnabled,
            onChanged: _setRuServicesBypassEnabled,
            action: IconButton(
              icon: CustomIcon(
                icon: AssetIcons.modeEdit,
                size: 24,
                color: context.colors.neutralDark,
              ),
              tooltip: context.ln.edit,
              onPressed: () => _pushRuServicesRulesScreen(context),
            ),
          ),
          CustomSwitchTile(
            title: context.ln.connectionNotifications,
            subtitle: context.ln.connectionNotificationsDescription,
            value: _isConnectionNotificationsEnabled,
            onChanged: _setConnectionNotificationsEnabled,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: CustomTextField(
              controller: _mtuTextController,
              focusNode: _mtuFocusNode,
              label: context.ln.mtuLabel,
              helper: context.ln.mtuHelper(mtuMinValue, mtuMaxValue),
              hint: '1500',
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              onChanged: _onMtuChanged,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: CustomTextField(
              controller: _testTimeoutTextController,
              label: context.ln.testTimeoutLabel,
              helper: context.ln.testTimeoutHelper,
              hint: '5',
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(2),
              ],
              onChanged: _onTestTimeoutChanged,
            ),
          ),
          const Divider(),
          ExpansionTile(
            title: Text(
              context.ln.serverSectionExpert,
              style: context.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            children: [
              CustomSwitchTile(
                title: context.ln.postQuantumTls,
                subtitle: context.ln.postQuantumTlsDescription,
                value: _isPostQuantumEnabled,
                onChanged: _setPostQuantumEnabled,
              ),
            ],
          ),
        ],
      ),
    ),
  );

  void _scheduleBypassExpiry() {
    _bypassExpiry?.cancel();
    final now = DateTime.now();
    _bypassExpiry = Timer(DailyBypassPreferences.midnightAfter(now).difference(now), () {
      if (mounted) {
        setState(() {});
        _scheduleBypassExpiry();
      }
    });
  }

  void _setLaunchAtSystemLogin(bool value) => _controller.setLaunchAtLoginEnabled(value);

  void _setOpenHomeScreenAutomatically(bool value) => _controller.setOpenMainWindowOnLoginEnabled(value);

  void _setAutoConnectOnAppLaunch(bool value) => _controller.setAutoConnectOnLaunchEnabled(value);

  void _setKillSwitchEnabled(bool value) => _controller.setKillSwitchEnabled(value);

  Future<void> _setRuServicesBypassEnabled(bool value) async {
    setState(() => _isRuServicesBypassEnabled = value);

    final repository = context.repositoryFactory.ruServicesSettingsRepository;
    if (value) {
      await repository.enable();
    } else {
      await repository.disable();
    }
    if (mounted && ServerConnectionActions.reconnectIfActive(context)) {
      context.showInfoSnackBar(message: context.ln.settingsAppliedReconnecting);
    }
  }

  void _pushRuServicesRulesScreen(BuildContext context) => context.push(
    const RuServicesRulesScreen(),
  );

  void _setConnectionNotificationsEnabled(bool value) {
    setState(() => _isConnectionNotificationsEnabled = value);

    final repository = context.repositoryFactory.connectionNotificationsSettingsRepository;
    if (value) {
      repository.enable();
    } else {
      repository.disable();
    }
  }

  int? _parseMtu(String value) {
    final mtu = int.tryParse(value);

    return mtu == null || mtu < mtuMinValue || mtu > mtuMaxValue ? null : mtu;
  }

  void _onMtuChanged(String value) {
    final mtu = _parseMtu(value);

    if (mtu != null) {
      _controller.setMtuValue(mtu);
    }
  }

  void _onMtuFocusChanged() {
    if (_mtuFocusNode.hasFocus) {
      _mtuBeforeEdit ??= _controller.mtuValue;
    } else {
      _finishMtuEdit();
    }
  }

  /// The engine reads the MTU only at start, so a finished edit reconnects.
  void _finishMtuEdit() {
    final before = _mtuBeforeEdit;
    if (before == null || !mounted) {
      return;
    }
    _mtuBeforeEdit = null;

    final mtu = _parseMtu(_mtuTextController.text);
    if (mtu == null) {
      // "9000" passes through a valid "900", which is already saved by now.
      _controller.setMtuValue(before);
      _mtuTextController.text = before.toString();

      return;
    }

    if (mtu != before && ServerConnectionActions.reconnectIfActive(context)) {
      context.showInfoSnackBar(message: context.ln.settingsAppliedReconnecting);
    }
  }

  void _onTestTimeoutChanged(String value) {
    final seconds = int.tryParse(value);

    if (seconds == null || seconds < 1 || seconds > 30) {
      return;
    }

    context.repositoryFactory.serverTestTimeoutRepository.setValueSeconds(seconds);
  }

  Future<void> _setAutoFailoverEnabled(bool value) async {
    setState(() => _isAutoFailoverEnabled = value);
    await AutoFailoverPreferences.setEnabled(context.dependencyFactory.sharedPreferences, value);
  }

  Future<void> _setPostQuantumEnabled(bool value) async {
    setState(() => _isPostQuantumEnabled = value);
    await PostQuantumPreferences.setEnabled(context.dependencyFactory.sharedPreferences, value);
    if (mounted && ServerConnectionActions.reconnectIfActive(context)) {
      context.showInfoSnackBar(message: context.ln.settingsAppliedReconnecting);
    }
  }
}
