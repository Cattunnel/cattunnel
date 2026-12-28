import 'dart:async';

import 'package:adguard_logger/adguard_logger.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/extensions/model_extensions.dart';
import 'package:trusttunnel/common/logging/extensions/vpn_logger_extension.dart';
import 'package:trusttunnel/common/utils/upstream_protocol_encoder.dart';
import 'package:trusttunnel/common/utils/validation_utils.dart';
import 'package:trusttunnel/common/utils/vpn_mode_encoder.dart';
import 'package:trusttunnel/data/datasources/app_split_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/kill_switch_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/mtu_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/native_sources/endpoint_ca_resolver.dart';
import 'package:trusttunnel/data/datasources/ru_services_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/vpn_datasource.dart';
import 'package:trusttunnel/data/domain/chain_config_builder.dart';
import 'package:trusttunnel/data/domain/post_quantum_preferences.dart';
import 'package:trusttunnel/data/domain/tls_profile_auto.dart';
import 'package:trusttunnel/data/domain/vpn_log_converter.dart';
import 'package:trusttunnel/data/model/routing_mode.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/vpn_configuration_log_level.dart';
import 'package:trusttunnel/data/model/vpn_log.dart';
import 'package:trusttunnel/data/model/vpn_logging_payload.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/data/ru_lists/ru_lists_service.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/configuration_log_level.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';
import 'package:vpn_plugin/models/query_log_row.dart';
import 'package:vpn_plugin/models/socks.dart';
import 'package:vpn_plugin/models/tun.dart';
import 'package:vpn_plugin/models/vpn_mode.dart';
import 'package:vpn_plugin/platform_api.g.dart' as p;
import 'package:vpn_plugin/vpn_plugin.dart';

typedef AutoBypassAppsSnapshot = ({Set<String> ru, Set<String> other});
typedef AutoBypassAppsResolver = Future<AutoBypassAppsSnapshot> Function(RuListsService ruLists);
typedef AndroidSdkIntReader = Future<int> Function();

/// {@template vpn_data_source_impl}
/// Platform-backed implementation of [VpnDataSource].
///
/// This implementation adapts the generated plugin API ([VpnPlugin]) to the
/// domain-level abstractions used by the app. Its responsibilities include:
/// - converting platform enums and models into domain equivalents,
/// - constructing a platform [Configuration] from domain models,
/// - exposing platform streams as domain streams.
///
/// This class does not cache state or retry operations; it is a thin translation
/// layer between Dart domain code and the platform channel.
/// {@endtemplate}
class VpnDataSourceImpl implements VpnDataSource {
  final VpnPlugin _platformApi;
  final KillSwitchSettingsDataSource _killSwitchSettingsDataSource;
  final MtuSettingsDataSource _mtuSettingsDataSource;
  final RuServicesSettingsDataSource _ruServicesSettingsDataSource;
  final AppSplitSettingsDataSource _appSplitSettingsDataSource;
  final RuListsService _ruListsService;
  final EndpointCaResolver _endpointCaResolver;
  final SharedPreferences? _preferences;
  final AutoBypassAppsResolver _resolveAutoBypassApps;
  final AndroidSdkIntReader _readAndroidSdkInt;

