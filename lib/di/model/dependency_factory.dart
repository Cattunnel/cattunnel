import 'package:adguard_logger/adguard_logger.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/assets/font_families.dart';
import 'package:trusttunnel/common/theme/aero_theme.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/common/theme/y2k_theme.dart';
import 'package:trusttunnel/common/utils/certificate_encoders.dart';
import 'package:trusttunnel/data/database/app_database.dart' as db;
import 'package:trusttunnel/data/datasources/app_split_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/app_state_logging_datasource.dart';
import 'package:trusttunnel/data/datasources/auto_connect_on_launch_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/certificate_datasource.dart';
import 'package:trusttunnel/data/datasources/chain_datasource.dart';
import 'package:trusttunnel/data/datasources/connection_notifications_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/kill_switch_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/launch_at_login_datasource.dart';
import 'package:trusttunnel/data/datasources/local_sources/app_split_settings_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/app_state_logging_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/auto_connect_on_launch_settings_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/certificate_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/chain_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/connection_notifications_settings_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/kill_switch_settings_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/logging_settings_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/logs_export_destination_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/logs_local_source_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/mtu_settings_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/routing_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/ru_services_settings_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_address_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_p2p_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_sort_preference_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_test_timeout_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/settings_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/local_sources/subscription_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/logging_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/logs_export_destination_datasource.dart';
import 'package:trusttunnel/data/datasources/logs_local_source.dart';
import 'package:trusttunnel/data/datasources/mtu_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/native_sources/endpoint_ca_resolver.dart';
import 'package:trusttunnel/data/datasources/native_sources/launch_at_login_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/native_sources/open_main_window_on_login_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/native_sources/vpn_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/open_main_window_on_login_datasource.dart';
import 'package:trusttunnel/data/datasources/routing_datasource.dart';
import 'package:trusttunnel/data/datasources/ru_services_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/server_address_datasource.dart';
import 'package:trusttunnel/data/datasources/server_datasource.dart';
import 'package:trusttunnel/data/datasources/server_p2p_datasource.dart';
import 'package:trusttunnel/data/datasources/server_sort_preference_datasource.dart';
import 'package:trusttunnel/data/datasources/server_test_timeout_datasource.dart';
import 'package:trusttunnel/data/datasources/settings_datasource.dart';
import 'package:trusttunnel/data/datasources/subscription_datasource.dart';
import 'package:trusttunnel/data/datasources/vpn_datasource.dart';
import 'package:trusttunnel/data/domain/subscription_poll_log.dart';
import 'package:trusttunnel/data/domain/subscription_sync_service.dart';
import 'package:trusttunnel/data/ru_lists/ru_lists_service.dart';
import 'package:trusttunnel/feature/app/controller/app_window_controller.dart';
import 'package:trusttunnel/feature/app/controller/desktop_app_window_controller.dart';
import 'package:trusttunnel/feature/app/controller/macos_app_window_controller.dart';
import 'package:trusttunnel/feature/security/domain/security_platform.dart';
import 'package:trusttunnel/feature/security/domain/security_settings.dart';
import 'package:trusttunnel/feature/settings/app_split/domain/auto_bypass_apps.dart';
import 'package:trusttunnel/feature/settings/app_split/domain/installed_apps_platform.dart';
import 'package:trusttunnel/feature/vpn/domain/anti_dpi_auto.dart';
import 'package:trusttunnel/widgets/citypop/city_style.dart';
import 'package:trusttunnel/widgets/scenes/plate_style.dart';
import 'package:vpn_plugin/deep_link_manager.dart';
import 'package:vpn_plugin/vpn_plugin.dart';

abstract class DependencyFactory {
  abstract final SharedPreferences sharedPreferences;

  abstract final FileLogAppender fileLogAppender;

  abstract final FileLogStorage logStorage;

  ThemeData get lightThemeData;

  ThemeData get darkThemeData;

  /// The «Y2K» style's theme (always dark).
  ThemeData get y2kThemeData;

  /// The «Аэро» style's themes: light (morning, day, evening) and night.
  ThemeData get aeroThemeData;

  ThemeData get aeroNightThemeData;

  /// The «City pop» style's themes: light paper and night indigo.
  ThemeData get cityPopThemeData;

  ThemeData get cityPopNightThemeData;

  /// The picture styles («Аэро 2», «Приёмник», «Купе»), light and night.
  ThemeData plateThemeData(PlateLook look, {required bool night});

  VpnPlugin get vpnPlugin;

  DeepLinkManager get deepLinkManager;

