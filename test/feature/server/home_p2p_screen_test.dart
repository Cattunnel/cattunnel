import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/server_p2p_data.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/data/repository/auto_connect_on_launch_settings_repository.dart';
import 'package:trusttunnel/data/repository/chain_repository.dart';
import 'package:trusttunnel/data/repository/server_repository.dart';
import 'package:trusttunnel/di/model/dependency_factory.dart';
import 'package:trusttunnel/di/model/repository_factory.dart';
import 'package:trusttunnel/di/widgets/dependency_scope.dart';
import 'package:trusttunnel/feature/server/home/domain/home_status_text.dart';
import 'package:trusttunnel/feature/server/home/widgets/add_home_screen.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_form_session.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope.dart';
import 'package:vpn_plugin/models/connect_failure.dart';

import 'key_form/key_form_harness.dart';

const _validP2pKey = 'CzBVep/E6Q4zWH2ix+wRNluApcrvFDleg6jN8hc8YYY=';

class _FakeServerRepo implements ServerRepository {
  final List<Server> added = [];
  @override
  Future<List<Server>> getAllServers() async => List.unmodifiable(added);
  @override
  Future<Server> addNewServer({required ServerData request}) async {
    final s = Server(id: '${added.length + 1}', serverData: request);
    added.add(s);
    return s;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeChains implements ChainRepository {
  @override
  Future<List<Never>> getAllChains() async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeAutoConnect implements AutoConnectOnLaunchSettingsRepository {
  @override
  Future<bool> isEnabled() async => false;
  @override
  Future<void> enable() async {}
  @override
  Future<void> disable() async {}
  @override
  Future<String?> getLastServerId() async => null;
  @override
  Future<void> setLastServerId(String? serverId) async {}
}

class _FakeRepos implements RepositoryFactory {
  @override
  final ServerRepository serverRepository;
  @override
  final ChainRepository chainRepository = _FakeChains();
  @override
  final AutoConnectOnLaunchSettingsRepository autoConnectOnLaunchSettingsRepository = _FakeAutoConnect();
  _FakeRepos(this.serverRepository);
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeDeps implements DependencyFactory {
  @override
  final SharedPreferences sharedPreferences;
  _FakeDeps(this.sharedPreferences);
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  testWidgets('AddHomeScreen validates and saves a manually entered Home server', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final serverRepo = _FakeServerRepo();

    await tester.pumpWidget(
      DependencyScope(
        dependenciesFactory: _FakeDeps(prefs),
        repositoryFactory: _FakeRepos(serverRepo),
        child: ServersScope(
          child: MaterialApp(
            locale: const Locale('ru'),
            supportedLocales: Localization.supportedLocales,
            localizationsDelegates: Localization.localizationDelegates,
            theme: AppTheme(ThemePalette.light).data,
            home: const AddHomeScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Expand manual entry.
    await tester.tap(find.byKey(const ValueKey('home-manual-expansion')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('home-key-field')), matching: find.byType(EditableText)),
      _validP2pKey,
    );
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('home-domain-field')), matching: find.byType(EditableText)),
      'home.example.org',
    );
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('home-username-field')), matching: find.byType(EditableText)),
      'alice',
    );
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('home-password-field')), matching: find.byType(EditableText)),
      'secret',
    );
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('home-service-input')), matching: find.byType(EditableText)),
      '192.0.2.1:3000',
    );
    await tester.tap(find.byKey(const ValueKey('home-service-add')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('home-save-button')));
    await tester.pumpAndSettle();

    expect(serverRepo.added, hasLength(1));
    final saved = serverRepo.added.single.serverData;
    expect(saved.name, 'Дом');
    expect(saved.isP2p, isTrue);
    expect(saved.p2p!.key, _validP2pKey);
    expect(saved.p2p!.services, ['192.0.2.1:3000']);
    expect(saved.p2p!.mask, isTrue);
    expect(saved.p2p!.remember, isTrue);
    expect(saved.p2p!.knockFirst, isTrue);
  });

  testWidgets('KeySection.p2p lets Home key forget saved address and toggle knockFirst', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final homeKey = ServerData(
      name: 'Дом',
      ipAddress: '',
      domain: 'home.example.org',
      username: 'u',
      password: 'p',
      vpnProtocol: VpnProtocol.quic,
      dnsServers: const [],
      routingProfileId: '1',
      ipv6: true,
      p2p: ServerP2pData(
        key: _validP2pKey,
        services: const ['192.0.2.1:3000'],
        known: const ['198.51.100.7:443'],
        lastAddress: '198.51.100.9:443',
        lastSeen: DateTime(2026, 12, 26, 14, 20),
      ),
    );

    final form = await KeyFormHarness.open(tester, homeKey);
    form.session.jump(const KeySectionPage(KeySection.p2p));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('p2p-forget-address-button')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('p2p-forget-address-button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('key-switch-p2p-knock-first')));
    await tester.pumpAndSettle();

    final diff = await form.save();
    expect(diff.containsKey('refused'), isFalse, reason: 'unexpected validation errors: $diff');
    final saved = form.repository.server.serverData;
    expect(saved.p2p!.lastAddress, isEmpty);
    expect(saved.p2p!.lastSeen, isNull);
    expect(saved.p2p!.knockFirst, isFalse);
  });

  test('describeHomeStatus formats searching, connected, reconnecting, and all 4 P2P failures', () async {
    final ln = await AppLocalizations.load(const Locale('ru'));

    expect(describeHomeStatus(ln, state: VpnState.connecting).statusDetail, 'Ищу дом');
    expect(describeHomeStatus(ln, state: VpnState.connected).serverSubtitle, 'Прямой путь, выход через дом');
    expect(describeHomeStatus(ln, state: VpnState.recovering).statusDetail, 'Связь с домом пропала, ищу снова');

    final offline = describeHomeStatus(ln, state: VpnState.disconnected, lastFailure: ConnectFailure.p2pOffline);
    expect(offline.statusDetail, 'Дом сейчас не на связи');
    expect(offline.serverSubtitle, 'Проверь домашнее устройство');

    expect(
      describeHomeStatus(ln, state: VpnState.disconnected, lastFailure: ConnectFailure.p2pNoService).statusDetail,
      'Ни одна служба знакомства не ответила',
    );
    expect(
      describeHomeStatus(ln, state: VpnState.disconnected, lastFailure: ConnectFailure.p2pNoPath).statusDetail,
      'Сети не дали соединиться напрямую',
    );
    expect(
      describeHomeStatus(ln, state: VpnState.disconnected, lastFailure: ConnectFailure.p2pNoAnswer).statusDetail,
      'По известному адресу дом не ответил',
    );
  });
}