  /// {@macro vpn_data_source_impl}
  VpnDataSourceImpl({
    required VpnPlugin vpnPlugin,
    required KillSwitchSettingsDataSource killSwitchSettingsDataSource,
    required MtuSettingsDataSource mtuSettingsDataSource,
    required RuServicesSettingsDataSource ruServicesSettingsDataSource,
    required AppSplitSettingsDataSource appSplitSettingsDataSource,
    required RuListsService ruListsService,
    required EndpointCaResolver endpointCaResolver,
    SharedPreferences? preferences,
    AutoBypassAppsResolver? resolveAutoBypassApps,
    AndroidSdkIntReader? readAndroidSdkInt,
  }) : _platformApi = vpnPlugin,
       _killSwitchSettingsDataSource = killSwitchSettingsDataSource,
       _mtuSettingsDataSource = mtuSettingsDataSource,
       _ruServicesSettingsDataSource = ruServicesSettingsDataSource,
       _appSplitSettingsDataSource = appSplitSettingsDataSource,
       _ruListsService = ruListsService,
       _endpointCaResolver = endpointCaResolver,
       _preferences = preferences,
       _resolveAutoBypassApps = resolveAutoBypassApps ?? _emptyAutoBypassApps,
       _readAndroidSdkInt = readAndroidSdkInt ?? _unknownAndroidSdkInt {
    final platformStates = _platformApi.states;
    final platformQueryLog = _platformApi.queryLog;

    _loggingVpnObserver = logger.extension<VpnLoggerExtension>();

    final vpnState = platformStates.transform(
      StreamTransformer<p.VpnManagerState, VpnState>.fromHandlers(
        handleData: (data, sink) => sink.add(VpnStateFromApi.parse(data)),
        handleDone: (sink) async {
          await _platformApi.stop();
          sink
            ..add(VpnState.disconnected)
            ..close();
        },
      ),
    );
    final vpnLogs = platformQueryLog.transform(
      StreamTransformer<QueryLogRow, VpnLog>.fromHandlers(
        handleData: (data, sink) => sink.add(VpnLogConverter().convert(data)),
        handleDone: (sink) => sink.close(),
      ),
    );

    _vpnState = _loggingVpnObserver?.observeStateStream(vpnState) ?? vpnState;
    _vpnLogs = _loggingVpnObserver?.observeQueryLogStream(vpnLogs) ?? vpnLogs;
  }

  late final VpnLoggerExtension? _loggingVpnObserver;
  late final Stream<VpnState> _vpnState;
  late final Stream<VpnLog> _vpnLogs;

  static Future<AutoBypassAppsSnapshot> _emptyAutoBypassApps(RuListsService _) async =>
      (ru: const <String>{}, other: const <String>{});

  static Future<int> _unknownAndroidSdkInt() async => 0;

  /// {@macro vpn_data_source_state_stream}
  ///
  /// Platform states are converted to [VpnState]. When the underlying platform
  /// state stream completes, the VPN is explicitly stopped and a final
  /// [VpnState.disconnected] value is emitted before closing the stream.
  @override
  Stream<VpnState> get vpnState => _vpnState;

  /// {@macro vpn_data_source_logs_stream}
  ///
  /// Platform log rows are converted into domain [VpnLog] entries.
  @override
  Stream<VpnLog> get vpnLogs => _vpnLogs;

  @override
  Stream<ConnectFailure> get connectFailures => _platformApi.connectFailures;

  @override
  Stream<NetDiagnostic> get netDiagnostics => _platformApi.netDiagnostics;

  @override
  Stream<int> get tunnelPings => _platformApi.tunnelPings;

  @override
  Stream<String> get endpointAddresses => _platformApi.endpointAddresses;

  @override
  Stream<String> get p2pAddresses => _platformApi.p2pAddresses;

  @override
  Stream<ChainHopState> get hopStates => _platformApi.hopStates;

  @override
  Stream<ChainHopFailure> get hopFailures => _platformApi.hopFailures;

