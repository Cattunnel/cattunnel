import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/common/utils/routing_profile_utils.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_config_import.dart';
import 'package:trusttunnel/data/model/certificate.dart';
import 'package:trusttunnel/data/model/routing_mode.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/repository/routing_repository.dart';
import 'package:trusttunnel/data/repository/server_repository.dart';
import 'package:trusttunnel/di/model/dependency_factory.dart';
import 'package:trusttunnel/di/model/repository_factory.dart';
import 'package:trusttunnel/di/widgets/dependency_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_form.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_view.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/domain/deep_link_payload_codec.dart';
import 'package:vpn_plugin/domain/pad_scheme.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';

class _MemServerRepo implements ServerRepository {
  final List<Server> servers = [];
  int _nextId = 1;

  @override
  Future<Server> addNewServer({required ServerData request}) async {
    final created = Server(id: '${_nextId++}', serverData: request);
    servers.add(created);
    return created;
  }

  @override
  Future<List<Server>> getAllServers() async => [...servers];

  @override
  Future<Server?> getServerById({required String id}) async {
    for (final s in servers) {
      if (s.id == id) return s;
    }
    return null;
  }

  @override
  Future<void> setNewServer({required String id, required ServerData request}) async {
    final idx = servers.indexWhere((s) => s.id == id);
    if (idx >= 0) servers[idx] = Server(id: id, serverData: request);
  }

  @override
  Future<void> setSelectedServerId({required String? id}) async {}

  @override
  Future<Certificate?> pickCertificate() async => null;

  @override
  Future<void> removeServer({required String serverId}) async {}

  @override
  Future<void> setFavorite({required String serverId, required bool favorite}) async {}

  @override
  String getDeepLinkForServer({required ServerData server}) => '';
}

class _MemRoutingRepo implements RoutingRepository {
  final List<RoutingProfile> profiles = [
    RoutingProfile(
      id: RoutingProfileUtils.defaultRoutingProfileId,
      data: const RoutingProfileData(name: 'Default', defaultMode: RoutingMode.vpn, bypassRules: [], vpnRules: []),
    ),
  ];

  @override
  Future<List<RoutingProfile>> getAllProfiles() async => profiles;

  @override
  Future<RoutingProfile> addNewProfile(RoutingProfileData request) async => throw UnimplementedError();

  @override
  Future<void> deleteProfile({required String id}) async {}

  @override
  Future<RoutingProfile?> getProfileById({required String id}) async => profiles.first;

  @override
  Future<void> removeAllRules({required String id}) async {}

  @override
  Future<void> setDefaultRoutingMode({required String id, required RoutingMode mode}) async {}

  @override
  Future<void> setProfileName({required String id, required String name}) async {}

  @override
  Future<void> setRules({required String id, required RoutingMode mode, required List<String> rules}) async {}
}

class _FakeDepsFactory implements DependencyFactory {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeRepoFactory implements RepositoryFactory {
  @override
  final ServerRepository serverRepository;

  @override
  final RoutingRepository routingRepository;

  _FakeRepoFactory({required this.serverRepository, required this.routingRepository});

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

ServerData _decodeImportedKey() {
  final payload = const DeepLinkPayloadEncoder().convert(
    const Endpoint(
      name: 'E4 NineLives',
      hostName: 'vpn.example.org',
      addresses: ['198.51.100.10:443'],
      username: 'alice',
      password: 'secret',
      upStreamProtocol: UpStreamProtocol.http2,
      hasIpv6: true,
      tlsProfile: 'chrome',
      customSni: 'cdn.example.org',
      clientRandomAuthKey: '00112233445566778899aabbccddeeff',
      xhttpEnabled: true,
      xhttpPath: '/nl-stream',
      xhttpServerKey: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
      tuning: TransportTuning(
        padMode: PadMode.tls,
        padScheme: PadScheme.catWhiskersScheme,
        xhttpTlsPad: true,
      ),
    ),
  );
  final cfg = const ConfigurationDecoder().convert(const DeepLinkPayloadDecoder().convert('tt://?$payload'));
  return serverDataFromEndpoint(
    cfg.endpoint,
    routingProfileId: RoutingProfileUtils.defaultRoutingProfileId,
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'tls_profile_auto': 'chrome'}));

  testWidgets(
    'C8: imported tt:// key marks all key fields as "from key" (not "changed") before and after save',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final serverRepo = _MemServerRepo();
      final routingRepo = _MemRoutingRepo();
      final imported = _decodeImportedKey();

      Future<void> pumpScope({required String? serverId, ServerData? initialData}) async {
        await tester.pumpWidget(
          DependencyScope(
            dependenciesFactory: _FakeDepsFactory(),
            repositoryFactory: _FakeRepoFactory(
              serverRepository: serverRepo,
              routingRepository: routingRepo,
            ),
            child: MaterialApp(
              locale: const Locale('ru'),
              supportedLocales: Localization.supportedLocales,
              localizationsDelegates: Localization.localizationDelegates,
              theme: AppTheme(ThemePalette.light).data,
              home: ServerDetailsScope(
                key: ValueKey('scope-${serverId ?? 'import'}'),
                serverId: serverId,
                initialData: initialData,
                child: const ServerDetailsView(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      // 1. Pre-save import screen (serverId == null, initialData == imported key).
      await pumpScope(serverId: null, initialData: imported);

      expect(find.byType(ServerDetailsForm), findsOneWidget);
      // Zero fields changed on home screen.
      expect(find.textContaining('Изменено:'), findsNothing);

      // Open «Все настройки ключа» -> «Вид соединения» -> SNI shows «из ключа».
      await tester.tap(find.byKey(const ValueKey('key-all-settings-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('key-section-look')));
      await tester.pumpAndSettle();
      expect(find.textContaining('из ключа'), findsAtLeastNWidgets(2));
      expect(find.textContaining('изменено'), findsNothing);

      // 2. Edit one field by hand (SNI) -> only that field becomes "изменено".
      await tester.tap(find.byKey(const ValueKey('key-row-sni')));
      await tester.pumpAndSettle();
      final sniField = find.widgetWithText(TextFormField, 'cdn.example.org');
      expect(sniField, findsOneWidget);
      await tester.enterText(sniField, 'custom-sni.example.org');
      await tester.pumpAndSettle();
      expect(find.textContaining('изменено'), findsOneWidget);

      // 3. After saving and reopening by serverId, saved key fields show "из ключа", zero "изменено".
      final saved = await serverRepo.addNewServer(request: imported);
      await pumpScope(serverId: saved.id);
      expect(find.textContaining('Изменено:'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('key-all-settings-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('key-section-look')));
      await tester.pumpAndSettle();
      expect(find.textContaining('изменено'), findsNothing);
      expect(find.textContaining('из ключа'), findsAtLeastNWidgets(2));
    },
  );
}
