import 'package:adguard_logger/adguard_logger.dart';
import 'package:drift/drift.dart';
import 'package:trusttunnel/common/utils/routing_profile_utils.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v10.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v11.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v12.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v13.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v14.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v15.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v17.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v18.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v19.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v2.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v20.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v21.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v22.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v23.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v24.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v3.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v4.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v5.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v6.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v7.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v8.dart';
import 'package:trusttunnel/data/database/migrations/migrations_v9.dart';
import 'package:trusttunnel/data/database/rotation_addresses_column.dart';
import 'package:trusttunnel/data/database/secret_column.dart';
import 'package:trusttunnel/data/database/sni_pool_column.dart';
import 'package:trusttunnel/data/database/string_list_column.dart';
import 'package:trusttunnel/data/database/transport_tuning_column.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';

import 'connection.dart' as impl;

part 'app_database.g.dart';

@DriftDatabase(
  include: {'tables/index.drift'},
)
class AppDatabase extends _$AppDatabase {
  static const _defaultExcludedRoutes = [
    '10.0.0.0/8',
    '100.64.0.0/10',
    '169.254.0.0/16',
    '172.16.0.0/12',
    '192.0.0.0/24',
    '192.168.0.0/16',
    '255.255.255.255/32',
  ];

  AppDatabase() : super(impl.connect());

  AppDatabase.inMemory(super.e);

  @override
  int get schemaVersion => 24;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await _runMigrationStep('create_all', () => m.createAll());
      if (await routingModes.count().getSingle() == 0) {
        await into(routingModes).insert(
          RoutingModesCompanion.insert(
            id: const Value(1),
          ),
        );

        await into(routingModes).insert(
          RoutingModesCompanion.insert(
            id: const Value(2),
          ),
        );
      }

      if (await protocols.count().getSingle() == 0) {
        await into(protocols).insert(
          ProtocolsCompanion.insert(
            id: const Value(1),
          ),
        );
        await into(protocols).insert(
          ProtocolsCompanion.insert(
            id: const Value(2),
          ),
        );
      }

      if (await vpnRequests.count().getSingle() == 0) {
        await into(vpnRequests).insert(
          VpnRequestsCompanion.insert(
            decision: 1,
            destinationIpAddress: '192.168.0.1',
            protocolName: 'UDP',
            sourceIpAddress: '192.168.0.1',
            zonedDateTime: DateTime.now().add(const Duration(seconds: 1)).toIso8601String(),
          ),
        );
        await into(vpnRequests).insert(
          VpnRequestsCompanion.insert(
            decision: 2,
            destinationIpAddress: '192.168.0.2',
            protocolName: 'UDP',
            sourceIpAddress: '192.168.0.1',
            zonedDateTime: DateTime.now().add(const Duration(seconds: 2)).toIso8601String(),
          ),
        );
        await into(vpnRequests).insert(
          VpnRequestsCompanion.insert(
            decision: 1,
            destinationIpAddress: '192.168.0.3',
            protocolName: 'TCP',
            sourceIpAddress: '192.168.0.1',
            zonedDateTime: DateTime.now().add(const Duration(seconds: 3)).toIso8601String(),
          ),
        );
        await into(vpnRequests).insert(
          VpnRequestsCompanion.insert(
            decision: 2,
            destinationIpAddress: '192.168.0.1',
            protocolName: 'TCP',
            sourceIpAddress: '192.168.0.4',
            zonedDateTime: DateTime.now().add(const Duration(seconds: 4)).toIso8601String(),
          ),
        );
      }

      if (await routingProfiles.count().getSingle() == 0) {
        await into(routingProfiles).insert(
          RoutingProfilesCompanion.insert(
            name: 'Default profile',
            defaultMode: 2,
            id: Value(
              int.parse(
                RoutingProfileUtils.defaultRoutingProfileId,
              ),
            ),
          ),
        );

        await excludedRoutes.insertAll(
          _defaultExcludedRoutes.map(
            (e) => ExcludedRoutesCompanion.insert(
              value: e,
            ),
          ),
        );
      }
    },
    onUpgrade: (Migrator m, int from, int to) async {
      if (from < 2) {
        await _runMigrationStep('v2', () => const MigrationsV2().migrate(this, m));
      }
      if (from < 3) {
        await _runMigrationStep('v3', () => const MigrationsV3().migrate(this, m));
      }
      if (from < 4) {
        await _runMigrationStep('v4', () => const MigrationsV4().migrate(this, m));
      }
      if (from < 5) {
        await _runMigrationStep('v5', () => const MigrationsV5().migrate(this, m));
      }
      if (from < 6) {
        await _runMigrationStep('v6', () => const MigrationsV6().migrate(this, m));
      }
      if (from < 7) {
        await _runMigrationStep('v7', () => const MigrationsV7().migrate(this, m));
      }
      if (from < 8) {
        await _runMigrationStep('v8', () => const MigrationsV8().migrate(this, m));
      }
      if (from < 9) {
        await _runMigrationStep('v9', () => const MigrationsV9().migrate(this, m));
      }
      if (from < 10) {
        await _runMigrationStep('v10', () => const MigrationsV10().migrate(this, m));
      }
      if (from < 11) {
        await _runMigrationStep('v11', () => const MigrationsV11().migrate(this, m));
      }
      if (from < 12) {
        await _runMigrationStep('v12', () => const MigrationsV12().migrate(this, m));
      }
      if (from < 13) {
        await _runMigrationStep('v13', () => const MigrationsV13().migrate(this, m));
      }
      if (from < 14) {
        await _runMigrationStep('v14', () => const MigrationsV14().migrate(this, m));
      }
      if (from < 15) {
        await _runMigrationStep('v15', () => const MigrationsV15().migrate(this, m));
      }
      if (from < 16) {
        await _runMigrationStep('v16', () => m.addColumn(servers, servers.subscriptionOverride));
      }
      if (from < 17) {
        await _runMigrationStep('v17', () => const MigrationsV17().migrate(this, m));
      }
      if (from < 18) {
        await _runMigrationStep('v18', () => const MigrationsV18().migrate(this, m));
      }
      if (from < 19) {
        await _runMigrationStep('v19', () => const MigrationsV19().migrate(this, m));
      }
      if (from < 20) {
        await _runMigrationStep('v20', () => const MigrationsV20().migrate(this, m));
      }
      if (from < 21) {
        await _runMigrationStep('v21', () => const MigrationsV21().migrate(this, m));
      }
      if (from < 22) {
        await _runMigrationStep('v22', () => const MigrationsV22().migrate(this, m));
      }
      if (from < 23) {
        await _runMigrationStep('v23', () => const MigrationsV23().migrate(this, m));
      }
      if (from < 24) {
        await _runMigrationStep('v24', () => const MigrationsV24().migrate(this, m));
      }
    },
  );

  Future<void> _runMigrationStep(String name, Future<void> Function() action) async {
    await action();
    logger.logInfo(
      'DB migration completed: $name',
      additionalTags: const ['database', 'migration'],
    );
  }
}
