import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/controller/controller/state_controller.dart';
import 'package:trusttunnel/common/controller/widget/state_consumer.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_field_exception_code.dart';
import 'package:trusttunnel/common/error/model/enum/presentation_field_name.dart';
import 'package:trusttunnel/common/error/model/presentation_field.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/repository/routing_repository.dart';
import 'package:trusttunnel/data/repository/server_repository.dart';
import 'package:trusttunnel/di/model/dependency_factory.dart';
import 'package:trusttunnel/di/model/repository_factory.dart';
import 'package:trusttunnel/di/widgets/dependency_scope.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_section.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/key_settings/key_form_session.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/scope/server_details_scope.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_form.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_popup.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_view.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/subscription_override_dialog.dart';
import 'package:trusttunnel/widgets/inputs/custom_text_field.dart';

import 'key_form/key_form_harness.dart';
import 'key_form/key_form_keys.dart';

void _forceGc() {
  for (var round = 0; round < 2; round++) {
    final temp = <List<int>>[];
    for (var i = 0; i < 64; i++) {
      temp.add(List<int>.filled(256 * 1024, i));
    }
    temp.clear();
  }
}

class _Routing implements RoutingRepository {
  @override
  Future<List<RoutingProfile>> getAllProfiles() async => keyFormProfiles;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Repos implements RepositoryFactory {
  @override
  final ServerRepository serverRepository;

  @override
  final RoutingRepository routingRepository = _Routing();

  _Repos(this.serverRepository);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Deps implements DependencyFactory {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final class _CounterController extends BaseStateController<int> {
  _CounterController() : super(initialState: 0);

  @override
  bool get isProcessing => false;

  void bump() => setState(state + 1);

  @override
  Future<void> handle(Future<void> Function() handler) => handler();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'tls_profile_auto': 'chrome'}));

  testWidgets('first screen fits at textScaler 1.3 on 360 dp width without overflow (RU & EN)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final errors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      errors.add(details);
    };
    addTearDown(() => FlutterError.onError = prevOnError);

    for (final locale in const [Locale('ru'), Locale('en')]) {
      final repo = OneServerRepository(keyFormKeys['subscription_override']!);
      await tester.pumpWidget(
        DependencyScope(
          key: UniqueKey(),
          dependenciesFactory: _Deps(),
          repositoryFactory: _Repos(repo),
          child: MaterialApp(
            locale: locale,
            supportedLocales: Localization.supportedLocales,
            localizationsDelegates: Localization.localizationDelegates,
            theme: AppTheme(ThemePalette.light).data,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: const ServerDetailsPopUp(serverId: '1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('key-home-view')), findsOneWidget);
      expect(find.byKey(const ValueKey('key-all-settings-row')), findsOneWidget);
      expect(errors, isEmpty, reason: 'Overflow or layout error in locale ${locale.languageCode}: $errors');
    }
  });

  testWidgets('HTTP/3 greys out bypass and padding rows on home with reason without hiding them', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final form = await KeyFormHarness.open(tester, keyFormKeys['http3']!);

    expect(find.byKey(const ValueKey('key-row-antidpi')), findsOneWidget);
    expect(find.byKey(const ValueKey('key-row-pad-tech')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('key-row-antidpi')),
        matching: find.text('Не действует: выбран HTTP/3'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('key-row-pad-tech')),
        matching: find.text('Не действует: выбран HTTP/3'),
      ),
      findsOneWidget,
    );

    // Tapping a greyed-out row does not open its editor.
    await tester.tap(find.byKey(const ValueKey('key-row-antidpi')));
    await tester.pumpAndSettle();
    expect(form.session.openRows.contains('antidpi'), isFalse);
  });

