import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/localization/generated/l10n.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/data/model/active_target.dart';
import 'package:trusttunnel/data/model/chain.dart';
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
import 'package:trusttunnel/feature/server/chains/domain/chain_status_text.dart';
import 'package:trusttunnel/feature/server/chains/widgets/chain_editor_screen.dart';
import 'package:trusttunnel/feature/server/servers/widget/add_server_options_sheet.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope.dart';
import 'package:trusttunnel/feature/vpn/domain/chain_hop_status.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/connect_failure.dart';

const _p2pKey = 'CzBVep/E6Q4zWH2ix+wRNluApcrvFDleg6jN8hc8YYY=';

Server _server(
  String id,
  String name, {
  VpnProtocol protocol = VpnProtocol.http2,
  bool cattail = false,
  bool isP2p = false,
}) => Server(
  id: id,
  serverData: ServerData(
    name: name,
    ipAddress: isP2p ? '' : '192.0.2.$id:443',
    domain: '$name.example.org',
    username: 'u',
    password: 'p',
    vpnProtocol: protocol,
    dnsServers: const [],
    routingProfileId: '1',
    ipv6: true,
    cattailEnabled: cattail,
    p2p: isP2p ? const ServerP2pData(key: _p2pKey, services: ['192.0.2.10:3478']) : null,
  ),
);

