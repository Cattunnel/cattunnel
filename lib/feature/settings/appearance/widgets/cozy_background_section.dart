import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/appearance_preferences.dart';
import 'package:trusttunnel/common/theme/cozy_background_store.dart';

/// Injectable file picker / storage hooks so widget tests can verify the UI
/// without touching OS file dialogs or real app-support directories.
typedef PhotoBytePicker = Future<Uint8List?> Function();

/// Settings -> Appearance -> Background (shown only for `AppStyle.cozy`).
///
/// Offers «Без фона» (default), one chip per catalog category that has at least
/// one bundled scene («Природа», «Япония», ...), and «Своё фото» (stored locally
/// on device, oriented by EXIF, resized to <=2048 px, never logged or sent).
class CozyBackgroundSection extends StatefulWidget {
  final SharedPreferences preferences;
  final PhotoBytePicker? pickPhotoBytes;
  final Directory? supportDirOverride;
  final List<CozyScene>? scenesOverride;

  const CozyBackgroundSection({
    super.key,
    required this.preferences,
    this.pickPhotoBytes,
    this.supportDirOverride,
    this.scenesOverride,
  });

  @override
  State<CozyBackgroundSection> createState() => _CozyBackgroundSectionState();
}

/// Chip order and labels of the scene categories; a category the app does not
/// know yet still shows, under its catalog id, after these.
const _categoryOrder = ['nature', 'japan', 'anime', 'sky', 'water'];

String _categoryLabel(BuildContext context, String category) => switch (category) {
  'nature' => context.ln.appearanceBgNature,
  'japan' => context.ln.appearanceBgJapan,
  'sky' => context.ln.appearanceBgSky,
  _ => category,
};

// Catalog categories are lowercase ids, so these two never collide with one.
const _tabNone = '#none';
const _tabCustom = '#custom';

class _CozyBackgroundSectionState extends State<CozyBackgroundSection> {
  List<CozyScene> _scenes = const [];
  bool _processing = false;
  /// [_tabNone], [_tabCustom] or a scene category.
  String? _manualTab;

  @override
  void initState() {
    super.initState();
    if (widget.scenesOverride != null) {
      _scenes = widget.scenesOverride!;
    } else {
      unawaited(_loadScenes());
    }
  }

  Future<void> _loadScenes() async {
    try {
      final loaded = await CozyBackgroundStore.loadCatalog();
      if (mounted) setState(() => _scenes = loaded);
    } on Object {
      // Keep list empty if catalog cannot be read.
    }
  }

  String _activeTab() {
    if (_manualTab != null) return _manualTab!;
    return switch (AppearancePreferences.cozyBackgroundKind.value) {
      CozyBackgroundKind.none => _tabNone,
      CozyBackgroundKind.scene => _categoryOf(AppearancePreferences.cozyBackgroundScene.value) ?? _tabNone,
      CozyBackgroundKind.custom => _tabCustom,
    };
  }

  String? _categoryOf(String sceneId) {
    for (final scene in _scenes) {
      if (scene.id == sceneId) return scene.category;
    }

    return null;
  }

  List<String> get _categories {
    final present = {for (final scene in _scenes) scene.category};

    return [
      ..._categoryOrder.where(present.contains),
      ...present.where((c) => !_categoryOrder.contains(c)),
    ];
  }

  List<CozyScene> _scenesOf(String category) => _scenes.where((s) => s.category == category).toList();

  Future<Uint8List?> _defaultPickPhotoBytes() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    if (result == null || result.files.isEmpty) return null;
    final picked = result.files.first;
    if (picked.bytes != null) return picked.bytes;
    final path = picked.path;
    if (path == null || path.isEmpty) return null;