  SettingsDataSource get settingsDataSource;

  ServerDataSource get serverDataSource;

  ServerAddressDataSource get serverAddressDataSource;

  ServerP2pDataSource get serverP2pDataSource;

  ChainDataSource get chainDataSource;

  RoutingDataSource get routingDataSource;

  VpnDataSource get vpnDataSource;

  CertificateDataSource get certificateDataSource;

  ConnectionNotificationsSettingsDataSource get connectionNotificationsSettingsDataSource;

  KillSwitchSettingsDataSource get killSwitchSettingsDataSource;

  RuServicesSettingsDataSource get ruServicesSettingsDataSource;

  AppSplitSettingsDataSource get appSplitSettingsDataSource;

  RuListsService get ruListsService;

  LoggingSettingsDataSource get loggingSettingsDataSource;

  AppStateLoggingDataSource get appStateLoggingDataSource;

  LogsLocalSource get exportLogsLocalSource;

  LogsExportDestinationDataSource get logsExportDestinationDataSource;

  LaunchAtLoginDataSource get launchAtLoginDataSource;

  OpenMainWindowOnLoginDataSource get openMainWindowOnLoginDataSource;

  AutoConnectOnLaunchSettingsDataSource get autoConnectOnLaunchSettingsDataSource;

  SubscriptionDataSource get subscriptionDataSource;

  SubscriptionSyncService get subscriptionSyncService;

  SubscriptionPollLog get subscriptionPollLog;

  MtuSettingsDataSource get mtuSettingsDataSource;

  ServerSortPreferenceDataSource get serverSortPreferenceDataSource;

  ServerTestTimeoutDataSource get serverTestTimeoutDataSource;

  AppWindowController get appWindowController;

  db.AppDatabase get database;
}

class DependencyFactoryImpl implements DependencyFactory {
  @override
  final SharedPreferences sharedPreferences;

  @override
  final FileLogAppender fileLogAppender;

  @override
  final FileLogStorage logStorage;

  DependencyFactoryImpl({
    required this.sharedPreferences,
    required this.fileLogAppender,
    required this.logStorage,
  });

  ThemeData? _lightThemeData;

  ThemeData? _darkThemeData;

  ThemeData? _y2kThemeData;

  ThemeData? _aeroThemeData;

  ThemeData? _aeroNightThemeData;

  ThemeData? _cityPopThemeData;

  ThemeData? _cityPopNightThemeData;

  final Map<(PlateLook, bool), ThemeData> _plateThemes = {};

  VpnPlugin? _vpnPlugin;

  DeepLinkManager? _deepLinkManager;

  SettingsDataSource? _settingsDataSource;

  ServerDataSource? _serverDataSource;

  ServerAddressDataSource? _serverAddressDataSource;

  ServerP2pDataSource? _serverP2pDataSource;

  ChainDataSource? _chainDataSource;

  RoutingDataSource? _routingDataSource;

  VpnDataSource? _vpnDataSource;

  CertificateDataSource? _certificateDataSource;

  ConnectionNotificationsSettingsDataSource? _connectionNotificationsSettingsDataSource;

  LoggingSettingsDataSource? _loggingSettingsDataSource;

  AppStateLoggingDataSource? _appStateLoggingDataSource;

  LogsLocalSource? _exportLogsLocalSource;

  LogsExportDestinationDataSource? _logsExportDestinationDataSource;

  LaunchAtLoginDataSource? _launchAtLoginDataSource;

  OpenMainWindowOnLoginDataSource? _openMainWindowOnLoginDataSource;

  AutoConnectOnLaunchSettingsDataSource? _autoConnectOnLaunchSettingsDataSource;

  KillSwitchSettingsDataSource? _killSwitchSettingsDataSource;

  RuServicesSettingsDataSource? _ruServicesSettingsDataSource;

  AppSplitSettingsDataSource? _appSplitSettingsDataSource;

  RuListsService? _ruListsService;

  SubscriptionDataSource? _subscriptionDataSource;

  SubscriptionSyncService? _subscriptionSyncService;

  SubscriptionPollLog? _subscriptionPollLog;

  MtuSettingsDataSource? _mtuSettingsDataSource;

  ServerSortPreferenceDataSource? _serverSortPreferenceDataSource;

  ServerTestTimeoutDataSource? _serverTestTimeoutDataSource;

  AppWindowController? _appWindowController;

  db.AppDatabase? _database;

  @override
  ThemeData get lightThemeData => _lightThemeData ??= AppTheme(ThemePalette.light).data;