  testWidgets('restoring one section does not touch edits in a neighboring section', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final form = await KeyFormHarness.open(tester, keyFormKeys['xmux_limits']!);

    // 1. Edit a field in KeySection.pool (upload-frame: 8192 -> 4096)
    form.session.jump(const KeySectionPage(KeySection.pool), row: 'upload-frame');
    await tester.pumpAndSettle();
    final frameField = find.byKey(const ValueKey('key-number-uploadFrame'));
    await tester.enterText(find.descendant(of: frameField, matching: find.byType(EditableText)), '4096');
    await form.settle();

    // 2. Edit a field in neighboring KeySection.pad (pad-tech -> CatWhiskers)
    form.session.jump(const KeySectionPage(KeySection.pad), row: 'pad-tech');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('key-option-pad-tech-PadTech.catWhiskers')));
    await form.settle();

    // 3. Edit a field in KeySection.dns (ipv6 toggle)
    form.session.jump(const KeySectionPage(KeySection.dns));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('key-switch-ipv6')));
    await form.settle();

    // 4. Restore ONLY KeySection.pool -> upload-frame reverts, pad & dns edits remain intact!
    form.session.jump(const KeySectionPage(KeySection.pool));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('key-restore-section')));
    await tester.tap(find.byKey(const ValueKey('key-restore-section')));
    await tester.pumpAndSettle();

    final diff = await form.save();
    expect(diff.containsKey('connectUploadFrame'), isFalse);
    expect(diff['padMode'], 'tls');
    expect(diff['ipv6'], isFalse);
  });

  testWidgets('search finds settings by both RU and EN names and shows empty message when nothing matches', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // In RU locale: search by RU word, EN word, and nonsense word.
    final ruForm = await KeyFormHarness.open(tester, keyFormKeys['full']!);
    ruForm.session.open(const KeySectionsPage());
    await tester.pumpAndSettle();

    final searchEditable = find.descendant(
      of: find.byKey(const ValueKey('key-settings-search')),
      matching: find.byType(EditableText),
    );

    await tester.enterText(searchEditable, 'пауза');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('key-search-result-pause')), findsOneWidget);

    await tester.enterText(searchEditable, 'keepalive');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('key-search-result-keepalive')), findsOneWidget);

    await tester.enterText(searchEditable, 'padding');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('key-search-result-pad-tech')), findsOneWidget);

    await tester.enterText(searchEditable, 'zzzzzz-not-a-setting');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('key-search-empty')), findsOneWidget);
    expect(find.text('Ничего не нашлось. Попробуй другое слово'), findsOneWidget);

    // In EN locale: search by Russian word and nonsense word.
    final enForm = await KeyFormHarness.open(tester, keyFormKeys['full']!, locale: const Locale('en'));
    enForm.session.open(const KeySectionsPage());
    await tester.pumpAndSettle();

    final enSearch = find.descendant(
      of: find.byKey(const ValueKey('key-settings-search')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(enSearch, 'ротация');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('key-search-result-rotation')), findsOneWidget);

    await tester.enterText(enSearch, 'zzzzzz-not-a-setting');
    await tester.pumpAndSettle();
    expect(find.text('Nothing found. Try another word'), findsOneWidget);
  });

  testWidgets('pool shows shape-not-measured warning, error badge propagates to home, and P2P greys incompatible rows', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // 1. Shape warning in pool section.
    final form = await KeyFormHarness.open(tester, keyFormKeys['xmux_limits']!);
    form.session.jump(const KeySectionPage(KeySection.pool));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('key-shape-not-measured')), findsOneWidget);
    expect(find.text('Форма трафика с твоими числами не измерялась'), findsOneWidget);

    // 2. Normal key shows P2P as disabled «только у ключа дома».
    form.session.jump(const KeySectionsPage());
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('key-section-p2p')),
        matching: find.text('только у ключа дома'),
      ),
      findsOneWidget,
    );

    // 3. P2P key greys out NineLives, CatTail, and Rotation with reason.
    final p2pForm = await KeyFormHarness.open(tester, keyFormKeys['ninelives']!, isP2p: true);
    p2pForm.session.jump(const KeySectionPage(KeySection.nineLives));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('key-row-xhttp-path')),
        matching: find.text('Не действует: ключ дома (P2P)'),
      ),
      findsOneWidget,
    );
    p2pForm.session.jump(const KeySectionPage(KeySection.catTail));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('key-row-cattail')),
        matching: find.text('Не действует: ключ дома (P2P)'),
      ),
      findsOneWidget,
    );
    p2pForm.session.jump(const KeySectionPage(KeySection.rotation));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('key-row-rotation')),
        matching: find.text('Не действует: ключ дома (P2P)'),
      ),
      findsOneWidget,
    );

    // 4. Error in a section marks BOTH «Все настройки ключа» on home and the section row.
    final errSession = KeyFormSession();
    addTearDown(errSession.dispose);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: Localization.supportedLocales,
        localizationsDelegates: Localization.localizationDelegates,
        theme: AppTheme(ThemePalette.light).data,
        home: Scaffold(
          body: ServerDetailsScope.forTest(
            data: keyFormKeys['connect']!,
            routingProfiles: keyFormProfiles,
            fieldErrors: [
              PresentationField(
                fieldName: PresentationFieldName.ipAddress,
                code: PresentationFieldExceptionCode.fieldWrongValue,
              ),
            ],
            child: SingleChildScrollView(child: ServerDetailsForm(session: errSession)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byKey(const ValueKey('key-all-settings-row')), matching: find.text('Есть ошибка')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('key-all-settings-row')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byKey(const ValueKey('key-section-access')), matching: find.text('Есть ошибка')),
      findsOneWidget,
    );
  });

  testWidgets('subscription key asks override dialog once and offers Restore from subscription', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final form = await KeyFormHarness.open(tester, keyFormKeys['subscription']!);

    expect(find.text('Подписка «Семейная»'), findsOneWidget);

    // Editing bypass opens SubscriptionOverrideDialog.
    await tester.tap(find.byKey(const ValueKey('key-row-antidpi')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('key-option-antidpi-0')));
    await tester.pumpAndSettle();
    expect(find.byType(SubscriptionOverrideDialog), findsOneWidget);

    Navigator.of(tester.element(find.byType(SubscriptionOverrideDialog))).pop(true);
    await tester.pumpAndSettle();

    // «Вернуть как в подписке» is available in «Все настройки ключа».
    form.session.open(const KeySectionsPage());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('key-restore-subscription')), findsOneWidget);
    expect(find.text('Вернуть как в подписке'), findsOneWidget);
  });

  testWidgets('dispose releases KeyFormSession, controllers, and widget State without leaks across 8 opens', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // EditableTextState.initState awaits SystemChannels.processText; in
    // flutter_test an unmocked channel leaves the async frame pending forever,
    // pinning the RenderObject tree through LayerLink._DebugSize.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.processText,
      (_) async => const <String, String>{},
    );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.processText,
        null,
      ),
    );

    final undisposed = <Object, String>{};
    void onAlloc(ObjectEvent event) {
      if (event is ObjectCreated) {
        final name = '${event.object.runtimeType}';
        if (name == 'KeyFormSession' ||
            name == 'ServerDetailsController' ||
            name == 'TextEditingController' ||
            name == 'FocusNode' ||
            name == 'FocusScopeNode' ||
            name == 'ScrollController') {
          undisposed[event.object] = name;
        }
      } else if (event is ObjectDisposed) {
        undisposed.remove(event.object);
      }
    }

    FlutterMemoryAllocations.instance.addListener(onAlloc);
    addTearDown(() => FlutterMemoryAllocations.instance.removeListener(onAlloc));

    final repo = OneServerRepository(keyFormKeys['full']!);
    await tester.pumpWidget(
      DependencyScope(
        dependenciesFactory: _Deps(),
        repositoryFactory: _Repos(repo),
        child: MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: Localization.supportedLocales,
          localizationsDelegates: Localization.localizationDelegates,
          theme: AppTheme(ThemePalette.light).data,
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const ServerDetailsPopUp(serverId: '1')),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final baseline = Map<Object, String>.from(undisposed);
    final formRefs = <WeakReference<State>>[];
    final viewRefs = <WeakReference<State>>[];
    final scopeRefs = <WeakReference<State>>[];

    for (var i = 0; i < 8; i++) {
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      formRefs.add(WeakReference(tester.state(find.byType(ServerDetailsForm))));
      viewRefs.add(WeakReference(tester.state(find.byType(ServerDetailsView))));
      scopeRefs.add(WeakReference(tester.state(find.byType(ServerDetailsScope))));

      // Navigate into sections, type in search, then pop the route cleanly.
      await tester.tap(find.byKey(const ValueKey('key-all-settings-row')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('key-settings-search')), matching: find.byType(EditableText)),
        'sni',
      );
      await tester.pumpAndSettle();

      Navigator.of(tester.element(find.byType(ServerDetailsView))).pop();
      await tester.pumpAndSettle();
    }

    final leakedObjects = undisposed.entries.where((e) => !baseline.containsKey(e.key)).map((e) => e.value).toList();
    expect(leakedObjects, isEmpty, reason: 'Undisposed controllers/notifiers after closing key form: $leakedObjects');

    _forceGc();
    final fRet = formRefs.where((r) => r.target != null).length;
    final vRet = viewRefs.where((r) => r.target != null).length;
    final sRet = scopeRefs.where((r) => r.target != null).length;
    debugPrint('RETAINED after 8 push/pop: form=$fRet/8, view=$vRet/8, scope=$sRet/8');
    expect(fRet, 0, reason: 'ServerDetailsForm State retained after close ($fRet/8, view=$vRet/8, scope=$sRet/8)');
    expect(vRet, 0, reason: 'ServerDetailsView State retained after close');
    expect(sRet, 0, reason: 'ServerDetailsScope State retained after close');
  });

  testWidgets('StateConsumer subscribes only once across dependency updates and unsubscribes cleanly', (tester) async {
    final controller = _CounterController();
    addTearDown(controller.dispose);

    Widget buildWithScale(double scale) => MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: StateConsumer<_CounterController, int>(
          controller: controller,
          builder: (context, value, _) {
            MediaQuery.of(context);
            return Text('$value');
          },
        ),
      ),
    );

    await tester.pumpWidget(buildWithScale(1.0));
    expect(controller.subscriberCount, 1);

    await tester.pumpWidget(buildWithScale(1.2));
    await tester.pumpWidget(buildWithScale(1.4));
    expect(controller.subscriberCount, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(controller.subscriberCount, 0);
  });

  testWidgets('CustomTextField detaches onChanged closure on dispose so parent State is collected', (tester) async {
    final refs = <WeakReference<State>>[];
    for (var i = 0; i < 4; i++) {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: AppTheme(ThemePalette.light).data,
          home: Scaffold(
            body: _ParentWithField(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      refs.add(WeakReference(tester.state(find.byType(_ParentWithField))));
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    _forceGc();

    expect(refs.where((r) => r.target != null).length, 0);
  });
}

class _ParentWithField extends StatefulWidget {
  @override
  State<_ParentWithField> createState() => _ParentWithFieldState();
}

class _ParentWithFieldState extends State<_ParentWithField> {
  String _text = '';

  @override
  Widget build(BuildContext context) => CustomTextField(
    value: _text,
    label: 'Field',
    onChanged: (value) => setState(() => _text = value),
  );
}
