import 'dart:async';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Parses a desktop command-line argument into a deep-link [Uri].
///
/// On Windows, `app_links` rejects drive paths like `C:\...\invite.cattunnel`
/// because a single drive letter does not match its `^([a-z][a-z0-9+.-]+):`
/// scheme regex. Only supported schemes and `.cattunnel` files are accepted so
/// unrelated flags are ignored.
Uri? parseDesktopDeepLinkArg(String arg, {bool? isWindows}) {
  final trimmed = arg.trim();
  if (trimmed.isEmpty) return null;

  final lower = trimmed.toLowerCase();
  if (lower.startsWith('cattunnel://') || lower.startsWith('tt://')) {
    return Uri.tryParse(trimmed);
  }
  if (lower.startsWith('file://')) {
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.path.toLowerCase().endsWith('.cattunnel')) {
      return uri;
    }
    return null;
  }
  if (lower.endsWith('.cattunnel')) {
    final windows = isWindows ?? Platform.isWindows;
    if (windows) {
      final isAbsolute = RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(trimmed) || trimmed.startsWith(r'\\');
      if (isAbsolute) {
        return Uri.file(trimmed, windows: true);
      }
      return Uri.file(File(trimmed).absolute.path, windows: Platform.isWindows);
    }
    return Uri.file(File(trimmed).absolute.path);
  }
  return null;
}

abstract class DeepLinkSource with ChangeNotifier {
  Uri? get link;

  Future<Uri?> getInitialLink();
}

/// Android deep-link source backed by [CatTunnelActivity]'s silent
/// `cattunnel/deep_links` channel so raw `tt://` URIs (which carry login and
/// password) are never logged to logcat by `com.llfbandit.app_links`.
class AndroidDeepLinkSource extends DeepLinkSource {
  static const MethodChannel _channel = MethodChannel('cattunnel/deep_links');

  Uri? _link;

  AndroidDeepLinkSource() {
    _channel.setMethodCallHandler(_handleCall);
  }

  Future<void> _handleCall(MethodCall call) async {
    if (call.method != 'onLink') return;
    final raw = call.arguments as String?;
    final parsed = raw != null && raw.isNotEmpty ? Uri.tryParse(raw) : null;
    if (parsed == null) return;
    _link = parsed;
    notifyListeners();
  }

  @override
  Uri? get link => _link;

  @override
  Future<Uri?> getInitialLink() async {
    final raw = await _channel.invokeMethod<String>('getInitialLink');
    if (raw == null || raw.isEmpty) return null;
    return Uri.tryParse(raw);
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }
}

class AppLinksSource extends DeepLinkSource {
  final AppLinks appLinks;
  final List<String> initialArgs;

  AppLinksSource(this.appLinks, {this.initialArgs = const []}) {
    _subscription = appLinks.uriLinkStream.listen((link) {
      _link = link;
      notifyListeners();
    });
  }
  late StreamSubscription<Uri> _subscription;

  Uri? _link;

  @override
  Uri? get link => _link;

  @override
  Future<Uri?> getInitialLink() async {
    final initial = await appLinks.getInitialLink();
    if (initial != null) return initial;
    final isDesktop =
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS;
    if (isDesktop && initialArgs.length == 1) {
      return parseDesktopDeepLinkArg(
        initialArgs.single,
        isWindows: defaultTargetPlatform == TargetPlatform.windows,
      );
    }
    return null;
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