  @override
  ThemeData get darkThemeData => _darkThemeData ??= AppTheme(ThemePalette.dark).data;

  @override
  ThemeData get y2kThemeData =>
      _y2kThemeData ??= Y2kTheme.apply(AppTheme(ThemePalette.y2k, font: FontFamilies.exo2).data);

  @override
  ThemeData get aeroThemeData => _aeroThemeData ??= AeroTheme.apply(
    AppTheme(ThemePalette.aeroLight, font: FontFamilies.nunito).data,
    night: false,
  );

  @override
  ThemeData get aeroNightThemeData => _aeroNightThemeData ??= AeroTheme.apply(
    AppTheme(ThemePalette.aeroDark, font: FontFamilies.nunito).data,
    night: true,
  );

  @override
  ThemeData get cityPopThemeData => _cityPopThemeData ??= CityPopTheme.apply(
    AppTheme(ThemePalette.cityPopLight, font: FontFamilies.mPlus1p).data,
    night: false,
  );

  @override
  ThemeData get cityPopNightThemeData => _cityPopNightThemeData ??= CityPopTheme.apply(
    AppTheme(ThemePalette.cityPopDark, font: FontFamilies.mPlus1p).data,
    night: true,
  );

  @override
  ThemeData plateThemeData(PlateLook look, {required bool night}) => _plateThemes[(look, night)] ??= PlateTheme.apply(
    AppTheme(
      switch (look) {
        PlateLook.aero2 => night ? ThemePalette.aero2Dark : ThemePalette.aero2Light,
        PlateLook.radio => night ? ThemePalette.radioDark : ThemePalette.radioLight,
        PlateLook.train => night ? ThemePalette.trainDark : ThemePalette.trainLight,
      },
      font: look == PlateLook.aero2 ? FontFamilies.nunito : FontFamilies.golos,
    ).data,
    look: look,
    night: night,
  );

  @override
  VpnPlugin get vpnPlugin => _vpnPlugin ??= VpnPluginImpl();

  @override
  DeepLinkManager get deepLinkManager => _deepLinkManager ??= DeepLinkManagerImpl();

  @override
  SettingsDataSource get settingsDataSource => _settingsDataSource ??= SettingsDataSourceImpl(database: database);

  @override
  ServerDataSource get serverDataSource => _serverDataSource ??= ServerDataSourceImpl(
    database: database,
    deepLinkManager: deepLinkManager,
  );

  @override
  ServerAddressDataSource get serverAddressDataSource =>
      _serverAddressDataSource ??= ServerAddressDataSourceImpl(database: database);

  @override
  ServerP2pDataSource get serverP2pDataSource => _serverP2pDataSource ??= ServerP2pDataSourceImpl(database: database);

  @override
  ChainDataSource get chainDataSource => _chainDataSource ??= ChainDataSourceImpl(database: database);

  @override
  RoutingDataSource get routingDataSource => _routingDataSource ??= RoutingDataSourceImpl(
    database: database,
  );

  @override
  VpnDataSource get vpnDataSource => _vpnDataSource ??= VpnDataSourceImpl(
    vpnPlugin: vpnPlugin,
    killSwitchSettingsDataSource: killSwitchSettingsDataSource,
    mtuSettingsDataSource: mtuSettingsDataSource,
    ruServicesSettingsDataSource: ruServicesSettingsDataSource,
    appSplitSettingsDataSource: appSplitSettingsDataSource,
    ruListsService: ruListsService,
    endpointCaResolver: EndpointCaResolver(
      isTrustUserCasEnabled: () => SecuritySettings(sharedPreferences).trustUserCas,
      loadSystemCaBundle: SecurityPlatform.systemCaBundle,
    ),
    preferences: sharedPreferences,
    resolveAutoBypassApps: (lists) async {
      final result = await autoBypassApps(lists);

      return (ru: result.ru, other: result.other);
    },
    readAndroidSdkInt: InstalledAppsPlatform.sdkInt,
  );

  @override
  CertificateDataSource get certificateDataSource => _certificateDataSource ??= CertificateDataSourceImpl(
    filePicker: FilePicker.platform,
    decoder: const RawCertificateDecoder(),
  );

  @override
  ConnectionNotificationsSettingsDataSource get connectionNotificationsSettingsDataSource =>
      _connectionNotificationsSettingsDataSource ??= ConnectionNotificationsSettingsDataSourceImpl(
        preferences: sharedPreferences,
      );

