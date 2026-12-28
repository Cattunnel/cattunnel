import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_exception_code.dart';
import 'package:trusttunnel/common/error/model/presentation_code_exception.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/common/utils/routing_profile_utils.dart';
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
import 'package:trusttunnel/feature/server/server_details/controller/servers_details_states.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_view.dart';

class _MemServerRepo implements ServerRepository {
  @override
  Future<List<Server>> getAllServers() async => const [];
  @override
  Future<Server> addNewServer({required ServerData request}) async => throw UnimplementedError();
  @override
  Future<Server?> getServerById({required String id}) async => null;
  @override
  Future<void> setNewServer({required String id, required ServerData request}) async {}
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

class _FailingRoutingRepo implements RoutingRepository {
  bool fail = true;

  @override
  Future<List<RoutingProfile>> getAllProfiles() async {
    if (fail) throw StateError('DB key unreadable');
    return [
      RoutingProfile(
        id: RoutingProfileUtils.defaultRoutingProfileId,
        data: const RoutingProfileData(name: 'Default', defaultMode: RoutingMode.vpn, bypassRules: [], vpnRules: []),
      ),
    ];
  }

  @override
  Future<RoutingProfile> addNewProfile(RoutingProfileData request) async => throw UnimplementedError();
  @override
  Future<void> deleteProfile({required String id}) async {}
  @override
  Future<RoutingProfile?> getProfileById({required String id}) async => null;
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

void main() {
  test('ServerDetailsState.error returns exception without infinite recursion', () {
    const state = ServerDetailsState.exception(
      data: ServerData.empty(routingProfileId: '1'),
      initialData: ServerData.empty(routingProfileId: '1'),
      fieldErrors: [],
      exception: PresentationCodeException(code: PresentationExceptionCode.unknown),
      routingProfiles: [],
    );

    expect(state.error, isA<PresentationCodeException>());
  });

  testWidgets('ServerDetailsView shows error and Retry button instead of blank form when profiles fail to load', (
    tester,
  ) async {
    final routingRepo = _FailingRoutingRepo();
    await tester.pumpWidget(
      DependencyScope(
        dependenciesFactory: _FakeDepsFactory(),
        repositoryFactory: _FakeRepoFactory(
          serverRepository: _MemServerRepo(),
          routingRepository: routingRepo,
        ),
        child: MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: Localization.supportedLocales,
          localizationsDelegates: Localization.localizationDelegates,
          theme: AppTheme(ThemePalette.light).data,
          home: const ServerDetailsScope(
            serverId: null,
            child: ServerDetailsView(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('server-details-load-error')), findsOneWidget);
    expect(find.byKey(const ValueKey('server-details-retry')), findsOneWidget);

    routingRepo.fail = false;
    await tester.tap(find.byKey(const ValueKey('server-details-retry')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('server-details-load-error')), findsNothing);
    expect(find.byType(TextFormField), findsWidgets);
  });
}