    return File(path).readAsBytes();
  }

  Future<void> _selectNone() async {
    setState(() => _manualTab = _tabNone);
    await AppearancePreferences.setCozyBackgroundNone(widget.preferences);
  }

  Future<void> _selectScene(String sceneId) async {
    setState(() => _manualTab = _categoryOf(sceneId) ?? _tabNone);
    await AppearancePreferences.setCozyBackgroundScene(widget.preferences, sceneId);
  }

  Future<void> _chooseCustomPhoto() async {
    if (_processing) return;
    setState(() {
      _manualTab = _tabCustom;
      _processing = true;
    });
    try {
      final bytes = await (widget.pickPhotoBytes ?? _defaultPickPhotoBytes)();
      if (bytes == null) return;
      final nextVersion = AppearancePreferences.cozyBackgroundCustomVersion.value + 1;
      await CozyBackgroundStore.saveCustomPhoto(
        bytes,
        nextVersion: nextVersion,
        supportDir: widget.supportDirOverride,
        useIsolate: widget.pickPhotoBytes == null,
      );
      await AppearancePreferences.setCozyBackgroundCustom(widget.preferences, nextVersion);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.ln.appearanceBgCustomError)),
        );
      }
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _removeCustomPhoto() async {
    if (_processing) return;
    await CozyBackgroundStore.clearCustomFiles(supportDir: widget.supportDirOverride);
    await AppearancePreferences.setCozyBackgroundNone(widget.preferences);
    if (mounted) setState(() => _manualTab = _tabNone);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppearancePreferences.cozyBackgroundListenable,
    builder: (context, _) {
        final tab = _activeTab();
        final categories = _categories;
        final tabScenes = _scenesOf(tab);
        final hasCustom =
            AppearancePreferences.cozyBackgroundKind.value == CozyBackgroundKind.custom &&
            AppearancePreferences.cozyBackgroundCustomVersion.value > 0;
        final activeSceneId = AppearancePreferences.cozyBackgroundKind.value == CozyBackgroundKind.scene
            ? AppearancePreferences.cozyBackgroundScene.value
            : '';

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(context.ln.appearanceBgNone),
                    selected: tab == _tabNone,
                    onSelected: (_) => unawaited(_selectNone()),
                  ),
                  for (final category in categories)
                    ChoiceChip(
                      label: Text(_categoryLabel(context, category)),
                      selected: tab == category,
                      onSelected: (_) {
                        setState(() => _manualTab = category);
                        final inCategory = _scenesOf(category);
                        if (_categoryOf(activeSceneId) != category && inCategory.isNotEmpty) {
                          unawaited(_selectScene(inCategory.first.id));
                        }
                      },
                    ),
                  ChoiceChip(
                    label: Text(context.ln.appearanceBgCustom),
                    selected: tab == _tabCustom,
                    onSelected: (_) => setState(() => _manualTab = _tabCustom),
                  ),
                ],
              ),
              if (tabScenes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final scene in tabScenes)
                      _ScenePreviewTile(
                        scene: scene,
                        selected: scene.id == activeSceneId,
                        onTap: () => unawaited(_selectScene(scene.id)),
                      ),
                  ],
                ),
              ],
              if (tab == _tabCustom) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _processing ? null : () => unawaited(_chooseCustomPhoto()),
                      icon: _processing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.photo_library_outlined, size: 18),
                      label: Text(_processing ? context.ln.appearanceBgProcessing : context.ln.appearanceBgChoosePhoto),
                    ),
                    if (hasCustom)
                      OutlinedButton.icon(
                        onPressed: _processing ? null : () => unawaited(_removeCustomPhoto()),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: Text(context.ln.appearanceBgRemovePhoto),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  context.ln.appearanceBgCustomHint,
                  style: context.textTheme.bodySmall?.copyWith(color: context.colors.neutralDark),
                ),
              ],
            ],
          ),
        );
      },
    );
}

class _ScenePreviewTile extends StatelessWidget {
  final CozyScene scene;
  final bool selected;
  final VoidCallback onTap;

  const _ScenePreviewTile({required this.scene, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final title = scene.titleForLocale(Localizations.localeOf(context));

    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 108,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? colors.accent : colors.neutralLight, width: selected ? 2.5 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AspectRatio(
                aspectRatio: 3 / 2,
                child: Image.asset(
                  scene.preview,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => ColoredBox(color: colors.backgroundSystem),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.bodySmall?.copyWith(
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