class _FakeServers implements ServerRepository {
  final List<Server> items;
  _FakeServers(this.items);
  @override
  Future<List<Server>> getAllServers() async => items;
  @override
  Future<void> setSelectedServerId({required String? id}) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeChains implements ChainRepository {
  final List<Chain> items = [];
  int _next = 1;
  @override
  Future<List<Chain>> getAllChains() async => List.unmodifiable(items);
  @override
  Future<Chain> addChain({required ChainData request}) async {
    final c = Chain(id: '${_next++}', name: request.name, hops: request.hops);
    items.add(c);
    return c;
  }

  @override
  Future<void> updateChain({required String id, required ChainData request}) async {
    final i = items.indexWhere((c) => c.id == id);
    if (i >= 0) items[i] = Chain(id: id, name: request.name, hops: request.hops);
  }

  @override
  Future<void> removeChain({required String id}) async => items.removeWhere((c) => c.id == id);
  @override
  Future<void> setSelectedChainId({required String? id}) async {}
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
  final ChainRepository chainRepository;
  @override
  final AutoConnectOnLaunchSettingsRepository autoConnectOnLaunchSettingsRepository = _FakeAutoConnect();
  _FakeRepos(this.serverRepository, this.chainRepository);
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
  testWidgets('AddServerOptionsSheet exposes Chain and Home with captions', (tester) async {
    AddServerOption? picked;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: Localization.supportedLocales,
        localizationsDelegates: Localization.localizationDelegates,
        theme: AppTheme(ThemePalette.light).data,
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async => picked = await AddServerOptionsSheet.show(context),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('add-option-chain')), findsOneWidget);
    expect(find.byKey(const ValueKey('add-option-home')), findsOneWidget);
    expect(find.text('Цепочка: два сервера подряд.'), findsOneWidget);
    expect(find.text('Дом: выход через домашний интернет.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('add-option-chain')));
    await tester.pumpAndSettle();
    expect(picked, AddServerOption.chain);
  });

  testWidgets('ChainEditorScreen shows ineligible hop-2 servers with reasons and saves chain', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final oslo = _server('1', 'Осло');
    final reyk = _server('2', 'Рейкьявик');
    final cairo = _server('3', 'Каир', protocol: VpnProtocol.quic);
    final kyoto = _server('4', 'Киото', cattail: true);
    final home = _server('5', 'Дом', isP2p: true);

    final chains = _FakeChains();
    await tester.pumpWidget(
      DependencyScope(
        dependenciesFactory: _FakeDeps(prefs),
        repositoryFactory: _FakeRepos(_FakeServers([oslo, reyk, cairo, kyoto, home]), chains),
        child: ServersScope(
          child: MaterialApp(
            locale: const Locale('ru'),
            supportedLocales: Localization.supportedLocales,
            localizationsDelegates: Localization.localizationDelegates,
            theme: AppTheme(ThemePalette.light).data,
            home: const ChainEditorScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Осло'), findsOneWidget);
    expect(find.text('Рейкьявик'), findsOneWidget);
    expect(find.text('В цепочке не выключается'), findsOneWidget);

    // Open hop 2 picker and verify all 4 ineligibility reasons are shown.
    await tester.tap(find.byKey(const ValueKey('chain-hop-2')));
    await tester.pumpAndSettle();
    expect(find.text('Не подходят для второго места'), findsOneWidget);
    expect(find.text('ключ на HTTP/3'), findsOneWidget);
    expect(find.text('в ключе включён CatTail'), findsOneWidget);
    expect(find.text('P2P бывает только первым'), findsOneWidget);
    expect(find.text('уже стоит первым'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chain-pick-eligible-2')));
    await tester.pumpAndSettle();

    // Toggle second-hop padding off and save.
    await tester.tap(find.byKey(const ValueKey('chain-second-padding-switch')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chain-save-button')));
    await tester.pumpAndSettle();

    expect(chains.items, hasLength(1));
    expect(chains.items.single.hops[0].serverId, '1');
    expect(chains.items.single.hops[1].serverId, '2');
    expect(chains.items.single.hops[1].padOff, isTrue);
  });

  test('describeChainHome formats progress, connected, failures, and missing server', () async {
    final ln = await AppLocalizations.load(const Locale('ru'));
    final oslo = _server('1', 'Осло');
    final reyk = _server('2', 'Рейкьявик');
    const chain = Chain(
      id: 'c1',
      name: 'Осло, затем Рейкьявик',
      hops: [
        ChainHop(position: 0, serverId: '1', serverName: 'Осло'),
        ChainHop(position: 1, serverId: '2', serverName: 'Рейкьявик'),
      ],
    );
    final target = ChainTarget(chain: chain, firstServer: oslo, secondServer: reyk);

    final connecting1 = describeChainHome(
      ln,
      target: target,
      state: VpnState.connecting,
      hopStatus: const ChainHopStatus(chainId: 'c1', hop1State: VpnState.connecting),
    );
    expect(connecting1.serverTitle, 'Осло > Рейкьявик');
    expect(connecting1.statusDetail, 'Подключаюсь к Осло');

    final connecting2 = describeChainHome(
      ln,
      target: target,
      state: VpnState.connecting,
      hopStatus: const ChainHopStatus(chainId: 'c1', hop1State: VpnState.connected, hop2State: VpnState.connecting),
    );
    expect(connecting2.statusDetail, 'Осло на связи, подключаюсь к Рейкьявик');

    final connected = describeChainHome(ln, target: target, state: VpnState.connected);
    expect(connected.serverSubtitle, 'Цепочка, сайты видят Рейкьявик');

    final hop2Down = describeChainHome(
      ln,
      target: target,
      state: VpnState.recovering,
      hopStatus: const ChainHopStatus(
        chainId: 'c1',
        hop1State: VpnState.connected,
        lastFailure: ChainHopFailure(hop: 2, failure: ConnectFailure.proxyServerTimeout),
      ),
    );
    expect(hop2Down.statusTitle, 'Нет связи');
    expect(hop2Down.statusDetail, 'Осло на связи, Рейкьявик не отвечает');
    expect(hop2Down.serverSubtitle, 'Интернет закрыт до восстановления');

    final hop2Refused = describeChainHome(
      ln,
      target: target,
      state: VpnState.recovering,
      hopStatus: const ChainHopStatus(
        chainId: 'c1',
        hop1State: VpnState.connected,
        lastFailure: ChainHopFailure(hop: 2, failure: ConnectFailure.proxyServerRefused),
      ),
    );
    expect(hop2Refused.statusDetail, 'Рейкьявик отказал в подключении');

    final missingTarget = ChainTarget(chain: chain, firstServer: oslo, secondServer: null);
    final missing = describeChainHome(ln, target: missingTarget, state: VpnState.disconnected);
    expect(missing.serverSubtitle, 'Сервера «Рейкьявик» больше нет. Выбери другой');
  });
}
