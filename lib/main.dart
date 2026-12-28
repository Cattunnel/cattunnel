import 'dart:async';

import 'package:adguard_logger/adguard_logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Router;
import 'package:flutter/services.dart' show rootBundle;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:trusttunnel/common/logging/app_logger.dart';
import 'package:trusttunnel/common/logging/extensions/db_logger_extension.dart';
import 'package:trusttunnel/common/logging/extensions/global_error_logger_extension.dart';
import 'package:trusttunnel/common/logging/extensions/vpn_logger_extension.dart';
import 'package:trusttunnel/common/utils/earlier_install_migration.dart';
import 'package:trusttunnel/common/utils/third_party_licenses.dart';
import 'package:trusttunnel/data/domain/device_identity.dart';
import 'package:trusttunnel/data/domain/subscription_sync_service.dart';
import 'package:trusttunnel/di/model/initialization_helper.dart';
import 'package:trusttunnel/di/widgets/dependency_scope.dart';
import 'package:trusttunnel/feature/app/app.dart';
import 'package:trusttunnel/feature/deep_link/deep_link_scope.dart';
import 'package:trusttunnel/feature/routing/routing/widgets/scope/routing_scope.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/server_latency_scope.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope.dart';
import 'package:trusttunnel/feature/settings/app_logging/widgets/scope/app_logging_scope.dart';
import 'package:trusttunnel/feature/settings/excluded_routes/widgets/scope/excluded_routes_scope.dart';
import 'package:trusttunnel/feature/settings/launch_and_connection/widgets/auto_connect_on_launch_settings_scope.dart';
import 'package:trusttunnel/feature/vpn/tile_connect.dart';
import 'package:trusttunnel/feature/vpn/widgets/auto_failover_scope.dart';
import 'package:trusttunnel/feature/vpn/widgets/vpn_scope.dart';
import 'package:trusttunnel/feature/vpn/widgets/vpn_update_manager.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';

void _registerAppLicense() {
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('LICENSE');
    yield LicenseEntryWithLineBreaks(['CatTunnel'], license);
  });
}

/// The subscription request and the device-key headers carry the app version
/// (User-Agent, x-app-version); without this the server saw an empty one.
/// A failure here must not stop the app from starting.
Future<void> _setAppVersion() async {
  try {
    final version = (await PackageInfo.fromPlatform()).version;
    SubscriptionSyncService.setAppVersion(version);
    await DeviceIdentity.setAppVersion(version);
  } on Object catch (_) {
    // Headers go out with an empty version, as before.
  }
}

/// The Quick Settings tile's windowless engine runs this by name (see
/// tile_connect.dart, TileConnector.kt).
@pragma('vm:entry-point')
Future<void> tileConnect() => tileConnectMain();

Future<void> main([List<String> args = const []]) async {
  final logger = AppLogger(
    extensions: [
      GlobalErrorLoggerExtension(),
      VpnLoggerExtension(),
      DBLoggerExtension(),
    ],
  );

  TransportLog.writer = (message) => logger.logWarning(message, additionalTags: ['transport']);

  void dispatchError(Object error, StackTrace? stackTrace) =>
      logger.extension<GlobalErrorLoggerExtension>()?.onUncaughtError(error, stackTrace);

  await runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      // Before the database and preferences are opened (desktop only, once).
      await migrateFromEarlierInstall();
      _applyGlobalErrorHandling(dispatchError);
      _registerAppLicense();
      registerThirdPartyLicenses();

      await _setAppVersion();

      final initializationHelper = await const InitializationHelperIo().init();

      runApp(
        DependencyScope(
          dependenciesFactory: initializationHelper.dependenciesFactory,
          repositoryFactory: initializationHelper.repositoryFactory,
          child: AppLoggingScope(
            child: RoutingScope(
              child: ExcludedRoutesScope(
                child: VpnScope(
                  appWindowController:
                      defaultTargetPlatform == TargetPlatform.macOS ||
                          defaultTargetPlatform == TargetPlatform.windows ||
                          defaultTargetPlatform == TargetPlatform.linux
                      ? initializationHelper.dependenciesFactory.appWindowController
                      : null,
                  vpnRepository: initializationHelper.repositoryFactory.vpnRepository,
                  initialState: initializationHelper.initialVpnState,
                  child: ServersScope(
                    child: ServerLatencyScope(
                      child: AutoConnectOnLaunchSettingsScope(
                        child: AutoFailoverScope(
                          child: VpnUpdateManager(
                            child: DeepLinkScope(
                              initialArgs: args,
                              child: const App(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
    zoneValues: {
      Logger.loggerKey: logger,
    },
    dispatchError,
  );
}

void _applyGlobalErrorHandling(void Function(Object error, StackTrace? stackTrace) handleError) {
  FlutterError.onError = (details) {
    if (!details.silent) {
      handleError(details.exception, details.stack);
    }
    if (kDebugMode) {
      FlutterError.presentError(details);
    }
  };

  PlatformDispatcher.instance.onError = (error, stackTrace) {
    handleError(error, stackTrace);

    return true;
  };
}
