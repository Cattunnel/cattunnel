import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

class CozySceneLayer {
  final String file;
  final double depth;

  const CozySceneLayer({required this.file, required this.depth});

  factory CozySceneLayer.fromJson(Map<String, dynamic> json) => CozySceneLayer(
    file: json['file'] as String,
    depth: (json['depth'] as num).toDouble(),
  );
}

class CozyScene {
  final String id;
  final String category;
  final String titleRu;
  final String titleEn;
  final double focusX;
  final double focusY;
  final String preview;
  final List<CozySceneLayer> layers;

  const CozyScene({
    required this.id,
    required this.category,
    required this.titleRu,
    required this.titleEn,
    required this.focusX,
    required this.focusY,
    required this.preview,
    required this.layers,
  });

  Alignment get focus => Alignment((focusX * 2 - 1).clamp(-1.0, 1.0), (focusY * 2 - 1).clamp(-1.0, 1.0));

  String titleForLocale(Locale locale) => locale.languageCode == 'ru' ? titleRu : titleEn;

  factory CozyScene.fromJson(Map<String, dynamic> json) => CozyScene(
    id: json['id'] as String,
    category: json['category'] as String,
    titleRu: json['titleRu'] as String,
    titleEn: json['titleEn'] as String,
    focusX: (json['focusX'] as num).toDouble(),
    focusY: (json['focusY'] as num).toDouble(),
    preview: json['preview'] as String,
    layers: [
      for (final raw in json['layers'] as List<dynamic>) CozySceneLayer.fromJson(raw as Map<String, dynamic>),
    ],
  );
}

/// Manages bundled background scene metadata and the local on-device copy of
/// the user's own photo. User file paths and names are never logged or stored.
abstract final class CozyBackgroundStore {
  static const catalogAsset = 'assets/backgrounds/catalog.json';
  static const customDirName = 'cozy_bg';
  static const maxCustomLongSide = 2048;
  static const customJpegQuality = 85;

  static List<CozyScene>? _cachedCatalog;

  static Future<List<CozyScene>> loadCatalog({String? rawJson}) async {
    if (rawJson == null && _cachedCatalog != null) return _cachedCatalog!;
    final text = rawJson ?? await rootBundle.loadString(catalogAsset);
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    final scenes = [
      for (final raw in decoded['scenes'] as List<dynamic>) CozyScene.fromJson(raw as Map<String, dynamic>),
    ];
    if (rawJson == null) _cachedCatalog = scenes;

    return scenes;
  }

  static Future<CozyScene?> findScene(String id) async {
    if (id.isEmpty) return null;
    final scenes = await loadCatalog();
    for (final s in scenes) {
      if (s.id == id) return s;
    }

    return null;
  }

  @visibleForTesting
  static void debugClearCatalogCache() => _cachedCatalog = null;

  static Future<Directory> customDirectory({Directory? supportDir}) async {
    final base = supportDir ?? await getApplicationSupportDirectory();

    return Directory('${base.path}${Platform.pathSeparator}$customDirName');
  }

  static File customFileIn(Directory baseDir, int version) =>
      File('${baseDir.path}${Platform.pathSeparator}$customDirName${Platform.pathSeparator}custom_$version.jpg');

  static Future<File?> resolveCustomFile(int version, {Directory? supportDir}) async {
    if (version <= 0) return null;
    final base = supportDir ?? await getApplicationSupportDirectory();
    final file = customFileIn(base, version);

    return await file.exists() ? file : null;
  }

  /// Decodes raw image bytes, applies EXIF orientation, downscales so the long
  /// side is at most [maxLongSide], and encodes as JPEG. Runs cleanly inside an
  /// isolate so the UI stays responsive.
  static Uint8List processPhotoBytes(
    Uint8List bytes, {
    int maxLongSide = maxCustomLongSide,
    int quality = customJpegQuality,
  }) {
    img.Image? decoded;
    try {
      decoded = img.decodeImage(bytes);
    } on Object {
      throw const FormatException('Unsupported or corrupted image');
    }
    if (decoded == null) {
      throw const FormatException('Unsupported or corrupted image');
    }
    var oriented = img.bakeOrientation(decoded);
    final longSide = math.max(oriented.width, oriented.height);
    if (longSide > maxLongSide) {
      final scale = maxLongSide / longSide;
      final newW = math.max(1, (oriented.width * scale).round());
      final newH = math.max(1, (oriented.height * scale).round());
      oriented = img.copyResize(oriented, width: newW, height: newH, interpolation: img.Interpolation.linear);
    }

    return Uint8List.fromList(img.encodeJpg(oriented, quality: quality));
  }

  /// Processes [bytes] in a background isolate, writes `custom_<nextVersion>.jpg`
  /// into app support storage, and removes any older `custom_*.jpg` copies.
  static Future<File> saveCustomPhoto(
    Uint8List bytes, {
    required int nextVersion,
    Directory? supportDir,
    bool useIsolate = true,
  }) async {
    final processed = useIsolate ? await Isolate.run(() => processPhotoBytes(bytes)) : processPhotoBytes(bytes);
    final dir = await customDirectory(supportDir: supportDir);
    await dir.create(recursive: true);

    final targetName = 'custom_$nextVersion.jpg';
    final target = File('${dir.path}${Platform.pathSeparator}$targetName');
    final tmp = File('${dir.path}${Platform.pathSeparator}.tmp_$targetName');
    await tmp.writeAsBytes(processed, flush: true);
    await tmp.rename(target.path);

    // Delete older custom copies after the new file is safely on disk.
    await _deleteOtherCopies(dir, keepName: targetName);

    return target;
  }

  /// Deletes all saved custom photo copies from app support storage.
  static Future<void> clearCustomFiles({Directory? supportDir}) async {
    final dir = await customDirectory(supportDir: supportDir);
    if (!await dir.exists()) return;
    await _deleteOtherCopies(dir, keepName: null);
  }

  static Future<void> _deleteOtherCopies(Directory dir, {required String? keepName}) async {
    try {
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (name == keepName) continue;
        if (name.startsWith('custom_') || name.startsWith('.tmp_custom_')) {
          try {
            await entity.delete();
          } on FileSystemException {
            // Best-effort cleanup of stale copies.
          }
        }
      }
    } on FileSystemException {
      // Directory may be unavailable or empty.
    }
  }
}
