import 'dart:async';
import 'dart:io';

import 'package:adguard_logger/adguard_logger.dart';
import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/router/deeplink/deep_link_source.dart';
import 'package:trusttunnel/common/utils/device_issue_file.dart';
import 'package:trusttunnel/common/utils/subscription_share_link.dart';
import 'package:trusttunnel/data/domain/subscription_code_exchange.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/repository/deep_link_repository.dart';
import 'package:trusttunnel/feature/app/app_keys.dart';
import 'package:trusttunnel/feature/deep_link/controller/deep_link_controller.dart';
import 'package:trusttunnel/feature/subscriptions/widgets/confirm_subscription_import_dialog.dart';

/// {@template deep_link_scope}
/// DeepLinkScope widget.
/// {@endtemplate}
class DeepLinkScope extends StatefulWidget {
  const DeepLinkScope({
    required this.child,
    super.key,
    this.source,
    this.repository,
    this.exchangeCode,
    this.initialArgs = const [],
  });

  /// The widget below this widget in the tree.
  final Widget child;
  final DeepLinkSource? source;
  final DeepLinkRepository? repository;
  final Future<void> Function(String code, String base)? exchangeCode;
  final List<String> initialArgs;

  @override
  State<DeepLinkScope> createState() => _DeepLinkScopeState();

  static _InheritedDeepLinkScope? maybeOf(BuildContext context, {bool listen = true}) => listen
      ? context.dependOnInheritedWidgetOfExactType<_InheritedDeepLinkScope>()
      : context.getElementForInheritedWidgetOfExactType<_InheritedDeepLinkScope>()?.widget as _InheritedDeepLinkScope?;

  static _InheritedDeepLinkScope of(BuildContext context, {bool listen = true}) =>
      maybeOf(context, listen: listen) ?? _notFoundInheritedWidgetOfExactType();

  static Never _notFoundInheritedWidgetOfExactType() => throw ArgumentError(
    'Out of scope, not found inherited widget '
        'a _InheritedDeepLinkScope of the exact type',
    'out_of_scope',
  );
}

/// State for widget DeepLinkScope.
class _DeepLinkScopeState extends State<DeepLinkScope> {
  static const int _maxMessageFrames = 50;

  late final DeepLinkSource _deepLinkSource;
  late final DeepLinkController _controller;
  Uri? _lastStreamLink;
  Uri? _initialLink;
  final Set<String> _exchanging = {};
  bool _confirmOpen = false;
  final ValueNotifier<ServerData?> _serverData = ValueNotifier(null);

  @override
  void initState() {
    super.initState();
    _deepLinkSource =
        widget.source ??
        (defaultTargetPlatform == TargetPlatform.android
            ? AndroidDeepLinkSource()
            : AppLinksSource(AppLinks(), initialArgs: widget.initialArgs));
    _controller = DeepLinkController(
      repository: widget.repository ?? context.repositoryFactory.deepLinkRepository,
    );
    _deepLinkSource.addListener(_onDeepLinkReceived);
    unawaited(_readInitialLink());
    _controller.addListener(_updateServerData);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _serverData,
    builder: (_, updatedData, child) => _InheritedDeepLinkScope(
      deepLinkData: updatedData,
      child: child!,
    ),
    child: widget.child,
  );