  @override
  LoggingSettingsDataSource get loggingSettingsDataSource =>
      _loggingSettingsDataSource ??= LoggingSettingsDataSourceImpl(
        preferences: sharedPreferences,
      );

  @override
  AppStateLoggingDataSource get appStateLoggingDataSource =>
      _appStateLoggingDataSource ??= AppStateLoggingDataSourceImpl(
        database: database,
        serverDataSource: serverDataSource,
        routingDataSource: routingDataSource,
        settingsDataSource: settingsDataSource,
        vpnDataSource: vpnDataSource,
        loggingSettingsDataSource: loggingSettingsDataSource,
      );

  @override
  LogsLocalSource get exportLogsLocalSource => _exportLogsLocalSource ??= LogsLocalSourceImpl(
    logAppender: fileLogAppender,
    appStateLoggingDataSource: appStateLoggingDataSource,
    filePicker: FilePicker.platform,
    vpnPlugin: vpnPlugin,
    sharedPreferences: sharedPreferences,
    subscriptionPollLog: subscriptionPollLog,
  );

  @override
  LogsExportDestinationDataSource get logsExportDestinationDataSource =>
      _logsExportDestinationDataSource ??= LogsExportDestinationDataSourceImpl(
        filePicker: FilePicker.platform,
      );

  @override
  LaunchAtLoginDataSource get launchAtLoginDataSource => _launchAtLoginDataSource ??= LaunchAtLoginDataSourceImpl();

  @override
  OpenMainWindowOnLoginDataSource get openMainWindowOnLoginDataSource =>
      _openMainWindowOnLoginDataSource ??= OpenMainWindowOnLoginDataSourceImpl();

  @override
  AutoConnectOnLaunchSettingsDataSource get autoConnectOnLaunchSettingsDataSource =>
      _autoConnectOnLaunchSettingsDataSource ??= AutoConnectOnLaunchSettingsDataSourceImpl(
        preferences: sharedPreferences,
      );

  @override
  KillSwitchSettingsDataSource get killSwitchSettingsDataSource =>
      _killSwitchSettingsDataSource ??= KillSwitchSettingsDataSourceImpl(
        preferences: sharedPreferences,
      );

  @override
  RuServicesSettingsDataSource get ruServicesSettingsDataSource =>
      _ruServicesSettingsDataSource ??= RuServicesSettingsDataSourceImpl(
        preferences: sharedPreferences,
      );

  @override
  RuListsService get ruListsService => _ruListsService ??= RuListsService();

  @override
  AppSplitSettingsDataSource get appSplitSettingsDataSource =>
      _appSplitSettingsDataSource ??= AppSplitSettingsDataSourceImpl(
        preferences: sharedPreferences,
      );

  @override
  SubscriptionDataSource get subscriptionDataSource =>
      _subscriptionDataSource ??= SubscriptionDataSourceImpl(database: database);

  @override
  SubscriptionPollLog get subscriptionPollLog =>
      _subscriptionPollLog ??= SubscriptionPollLog(preferences: sharedPreferences);

  @override
  SubscriptionSyncService get subscriptionSyncService => _subscriptionSyncService ??= SubscriptionSyncService(
    subscriptionDataSource: subscriptionDataSource,
    serverDataSource: serverDataSource,
    pinStore: sharedPreferences,
    pollLog: subscriptionPollLog,
    onAntiDpiEnabled: (serverId) => AntiDpiAuto(sharedPreferences).forgetServer(serverId),
  );

  @override
  MtuSettingsDataSource get mtuSettingsDataSource => _mtuSettingsDataSource ??= MtuSettingsDataSourceImpl(
    preferences: sharedPreferences,
  );

  @override
  ServerSortPreferenceDataSource get serverSortPreferenceDataSource =>
      _serverSortPreferenceDataSource ??= ServerSortPreferenceDataSourceImpl(
        preferences: sharedPreferences,
      );

  @override
  ServerTestTimeoutDataSource get serverTestTimeoutDataSource =>
      _serverTestTimeoutDataSource ??= ServerTestTimeoutDataSourceImpl(
        preferences: sharedPreferences,
      );

  @override
  AppWindowController get appWindowController => _appWindowController ??= switch (defaultTargetPlatform) {
    TargetPlatform.macOS => MacOSAppWindowController(),
    TargetPlatform.windows || TargetPlatform.linux => DesktopAppWindowController(),
    _ => throw UnsupportedError('AppWindowController is not supported on ${defaultTargetPlatform.name}'),
  };

  @override
  db.AppDatabase get database => _database ??= db.AppDatabase();
}
