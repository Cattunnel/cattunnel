import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Baked pictures of a live scene, decoded once and handed to painters.
/// [want] is called with the pictures the scene needs now; the ones no longer
/// wanted are let go, so only one time of day stays in memory.
class ScenePlates extends ChangeNotifier {
  final Map<String, _Plate> _plates = {};

  ui.Image? operator [](String asset) => _plates[asset]?.info?.image;

  bool hasAll(Iterable<String> assets) => assets.every((a) => this[a] != null);

  /// [cacheScale] below 1 decodes smaller copies for small or low-density
  /// screens; [widths] holds the pictures' own widths in pixels.
  void want(Map<String, int> widths, ImageConfiguration configuration, {double cacheScale = 1}) {
    for (final asset in _plates.keys.toList()) {
      if (!widths.containsKey(asset)) _plates.remove(asset)!.dispose();
    }
    widths.forEach((asset, width) {
      if (_plates.containsKey(asset)) return;
      final cacheWidth = (width * cacheScale).ceil();
      final ImageProvider provider = cacheScale < 1
          ? ResizeImage(AssetImage(asset), width: cacheWidth)
          : AssetImage(asset);
      _plates[asset] = _Plate(provider.resolve(configuration), notifyListeners);
    });
  }

  @override
  void dispose() {
    for (final plate in _plates.values) {
      plate.dispose();
    }
    _plates.clear();
    super.dispose();
  }
}

class _Plate {
  final ImageStream _stream;
  ImageInfo? info;
  late final ImageStreamListener _listener;

  _Plate(this._stream, VoidCallback onReady) {
    _listener = ImageStreamListener((image, synchronous) {
      info?.dispose();
      info = image;
      // Pictures from the cache come at once, while the widget is building.
      if (!synchronous) onReady();
    });
    _stream.addListener(_listener);
  }

  void dispose() {
    _stream.removeListener(_listener);
    info?.dispose();
    info = null;
  }
}
