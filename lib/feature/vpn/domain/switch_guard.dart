import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/data/datasources/local_sources/kill_switch_settings_datasource_impl.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/feature/server/servers/domain/server_latency_tester.dart';

/// Windows: the kill switch between two engine processes.
///
/// The engine's own block ends with its process, and a server switch stops
/// one process before starting the next. The plugin blocks traffic in
/// between (switch_guard.h) and lets go once the new engine is connected,
/// has exited, or after [timeout].
abstract final class SwitchGuard {
  static const _channel = MethodChannel('cattunnel/switch_guard');

  /// Longer than a stop (5 s) and the engine's address lookup (15 s): by then
  /// the engine has its own block.
  static const timeout = Duration(seconds: 45);

  static bool get _windows => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  /// Call before the running engine is stopped for [server].
  static Future<void> hold(ServerData server, SharedPreferences preferences) async {
    if (!_windows || !KillSwitchSettingsDataSourceImpl.enabledIn(preferences)) return;
    try {
      await _channel.invokeMethod<bool>('hold', {
        'allowDns': needsDns(server),
        'timeoutMs': timeout.inMilliseconds,
      });
    } on Object {
      // The switch goes on as before the guard existed.
    }
  }

  static Future<void> release() async {
    if (!_windows) return;
    try {
      await _channel.invokeMethod<void>('release');
    } on Object {
      // The plugin's timeout releases it.
    }
  }

  /// Whether the engine has to look up a name before it can connect.
  @visibleForTesting
  static bool needsDns(ServerData server) => [
    server.ipAddress,
    if (server.rotationEnabled) ...server.rotationAddresses,
  ].any((address) => InternetAddress.tryParse(ServerLatencyTester.parseAddress(address).$1) == null);
}