  void _updateServerData() {
    if (_serverData.value != _controller.state.parsedData) {
      _serverData.value = _controller.state.parsedData;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _serverData.value = null;
      });
    }
  }

  Future<void> _readInitialLink() async {
    try {
      final link = await _deepLinkSource.getInitialLink();
      _initialLink = link;
      if (mounted && link != null && link != _lastStreamLink) await _handleLink(link);
    } on Object catch (e, st) {
      _linkError(e, st);
    }
  }

  void _onDeepLinkReceived() {
    final link = _deepLinkSource.link;
    _lastStreamLink = link;
    if (link == _initialLink) return;
    if (link != null) unawaited(_handleLink(link));
  }

  Future<void> _handleLink(Uri link) async {
    try {
      if (defaultTargetPlatform != TargetPlatform.android &&
          defaultTargetPlatform != TargetPlatform.iOS &&
          widget.source == null) {
        await context.dependencyFactory.appWindowController.showMainWindow();
      }
      if (!mounted) return;
      if (link.scheme == 'content' || link.scheme == 'file') {
        final raw = await _readIssueFile(link);
        final issue = raw == null ? null : await DeviceIssueFile.tryParse(raw);
        if (issue == null) throw const FormatException('Invalid issue file');
        final bases = issue.base
            .where(
              (base) =>
                  SubscriptionShareLink.tryDecodeCode(
                    Uri(
                      scheme: 'cattunnel',
                      host: 'subscription',
                      queryParameters: {
                        'code': issue.code,
                        'base': base,
                      },
                    ).toString(),
                  ) !=
                  null,
            )
            .toList();
        if (bases.isEmpty) throw const FormatException('Missing HTTPS base');
        await _exchangeSubscriptionCode(issue.code, bases.first);
        return;
      }
      final codeLink = SubscriptionShareLink.tryDecodeCode(link.toString());
      if (codeLink != null) {
        await _exchangeSubscriptionCode(codeLink.code, codeLink.base);
      } else if (link.scheme == 'cattunnel' && link.queryParameters.containsKey('code')) {
        throw const FormatException('Invalid subscription code link');
      } else {
        _controller.onDeepLinkReceived(link);
      }
    } on Object catch (e, st) {
      _linkError(e, st);
    }
  }

  static const int _maxIssueFileBytes = 64 * 1024;

  static Future<String?> _readIssueFile(Uri link) async {
    final isDesktop = defaultTargetPlatform != TargetPlatform.android && defaultTargetPlatform != TargetPlatform.iOS;
    if (isDesktop && link.scheme == 'file') {
      final file = File.fromUri(link);
      if (await file.length() > _maxIssueFileBytes) {
        throw const FormatException('Issue file is too large');
      }
      return file.readAsString();
    }

    return const MethodChannel('cattunnel/issue_file').invokeMethod<String>(
      'read',
      link.toString(),
    );
  }

  Future<void> _exchangeSubscriptionCode(String code, String base) async {
    final token = '$base\n$code';
    if (_confirmOpen || !_exchanging.add(token)) return;
    _confirmOpen = true;
    var dialogClosed = false;
    try {
      final navContext = await _waitForNavigatorContext();
      if (navContext == null || !mounted || !navContext.mounted) {
        logger.logInfo('Subscription link confirmation dropped: navigator not ready', additionalTags: ['deep_link']);
        return;
      }
      final confirmed = await confirmSubscriptionImport(navContext, base: base);
      _confirmOpen = false;
      dialogClosed = true;
      if (!confirmed || !mounted) {
        return;
      }
      if (widget.exchangeCode case final exchange?) {
        await exchange(code, base);
      } else {
        await exchangeSubscriptionCode(
          syncService: context.dependencyFactory.subscriptionSyncService,
          repository: context.repositoryFactory.subscriptionRepository,
          code: code,
          base: base,
        );
      }
      _message(true);
    } on Object catch (e, st) {
      _linkError(e, st);
    } finally {
      if (!dialogClosed) _confirmOpen = false;
      _exchanging.remove(token);
    }
  }

  Future<BuildContext?> _waitForNavigatorContext() async {
    for (var attempt = 0; attempt <= _maxMessageFrames; attempt++) {
      if (!mounted) return null;
      final navContext = appNavigatorKey.currentContext;
      if (navContext != null && navContext.mounted) {
        return navContext;
      }
      final completer = Completer<void>();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!completer.isCompleted) completer.complete();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
      await completer.future;
    }

    return null;
  }

  void _linkError(Object error, StackTrace stack) {
    // Codes, subscription URLs and server error bodies never enter the log/UI.
    logger.logError('Subscription link failed (${error.runtimeType})', additionalTags: ['deep_link']);
    _message(false);
  }

  void _message(bool success, {int attempts = 0}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final messenger = appMessengerKey.currentState;
      if (messenger == null) {
        // The messenger never showed up: give it a few frames, then discard,
        // so the retry loop cannot run forever.
        if (attempts >= _maxMessageFrames) {
          logger.logInfo(
            'Subscription link message dropped after $attempts frames (passed: $success)',
            additionalTags: ['deep_link'],
          );
          return;
        }
        _message(success, attempts: attempts + 1);
        return;
      }
      final ln = Localization.of(messenger.context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            success ? ln.subscriptionLinkAdded : ln.subscriptionLinkFailed,
          ),
        ),
      );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _serverData.dispose();
    _controller.dispose();
    _deepLinkSource.dispose();
    super.dispose();
  }
}

class _InheritedDeepLinkScope extends InheritedWidget {
  const _InheritedDeepLinkScope({
    required this.deepLinkData,
    required super.child,
  });

  final ServerData? deepLinkData;

  @override
  bool updateShouldNotify(covariant _InheritedDeepLinkScope oldWidget) => deepLinkData != oldWidget.deepLinkData;
}
