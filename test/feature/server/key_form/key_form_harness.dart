import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/data/model/certificate.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/repository/routing_repository.dart';
import 'package:trusttunnel/data/repository/server_repository.dart';
import 'package:trusttunnel/di/model/dependency_factory.dart';
import 'package:trusttunnel/di/model/repository_factory.dart';
import 'package:trusttunnel/di/widgets/dependency_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_form_session.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_form.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/subscription_override_dialog.dart';

import 'key_form_keys.dart';

class OneServerRepository implements ServerRepository {
  Server server;
  int writes = 0;

  OneServerRepository(ServerData data) : server = Server(id: '1', serverData: data);

  @override
  Future<List<Server>> getAllServers() async => [server];

  @override
  Future<Server?> getServerById({required String id}) async => server;

  @override
  Future<void> setNewServer({required String id, required ServerData request}) async {
    writes++;
    server = Server(id: id, serverData: request);
  }

  @override
  Future<Certificate?> pickCertificate() async => pickedCertificate;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Routing implements RoutingRepository {
  @override
  Future<List<RoutingProfile>> getAllProfiles() async => keyFormProfiles;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Repositories implements RepositoryFactory {
  @override
  final ServerRepository serverRepository;

  @override
  final RoutingRepository routingRepository = _Routing();

  _Repositories(this.serverRepository);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Dependencies implements DependencyFactory {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

/// The key form over the real scope and controller, with an in-memory server.
class KeyFormHarness {
  final WidgetTester tester;
  final OneServerRepository repository;
  final KeyFormSession session;

  KeyFormHarness._(this.tester, this.repository, this.session);

  static Future<KeyFormHarness> open(
    WidgetTester tester,
    ServerData data, {
    Locale locale = const Locale('ru'),
    bool isP2p = false,
  }) async {
    SharedPreferences.setMockInitialValues({'tls_profile_auto': 'chrome'});
    final repository = OneServerRepository(data);
    final session = KeyFormSession();
    addTearDown(session.dispose);
    await tester.pumpWidget(
      DependencyScope(
        key: UniqueKey(),
        dependenciesFactory: _Dependencies(),
        repositoryFactory: _Repositories(repository),
        child: MaterialApp(
          locale: locale,
          supportedLocales: Localization.supportedLocales,
          localizationsDelegates: Localization.localizationDelegates,
          theme: AppTheme(ThemePalette.light).data,
          home: ServerDetailsScope(
            serverId: '1',
            child: Scaffold(body: _Loaded(session: session, isP2p: isP2p)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    return KeyFormHarness._(tester, repository, session);
  }

  BuildContext get context => tester.element(find.byType(ServerDetailsForm));

  /// The override question is answered with yes, as a person who knows the answer.
  Future<void> settle() async {
    await tester.pumpAndSettle();
    if (find.byType(SubscriptionOverrideDialog).evaluate().isNotEmpty) {
      Navigator.of(tester.element(find.byType(SubscriptionOverrideDialog))).pop(true);
      await tester.pumpAndSettle();
    }
  }

  /// What the save wrote, as the fields that differ from the key, or the refusal.
  Future<Map<String, Object?>> save() async {
    final before = repository.server.serverData;
    final controller = ServerDetailsScope.controllerOf(context, listen: false);
    final writes = repository.writes;
    controller.submit((_) {});
    await tester.pumpAndSettle();
    if (repository.writes == writes) {
      final errors = ServerDetailsScope.controllerOf(context, listen: false).fieldErrors;

      return {'refused': errors.map((e) => e.fieldName.name).sorted()};
    }
    final old = serverDataFields(before);
    final now = serverDataFields(repository.server.serverData);

    return {
      for (final field in now.keys)
        if (!const DeepCollectionEquality().equals(old[field], now[field])) field: now[field],
    };
  }
}

/// Mounted once: ServerDetailsView asks for the data the same way.
class _Loaded extends StatefulWidget {
  final KeyFormSession session;
  final bool isP2p;

  const _Loaded({required this.session, required this.isP2p});

  @override
  State<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends State<_Loaded> {
  @override
  void initState() {
    super.initState();
    ServerDetailsScope.controllerOf(context, listen: false).fetchServer();
  }

  @override
  Widget build(BuildContext context) => ServerDetailsScope.controllerOf(context).loading
      ? const SizedBox()
      : SingleChildScrollView(child: ServerDetailsForm(session: widget.session, isP2p: widget.isP2p));
}