  /// {@macro vpn_data_source_start}
  ///
  /// This implementation:
  /// 1) derives exclusions based on the routing profile,
  /// 2) constructs a platform [Endpoint] and [Configuration],
  /// 3) invokes the platform `start` command.
  @override
  Future<void> start({
    required ServerData server,
    String lastKnownAddress = '',
    required RoutingProfileData routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) => _runConfigurationCommand(
    commandName: 'start',
    server: server,
    lastKnownAddress: lastKnownAddress,
    routingProfile: routingProfile,
    excludedRoutes: excludedRoutes,
    logLevel: logLevel,
    invoke: (configuration) => _platformApi.start(configuration: configuration),
  );

  @override
  Future<void> startChain({
    required ServerData firstServer,
    String firstLastKnownAddress = '',
    List<String> firstHopAddresses = const [],
    required ServerData server,
    String lastKnownAddress = '',
    bool secondHopPadOff = false,
    required RoutingProfileData routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) async {
    final firstConfiguration = await _buildFirstHopConfiguration(
      server: firstServer,
      lastKnownAddress: firstLastKnownAddress,
      logLevel: logLevel,
    );
    final effectiveSecond = secondHopPadOff
        ? server.copyWith(
            h2PaddingFrames: 0,
            xhttpPadFrames: 0,
            transportTuning: server.effectiveTransportTuning.copyWith(
              padMode: PadMode.off,
              padScheme: '',
              xhttpTlsPad: false,
            ),
          )
        : server;
    final configuration = await _buildConfiguration(
      server: effectiveSecond,
      lastKnownAddress: lastKnownAddress,
      routingProfile: routingProfile,
      excludedRoutes: excludedRoutes,
      logLevel: logLevel,
      forceKillSwitch: true,
      disableAntiDpi: true,
    );

    Future<void> command() => _platformApi.startChain(
      firstConfiguration: firstConfiguration,
      configuration: configuration,
      firstHopAddresses: firstHopAddresses,
    );

    if (_loggingVpnObserver != null) {
      await _loggingVpnObserver.runCommand(
        'startChain',
        command,
        payloadBuilder: () => VpnLoggingPayload.fromModels(
          server: server,
          routingProfile: routingProfile,
          excludedRoutes: excludedRoutes,
        ).toJson(),
      );

      return;
    }

    await command();
  }

  /// {@macro vpn_data_source_stop}
  @override
  Future<void> stop() => _loggingVpnObserver?.runCommand('stop', _platformApi.stop) ?? _platformApi.stop();

  /// {@macro vpn_data_source_request_state}
  ///
  /// The platform state is converted into a domain [VpnState].
  @override
  Future<VpnState> requestState() async {
    Future<VpnState> command() async {
      final state = await _platformApi.getCurrentState();

      return VpnStateFromApi.parse(state);
    }

    return _loggingVpnObserver?.runCommandWithResult('requestState', command) ?? command();
  }

  @override
  Future<p.AppProxyInfo?> getAppProxyInfo() => _platformApi.getAppProxyInfo();

  @override
  Future<void> updateConfiguration({
    required ServerData server,
    required RoutingProfileData routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) => _runConfigurationCommand(
    commandName: 'updateConfiguration',
    server: server,
    routingProfile: routingProfile,
    excludedRoutes: excludedRoutes,
    logLevel: logLevel,
    invoke: (configuration) => _platformApi.updateConfiguration(configuration: configuration),
  );

  Future<void> _runConfigurationCommand({
    required String commandName,
    required ServerData server,
    String lastKnownAddress = '',
    required RoutingProfileData routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
    required Future<void> Function(Configuration configuration) invoke,
  }) async {
    final configuration = await _buildConfiguration(
      server: server,
      lastKnownAddress: lastKnownAddress,
      routingProfile: routingProfile,
      excludedRoutes: excludedRoutes,
      logLevel: logLevel,
    );

    Future<void> command() => invoke(configuration);

    if (_loggingVpnObserver != null) {
      await _loggingVpnObserver.runCommand(
        commandName,
        command,
        payloadBuilder: () => VpnLoggingPayload.fromModels(
          server: server,
          routingProfile: routingProfile,
          excludedRoutes: excludedRoutes,
        ).toJson(),
      );

      return;
    }

    await command();
  }

  /// Builds a single-hop engine [Configuration] for [server].
  Future<Configuration> buildConfiguration({
    required ServerData server,
    String lastKnownAddress = '',
    bool p2pRetry = false,
    required RoutingProfileData routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) => _buildConfiguration(
    server: server,
    lastKnownAddress: lastKnownAddress,
    p2pRetry: p2pRetry,
    routingProfile: routingProfile,
    excludedRoutes: excludedRoutes,
    logLevel: logLevel,
  );

  /// Builds the pair of engine configurations for a 2-hop chain.
  ///
  /// Routing profile, exclusions, and per-app split are applied only to
  /// [secondServer]; kill switch is forced on for both hops.
  Future<ChainConfigs> buildChainConfigurations({
    required Server firstServer,
    required Server secondServer,
    required bool secondHopPadOff,
    required RoutingProfileData routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
    String firstLastKnownAddress = '',
    String secondLastKnownAddress = '',
    Iterable<String> firstExtraResolvedIps = const [],
    bool firstHopIsRetry = false,
    int? socksPort,
  }) async {
    final firstEndpoint = await _buildEndpoint(
      server: firstServer.serverData,
      lastKnownAddress: firstLastKnownAddress,
      p2pRetry: firstHopIsRetry,
      exclusions: const [],
      disableAntiDpi: false,
    );
    final prep = await _prepare(secondServer.serverData, routingProfile, excludedRoutes);
    final mtuSize = await _mtuSettingsDataSource.getValue();
    final secondEndpoint = await _buildEndpoint(
      server: secondServer.serverData,
      lastKnownAddress: secondLastKnownAddress,
      p2pRetry: false,
      exclusions: prep.exclusions,
      disableAntiDpi: true,
    );

    return ChainConfigBuilder.build(
      firstServer: firstServer,
      secondServer: secondServer,
      firstEndpoint: firstEndpoint,
      secondEndpoint: secondEndpoint,
      secondVpnMode: VpnModeEncoder().convert(prep.mode),
      secondTun: Tun(
        excludedRoutes: prep.excludedRoutes,
        mtuSize: mtuSize,
        excludedApps: prep.appSplit.excluded,
        includedApps: prep.appSplit.included,
      ),
      secondHopPadOff: secondHopPadOff,
      logLevel: _convertLogLevel(logLevel),
      postQuantumGroupEnabled: _preferences == null || PostQuantumPreferences.enabled(_preferences),
      firstLastKnownAddress: firstLastKnownAddress,
      firstExtraResolvedIps: firstExtraResolvedIps,
      firstHopIsRetry: firstHopIsRetry,
      socksPort: socksPort,
    );
  }

  Future<Configuration> _buildFirstHopConfiguration({
    required ServerData server,
    required String lastKnownAddress,
    required VpnConfigurationLogLevel logLevel,
    bool p2pRetry = false,
  }) async {
    final endPoint = await _buildEndpoint(
      server: server,
      lastKnownAddress: lastKnownAddress,
      p2pRetry: p2pRetry,
      exclusions: const [],
      disableAntiDpi: false,
    );

    return Configuration(
      logLevel: _convertLogLevel(logLevel),
      vpnMode: VpnMode.general,
      endpoint: endPoint,
      tun: const Tun(),
      socks: const Socks(),
      postQuantumGroupEnabled: _preferences == null || PostQuantumPreferences.enabled(_preferences),
    );
  }

  Future<Configuration> _buildConfiguration({
    required ServerData server,
    required String lastKnownAddress,
    bool p2pRetry = false,
    required RoutingProfileData routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
    bool forceKillSwitch = false,
    bool disableAntiDpi = false,
  }) async {
    final prep = await _prepare(server, routingProfile, excludedRoutes);
    final killSwitchEnabled = forceKillSwitch || await _killSwitchSettingsDataSource.isEnabled();
    final mtuSize = await _mtuSettingsDataSource.getValue();
    final endPoint = await _buildEndpoint(
      server: server,
      lastKnownAddress: lastKnownAddress,
      p2pRetry: p2pRetry,
      exclusions: prep.exclusions,
      disableAntiDpi: disableAntiDpi,
    );

    return Configuration(
      logLevel: _convertLogLevel(logLevel),
      vpnMode: VpnModeEncoder().convert(prep.mode),
      endpoint: endPoint,
      tun: Tun(
        excludedRoutes: prep.excludedRoutes,
        mtuSize: mtuSize,
        excludedApps: prep.appSplit.excluded,
        includedApps: prep.appSplit.included,
      ),
      socks: const Socks(),
      killSwitchEnabled: killSwitchEnabled,
      postQuantumGroupEnabled: _preferences == null || PostQuantumPreferences.enabled(_preferences),
    );
  }

  Future<Endpoint> _buildEndpoint({
    required ServerData server,
    required String lastKnownAddress,
    required bool p2pRetry,
    required List<String> exclusions,
    required bool disableAntiDpi,
  }) async {
    final certificate = await _endpointCaResolver.certificateFor(server);
    final isP2p = server.isP2p;
    final noAntiDpi = isP2p || disableAntiDpi;

    return Endpoint(
      name: server.name,
      hostName: server.domain,
      hasIpv6: server.ipv6,
      antiDpi: !noAntiDpi && server.antiDpi,
      antiDpiMode: noAntiDpi ? 0 : server.engineAntiDpiMode,
      tlsProfile: await TlsProfileAuto.resolve(server.tlsProfile),
      clientRandomAuthKey: server.tlsAuthKey,
      antiDpiDesync: noAntiDpi ? '' : server.engineAntiDpiDesync,
      h2PaddingFrames: server.h2PaddingFrames,
      h2PaddingFramesMin: server.h2PaddingFramesMin,
      h2PaddingPerStream: server.h2PaddingPerStream,
      h2PaddingMinBytes: server.h2PaddingMinBytes,
      h2PaddingMaxBytes: server.h2PaddingMaxBytes,
      h2PaddingStreamBytes: server.h2PaddingStreamBytes,
      h2PaddingSessionBytes: server.h2PaddingSessionBytes,
      keepaliveIntervalSecs: server.keepaliveIntervalSecs,
      keepaliveSignal: server.keepaliveSignal,
      sessionLifetimeSecs: server.sessionLifetimeSecs,
      xhttpEnabled: isP2p ? false : server.xhttpEnabled,
      xhttpPath: server.xhttpPath,
      xhttpServerKey: isP2p ? '' : server.engineXhttpServerKey,
      xhttpPadFrames: server.xhttpPadFrames,
      xhttpPadMinBytes: server.xhttpPadMinBytes,
      xhttpPadMaxBytes: server.xhttpPadMaxBytes,
      xhttpPadBudget: server.xhttpPadBudget,
      tuning: server.effectiveTransportTuning,
      sniPool: server.sniPool,
      rotationAddresses: isP2p ? const [] : server.rotationAddresses,
      rotationEnabled: isP2p ? false : server.rotationEnabled,
      rotationMinSecs: server.rotationMinSecs,
      rotationMaxSecs: server.rotationMaxSecs,
      cattailEnabled: isP2p ? false : server.cattailEnabled,
      cattailPorts: server.cattailPorts,
      cattailKey: server.cattailKey,
      cattailPattern: server.cattailPattern,
      blockQuic: server.blockQuic,
      certificate: certificate,
      // Ignore legacy fixed prefixes stored before 1.5.9.
      // ignore: avoid_redundant_argument_values
      clientRandom: '',
      customSni: server.customSni ?? '',
      username: server.username,
      password: server.password,
      addresses: server.ipAddress.isEmpty ? const [] : [server.ipAddress],
      lastKnownAddress: isP2p ? '' : lastKnownAddress,
      p2p: server.p2p?.toPlugin(isRetry: p2pRetry),
      exclusions: exclusions,
      dnsUpStreams: server.dnsServers,
      upStreamProtocol: UpStreamProtocolEncoder().convert(
        server.vpnProtocol,
      ),
    );
  }

  @override
  Future<void> deleteConfiguration() =>
      _loggingVpnObserver?.runCommand(
        'deleteConfiguration',
        () => _platformApi.updateConfiguration(configuration: null),
      ) ??
      _platformApi.updateConfiguration(configuration: null);

  /// Everything [start] / [updateConfiguration] hand the engine besides the
  /// server itself.
  ///
  /// Usual key: Russian apps and networks bypass the VPN (per-app split,
  /// OS routes, engine exclusions), everything else goes through it.
  ///
  /// Russian-exit key ([ServerData.ruExit], for people abroad): the reverse -
  /// the engine goes direct by default and sends Russian domains/networks
  /// (the same lists) through the VPN, from any app, browsers included.
  /// Per-app split and the Russian OS routes don't apply then: every app
  /// has to enter the tunnel for its Russian traffic to reach the server.
  Future<
    ({
      RoutingMode mode,
      List<String> exclusions,
      List<String> excludedRoutes,
      ({List<String> excluded, List<String> included}) appSplit,
    })
  >
  _prepare(ServerData server, RoutingProfileData routingProfile, List<String> excludedRoutes) async {
    final watch = Stopwatch()..start();
    if (server.ruExit) {
      final ru = await _getRuRules(server);
      final exclusions = {...ru.rules, ...ru.prepared}.toList();
      logger.logInfo(
        'Connect prepared in ${watch.elapsedMilliseconds} ms (Russian exit): '
        '${exclusions.length} rules through the VPN, the rest direct',
      );

      return (
        mode: RoutingMode.bypass,
        exclusions: exclusions,
        excludedRoutes: excludedRoutes,
        appSplit: (excluded: <String>[], included: <String>[]),
      );
    }

    // The two slow parts (lists, installed apps) side by side.
    final appSplitFuture = _getAppSplit();
    final ruBypass = await _getRuServicesBypass(server);
    final appSplit = await appSplitFuture;
    final exclusions = _getExclusionsByMode(
      routingProfile,
      extraBypassRules: ruBypass.rules,
      preparedBypassRules: ruBypass.prepared,
    );
    final allExcludedRoutes = [...excludedRoutes, ...ruBypass.routes];
    logger.logInfo(
      'Connect prepared in ${watch.elapsedMilliseconds} ms: ${exclusions.length} exclusions, '
      '${allExcludedRoutes.length} excluded routes, ${appSplit.excluded.length} bypassing apps',
    );

    return (
      mode: routingProfile.defaultMode,
      exclusions: exclusions,
      excludedRoutes: allExcludedRoutes,
      appSplit: appSplit,
    );
  }

  /// The Russian rules for a Russian-exit key: the built-in list (whatever
  /// the "Russian services" toggle says - here it's the point of the key)
  /// plus the downloaded domains and networks, domains with their `*.`
  /// variants.
  Future<({List<String> rules, List<String> prepared})> _getRuRules(ServerData server) async {
    final builtIn = await _ruServicesSettingsDataSource.getRules();
    final lists = await _ruListsService.load(keepInVpn: _serverAddresses(server));
    final rules = <String>{};
    for (final rule in builtIn) {
      final domain = ValidationUtils.tryParseDomain(rule, allowFirstLevel: true);
      if (domain == null) {
        rules.add(rule);
        continue;
      }
      rules.add(domain);
      if (!domain.startsWith('*.')) rules.add('*.$domain');
    }

    return (rules: rules.toList(), prepared: [...lists.domains, ...lists.cidrs]);
  }

  /// Per-app split tunneling - Android only (CatTunnel's engine patch).
  /// Russian apps never go through the VPN: they bypass it in every mode and
  /// are dropped from an "only these through the VPN" list. The other
  /// automatic apps (Chinese/vendor, Uzbek, local tools) bypass it while
  /// "Auto" is on, except the ones the person put back into the VPN.
  Future<({List<String> excluded, List<String> included})> _getAppSplit() async {
    const none = (excluded: <String>[], included: <String>[]);
    final desktop = defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux;
    if (defaultTargetPlatform != TargetPlatform.android && !desktop) return none;
    final mode = await _appSplitSettingsDataSource.getMode();
    final picked = await _appSplitSettingsDataSource.getApps(mode);
    // Windows/Linux: program file names, matched by the engine; the automatic
    // Russian/Chinese app lists are Android packages, so only the picked ones.
    if (desktop) {
      return switch (mode) {
        AppSplitMode.off => none,
        AppSplitMode.exclude => (excluded: (picked.toList()..sort()), included: <String>[]),
        AppSplitMode.include => (excluded: <String>[], included: (picked.toList()..sort())),
      };
    }

    var auto = (ru: const <String>{}, other: const <String>{});
    try {
      auto = await _resolveAutoBypassApps(_ruListsService);
    } on Object {
      // No app list (platform error) - the picked apps still apply.
    }

    if (mode == AppSplitMode.include) {
      final included = picked.where((package) => !auto.ru.contains(package)).toList();
      // Only Russian apps were picked: an empty allow-list would mean "the
      // VPN covers everything", Russian apps included - bypass them instead.
      if (included.isEmpty && picked.isNotEmpty) {
        return (excluded: (auto.ru.toList()..sort()), included: <String>[]);
      }

      return (excluded: <String>[], included: included);
    }

    final otherOn = await _appSplitSettingsDataSource.getAutoRuCn();
    final forcedVpn = (await _appSplitSettingsDataSource.getForcedVpn()).toSet();
    final bypassing = <String>{
      ...auto.ru,
      if (otherOn) ...auto.other.difference(forcedVpn),
    };

    return (excluded: ({...picked, ...bypassing}.toList()..sort()), included: <String>[]);
  }

  /// "Russian services bypass the VPN": the editable built-in list plus the
  /// downloaded Russian networks/domains (RuListsService). On Android the
  /// large v4 networks of the built-in list become OS routes (the traffic
  /// never enters the tunnel); everything else - and everything on other
  /// platforms - engine exclusions. [prepared] are already normalized rules
  /// (the downloaded lists) that skip the per-rule parsing. The VPN server's
  /// own address is never bypassed. Refreshes the lists in the background a
  /// bit later, so the downloads don't compete with the connection (applied
  /// on the next connect).
  Future<({List<String> rules, List<String> prepared, List<String> routes})> _getRuServicesBypass(
    ServerData server,
  ) async {
    final enabled = await _ruServicesSettingsDataSource.isEnabled();
    if (!enabled) {
      return (rules: const <String>[], prepared: const <String>[], routes: const <String>[]);
    }

    unawaited(Future<void>.delayed(const Duration(seconds: 30), _ruListsService.refreshIfDue));
    final keepInVpn = _serverAddresses(server);
    final builtIn = await _ruServicesSettingsDataSource.getRules();
    final lists = await _ruListsService.load(keepInVpn: keepInVpn);
    final android = defaultTargetPlatform == TargetPlatform.android;

    return (
      rules: builtIn,
      prepared: [...lists.domains, ...lists.cidrs],
      routes: android
          ? RuListsService.routesFromRules(
              builtIn,
              keepInVpn: keepInVpn,
              everyNetwork: await _nativeExcludedRoutes(),
            )
          : const <String>[],
    );
  }

  /// Android 13+: the engine hands excluded routes to the OS as they are
  /// (Builder.excludeRoute, engine patch 0004) instead of their complement.
  Future<bool> _nativeExcludedRoutes() async {
    try {
      return await _readAndroidSdkInt() >= 33;
    } on Object {
      return false;
    }
  }

  /// The server's IP (without a port) as a CIDR to keep in the VPN.
  static List<String> _serverAddresses(ServerData server) {
    var host = server.ipAddress.trim();
    if (host.startsWith('[')) {
      final end = host.indexOf(']');
      host = host.substring(1, end < 0 ? host.length : end);
    } else if (host.split(':').length == 2) {
      host = host.split(':').first;
    }

    return [host];
  }

  /// Computes the effective exclusion list based on routing mode.
  ///
  /// Domains are normalized to include wildcard variants when appropriate.
  ///
  /// [extraBypassRules] are rules that should always go direct (bypass the
  /// VPN), regardless of the profile. They are only merged in when the
  /// profile's default mode is [RoutingMode.vpn] - under [RoutingMode.bypass]
  /// everything not explicitly sent through the VPN already goes direct, so
  /// adding them to `exclusions` there would incorrectly force them through
  /// the tunnel instead (see [RoutingMode] semantics below).
  ///
  /// [preparedBypassRules] are like [extraBypassRules] but already
  /// normalized (domains with their `*.` variants, CIDRs): tens of thousands
  /// of them, added as they are.
  List<String> _getExclusionsByMode(
    RoutingProfileData profile, {
    List<String> extraBypassRules = const [],
    List<String> preparedBypassRules = const [],
  }) {
    final List<String> exclusions;

    switch (profile.defaultMode) {
      case RoutingMode.bypass:
        exclusions = profile.vpnRules;
      case RoutingMode.vpn:
        exclusions = [...profile.bypassRules, ...extraBypassRules];
    }

    const wildCard = '*.';
    final Set<String> parsedDomains = {};
    final Set<String> parsedAddresses = {};

    for (final exclusion in exclusions) {
      final domainValue = ValidationUtils.tryParseDomain(exclusion, allowFirstLevel: true);

      if (domainValue == null) {
        parsedAddresses.add(exclusion);

        continue;
      }

      parsedDomains.add(domainValue);
      if (!domainValue.startsWith(wildCard)) {
        parsedDomains.add('$wildCard$domainValue');
      }
    }

    return {
      ...parsedAddresses,
      ...parsedDomains,
      if (profile.defaultMode == RoutingMode.vpn) ...preparedBypassRules,
    }.toList();
  }

  ConfigurationLogLevel _convertLogLevel(VpnConfigurationLogLevel logLevel) => switch (logLevel) {
    VpnConfigurationLogLevel.error => ConfigurationLogLevel.error,
    VpnConfigurationLogLevel.info => ConfigurationLogLevel.info,
    VpnConfigurationLogLevel.debug => ConfigurationLogLevel.debug,
  };
}
