import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/router/deeplink/deep_link_source.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/common/utils/qr_import.dart';
import 'package:trusttunnel/data/model/subscription_data.dart';
import 'package:trusttunnel/data/repository/deep_link_repository.dart';
import 'package:trusttunnel/feature/app/app_keys.dart';
import 'package:trusttunnel/feature/deep_link/deep_link_scope.dart';
import 'package:trusttunnel/feature/server/servers/widget/import_link_dialog.dart';

class _Source extends DeepLinkSource {
  final initial = Completer<Uri?>();
  Uri? _link;
  @override
  Uri? get link => _link;
  @override
  Future<Uri?> getInitialLink() => initial.future;
  void emit(Uri uri) {
    _link = uri;
    notifyListeners();
  }
}

class _FakeDeepLinkRepo implements DeepLinkRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAppLinks implements AppLinks {
  _FakeAppLinks(this._initialLink);

  final Uri? _initialLink;
  final StreamController<Uri> _controller = StreamController<Uri>.broadcast();

  @override
  Future<Uri?> getInitialLink() async => _initialLink;

  @override
  Stream<Uri> get uriLinkStream => _controller.stream;

  Future<void> dispose() => _controller.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('ImportLinkDialog accepts one-time subscription code link', (tester) async {
    Object? popped;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: Localization.supportedLocales,
        localizationsDelegates: Localization.localizationDelegates,
        theme: AppTheme(ThemePalette.light).data,
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                popped = await showDialog<Object>(
                  context: context,
                  builder: (_) => ImportLinkDialog(repository: _FakeDeepLinkRepo()),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextFormField),
      'cattunnel://subscription?code=abc123&base=https%3A%2F%2Fsub.example.org',
    );
    await tester.tap(find.text('Импорт'));
    await tester.pumpAndSettle();

    expect(popped, isA<QrImportSubscriptionCode>());
    final code = popped! as QrImportSubscriptionCode;
    expect(code.code, 'abc123');
    expect(code.base, 'https://sub.example.org');
  });

  testWidgets('ImportLinkDialog accepts subscription share link', (tester) async {
    Object? popped;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: Localization.supportedLocales,
        localizationsDelegates: Localization.localizationDelegates,
        theme: AppTheme(ThemePalette.light).data,
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                popped = await showDialog<Object>(
                  context: context,
                  builder: (_) => ImportLinkDialog(repository: _FakeDeepLinkRepo()),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextFormField),
      'cattunnel://subscription?url=https%3A%2F%2Fsub.example.org%2Ffeed&name=Home',
    );
    await tester.tap(find.text('Импорт'));
    await tester.pumpAndSettle();

    expect(popped, isA<SubscriptionData>());
    final sub = popped! as SubscriptionData;
    expect(sub.name, 'Home');
    expect(sub.url, 'https://sub.example.org/feed');
  });

  testWidgets('DeepLinkScope reads file:// .cattunnel directly on desktop without Android MethodChannel', (
    tester,
  ) async {
    final dir = await tester.runAsync(() => Directory.systemTemp.createTemp('ct_issue_'));
    addTearDown(() => dir!.deleteSync(recursive: true));

    final algorithm = Ed25519();
    final pair = await algorithm.newKeyPair();
    final public = await pair.extractPublicKey();
    final payload = utf8.encode(
      jsonEncode({
        'code': 'win-code',
        'base': ['https://example.org'],
      }),
    );
    final signature = await algorithm.sign(payload, keyPair: pair);
    final raw = jsonEncode({
      'payload': base64.encode(payload),
      'sig': base64.encode(signature.bytes),
      'key': base64.encode(public.bytes),
    });
    final file = File('${dir!.path}/invite.cattunnel');
    await tester.runAsync(() => file.writeAsString(raw));

    final source = _Source()..initial.complete(null);
    var calls = 0;
    String? gotCode;
    String? gotBase;
    await tester.pumpWidget(
      DeepLinkScope(
        source: source,
        repository: _FakeDeepLinkRepo(),
        exchangeCode: (code, base) async {
          calls++;
          gotCode = code;
          gotBase = base;
        },
        child: MaterialApp(
          navigatorKey: appNavigatorKey,
          scaffoldMessengerKey: appMessengerKey,
          localizationsDelegates: Localization.localizationDelegates,
          supportedLocales: Localization.supportedLocales,
          locale: const Locale('en'),
          home: const Scaffold(body: Text('home')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      source.emit(Uri.file(file.path));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    expect(calls, 0);
    expect(find.text('Add subscription?'), findsOneWidget);
    expect(find.text('example.org'), findsOneWidget);
    await tester.tap(find.text('Add'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(gotCode, 'win-code');
    expect(gotBase, 'https://example.org');
    expect(find.text('Subscription added'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  test('parseDesktopDeepLinkArg converts Windows .cattunnel paths and ignores unrelated args', () {
    final driveUri = parseDesktopDeepLinkArg(
      r'C:\Users\Alice\Downloads\invite.cattunnel',
      isWindows: true,
    );
    expect(driveUri, isNotNull);
    expect(driveUri!.scheme, 'file');
    expect(driveUri.toFilePath(windows: true), r'C:\Users\Alice\Downloads\invite.cattunnel');

    final unicodeUri = parseDesktopDeepLinkArg(
      r'C:\Users\Иван Петров\Downloads\my key.CATTUNNEL',
      isWindows: true,
    );
    expect(unicodeUri, isNotNull);
    expect(unicodeUri!.scheme, 'file');
    expect(unicodeUri.toFilePath(windows: true), r'C:\Users\Иван Петров\Downloads\my key.CATTUNNEL');

    final uncUri = parseDesktopDeepLinkArg(
      r'\\fileserver\share\invite.cattunnel',
      isWindows: true,
    );
    expect(uncUri, isNotNull);
    expect(uncUri!.scheme, 'file');
    expect(uncUri.host, 'fileserver');
    expect(uncUri.toFilePath(windows: true), r'\\fileserver\share\invite.cattunnel');

    expect(
      parseDesktopDeepLinkArg('cattunnel://subscription?code=abc&base=https%3A%2F%2Fsub.example.org', isWindows: true)
          ?.scheme,
      'cattunnel',
    );
    expect(parseDesktopDeepLinkArg('tt://server', isWindows: true)?.scheme, 'tt');
    expect(parseDesktopDeepLinkArg('file:///C:/Users/Alice/invite.cattunnel', isWindows: true)?.scheme, 'file');

    expect(parseDesktopDeepLinkArg('', isWindows: true), isNull);
    expect(parseDesktopDeepLinkArg('--send-ctrl-c', isWindows: true), isNull);
    expect(parseDesktopDeepLinkArg(r'C:\Users\Alice\notes.txt', isWindows: true), isNull);
    expect(parseDesktopDeepLinkArg('file:///C:/Users/Alice/notes.txt', isWindows: true), isNull);
    expect(parseDesktopDeepLinkArg('https://example.org', isWindows: true), isNull);
  });

  test('AppLinksSource falls back to Windows .cattunnel initial arg when app_links returns null', () async {
    final prevPlatform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final fakeLinks = _FakeAppLinks(null);
    final source = AppLinksSource(
      fakeLinks,
      initialArgs: [r'C:\Users\Alice\Downloads\invite.cattunnel'],
    );
    addTearDown(() async {
      source.dispose();
      await fakeLinks.dispose();
      debugDefaultTargetPlatformOverride = prevPlatform;
    });

    final link = await source.getInitialLink();
    expect(link, isNotNull);
    expect(link!.scheme, 'file');
    expect(link.toFilePath(windows: true), r'C:\Users\Alice\Downloads\invite.cattunnel');
  });

  test('AppLinksSource prefers app_links initial link over initialArgs', () async {
    final prevPlatform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final expected = Uri.parse('cattunnel://subscription?code=direct&base=https%3A%2F%2Fsub.example.org');
    final fakeLinks = _FakeAppLinks(expected);
    final source = AppLinksSource(
      fakeLinks,
      initialArgs: [r'C:\Users\Alice\Downloads\invite.cattunnel'],
    );
    addTearDown(() async {
      source.dispose();
      await fakeLinks.dispose();
      debugDefaultTargetPlatformOverride = prevPlatform;
    });

    expect(await source.getInitialLink(), expected);
  });
}
