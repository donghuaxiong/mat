import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../platform/photo_platform.dart';
import 'export_variant.dart';
import 'frame_renderer.dart';
import 'models.dart';
import 'preset_exchange.dart';
import 'watermark_tokens.dart';
import 'brand_assets.dart';

class PhotoEntry {
  PhotoEntry(this.source, this.thumb, this.palette);
  final PhotoData source;
  final ui.Image thumb;
  final List<ui.Color> palette;
  final Map<PhotoField, String> _edits = {};
  ui.Image? preview;
  MarkPoint? markPoint;
  ({String signature, String subtitle})? markText;
  String? templateOverride;

  PhotoData get displayed => _edits.isEmpty ? source : source.withEdits(_edits);
  void edit(PhotoField field, String? value) {
    if (value == null) {
      _edits.remove(field);
    } else {
      _edits[field] = value;
    }
  }

  Map<PhotoField, String> get manualFields => Map.unmodifiable(_edits);

  PhotoEntry previewSnapshot() =>
      PhotoEntry(displayed, thumb.clone(), List.unmodifiable(palette));

  void dispose() {
    thumb.dispose();
    preview?.dispose();
  }
}

class Workspace extends ChangeNotifier {
  Workspace(this.platform);
  final PhotoPlatform platform;
  final FrameRenderer _renderer = const FrameRenderer();
  static const maxPhotos = 1024;
  final List<PhotoEntry> photos = [];
  final Set<PhotoEntry> _marked = {};
  final List<SavedStyle> presets = [];
  final List<SavedLogo> savedLogos = [];
  List<ExportVariant> _exportVariants = ExportVariant.defaults;
  List<ExportVariant> get exportVariants => _exportVariants;
  final Set<String> favoriteTemplates = {};
  final List<String> recentTemplates = [];
  final Map<String, String> importFailures = {};
  WorkspaceView view = WorkspaceView.list;
  Appearance appearance = Appearance.system;
  FrameStyle style = const FrameStyle();
  ui.Image? logo;
  PhotoEntry? _brandSecondary, _xpanMiddle, _xpanBottom;
  bool _xpanFor(PhotoEntry primary) {
    final candidate = editableStyleFor(primary);
    return candidate.border &&
        candidate.template is BrandWatermarkTemplate &&
        (candidate.template as BrandWatermarkTemplate).requiresThirdPhoto;
  }

  PhotoEntry? _availableCompanion(PhotoEntry primary, PhotoEntry? other) =>
      other != null &&
          photos.contains(other) &&
          other.source.path != primary.source.path
      ? other
      : null;

  PhotoEntry? brandSecondaryFor(PhotoEntry primary) => _availableCompanion(
    primary,
    _xpanFor(primary) ? _xpanMiddle : _brandSecondary,
  );

  PhotoEntry? brandThirdFor(PhotoEntry primary) {
    if (!_xpanFor(primary)) return null;
    final bottom = _availableCompanion(primary, _xpanBottom);
    return bottom?.source.path == _xpanMiddle?.source.path ? null : bottom;
  }

  void setBrandSecondary(PhotoEntry? entry) {
    final primary = current;
    if (busy ||
        primary == null ||
        entry != null && _availableCompanion(primary, entry) == null) {
      return;
    }
    if (_xpanFor(primary)) {
      if (entry != null && entry.source.path == _xpanBottom?.source.path) {
        return;
      }
      _xpanMiddle = entry;
    } else {
      _brandSecondary = entry;
    }
    original = false;
    _update();
  }

  void setBrandThird(PhotoEntry? entry) {
    final primary = current;
    if (busy ||
        primary == null ||
        !_xpanFor(primary) ||
        entry != null &&
            (_availableCompanion(primary, entry) == null ||
                entry.source.path == _xpanMiddle?.source.path)) {
      return;
    }
    _xpanBottom = entry;
    original = false;
    _update();
  }

  void swapXpanCompanions() {
    final primary = current;
    if (busy ||
        primary == null ||
        !_xpanFor(primary) ||
        brandSecondaryFor(primary) == null ||
        brandThirdFor(primary) == null) {
      return;
    }
    final previous = _xpanMiddle;
    _xpanMiddle = _xpanBottom;
    _xpanBottom = previous;
    original = false;
    _update();
  }

  bool triptychFor(PhotoEntry entry) => _xpanFor(entry);

  String status = '等待导入照片';
  bool original = false;
  bool importing = false;
  bool _expanding = false;
  bool _choosingPhotos = false;
  int selection = -1;
  JobProgress? progress;
  ExportReport? lastReport;
  bool _dead = false;
  int _logoVersion = 0;
  int _avatarVersion = 0;
  bool _cancel = false;
  bool _prefsChanged = false;
  Future<void> _prefsTail = Future.value();
  bool _prefsScheduled = false, _prefsDirty = false;
  PhotoEntry? _previewPending;
  final List<PhotoEntry> _previewOrder = [];

  PhotoEntry? get current =>
      selection >= 0 && selection < photos.length ? photos[selection] : null;
  bool get currentNeedsSecondPhoto {
    final entry = current;
    final value = entry == null ? style : editableStyleFor(entry);
    final template = value.template;
    return value.border &&
        template is BrandWatermarkTemplate &&
        template.requiresSecondPhoto;
  }

  bool get currentNeedsThirdPhoto => current != null && _xpanFor(current!);
  bool brandInputsReady(PhotoEntry primary) {
    final value = editableStyleFor(primary);
    final t = value.template;
    return !value.border ||
        t is! BrandWatermarkTemplate ||
        ((!t.requiresSecondPhoto || brandSecondaryFor(primary) != null) &&
            (!t.requiresThirdPhoto || brandThirdFor(primary) != null));
  }

  bool get canExport =>
      photos.isNotEmpty &&
      style.active &&
      !busy &&
      current != null &&
      brandInputsReady(current!);
  bool get busy =>
      importing || _expanding || _choosingPhotos || progress != null;
  int get markedCount => _marked.length;
  List<PhotoEntry> get markedPhotos => [
    for (final photo in photos)
      if (_marked.contains(photo)) photo,
  ];
  bool isMarked(PhotoEntry photo) => _marked.contains(photo);

  void toggleMarked(PhotoEntry photo) {
    if (busy || !photos.contains(photo)) return;
    if (!_marked.remove(photo)) _marked.add(photo);
    _update();
  }

  void markBatch(bool value) {
    if (busy) return;
    _marked.clear();
    if (value) _marked.addAll(photos);
    _update();
  }

  Future<void> restore() async {
    try {
      final saved = parsePreferences(await platform.readPreferences());
      if (_dead || _prefsChanged) return;
      view = WorkspaceView.values.firstWhere(
        (m) => m.name == saved['view'],
        orElse: () => WorkspaceView.list,
      );
      appearance = Appearance.values.firstWhere(
        (m) => m.name == saved['appearance'],
        orElse: () => Appearance.system,
      );
      for (final item in (saved['presets'] as List? ?? []).take(24)) {
        try {
          presets.add(SavedStyle.fromJson((item as Map).cast()));
        } catch (_) {}
      }
      final favorites = saved['favoriteTemplates'];
      if (favorites is List) {
        for (final t in FrameTemplate.all) {
          if (favorites.contains(t.id)) favoriteTemplates.add(t.id);
        }
      }
      final recent = saved['recentTemplates'];
      if (recent is List) {
        for (final id in recent.whereType<String>().take(12)) {
          if (FrameTemplate.all.any((t) => t.id == id) &&
              !recentTemplates.contains(id)) {
            recentTemplates.add(id);
          }
        }
      }
      final variants = saved['exportVariants'];
      if (variants is List && variants.length <= ExportVariant.limit) {
        try {
          final restored = [
            for (final entry in variants)
              ExportVariant.fromJson((entry as Map).cast()),
          ];
          if (ExportVariant.acceptable(restored)) {
            _exportVariants = List.unmodifiable(restored);
          }
        } catch (_) {
          // Malformed recipes never prevent restoring other preferences.
        }
      }
      final library = saved['savedLogos'];
      if (library is List) {
        var bytes = 0;
        for (final row in library.take(12)) {
          try {
            final item = SavedLogo.fromJson((row as Map).cast());
            if (bytes + item.bytes.length > 2 * 1024 * 1024) continue;
            if (savedLogos.any((e) => e.name == item.name)) continue;
            bytes += item.bytes.length;
            savedLogos.add(item);
          } catch (_) {}
        }
      }
      _update();
    } catch (_) {
      // No UI state or source file access depends on persisted preferences.
    }
  }

  Future<void> _persist() {
    if (_dead) return Future.value();
    _prefsChanged = true;
    _prefsDirty = true;
    if (_prefsScheduled) return _prefsTail;
    _prefsScheduled = true;
    _prefsTail = _prefsTail
        .then((_) async {
          do {
            _prefsDirty = false;
            // Serialize at execution, not at every rapid UI event. At most one
            // large preferences payload is live while a native atomic write runs.
            final state = jsonEncode({
              'version': 1,
              'view': view.name,
              'appearance': appearance.name,
              'presets': presets.map((p) => p.toJson()).toList(),
              'favoriteTemplates': favoriteTemplates.toList(),
              'recentTemplates': recentTemplates.toList(),
              'savedLogos': savedLogos.map((e) => e.toJson()).toList(),
              'exportVariants': _exportVariants.map((e) => e.toJson()).toList(),
            });
            try {
              await platform.writePreferences(state);
            } catch (e) {
              note('偏好保存失败：${stringifyError(e)}');
            }
          } while (_prefsDirty);
        })
        .whenComplete(() => _prefsScheduled = false);
    return _prefsTail;
  }

  void setView(WorkspaceView value) {
    if (view == value) return;
    view = value;
    _update();
    unawaited(_persist());
  }

  void toggleFavorite(String id) {
    if (!FrameTemplate.all.any((t) => t.id == id)) return;
    if (!favoriteTemplates.remove(id)) favoriteTemplates.add(id);
    _update();
    unawaited(_persist());
  }

  void setAppearance(Appearance value) {
    if (appearance == value) return;
    appearance = value;
    _update();
    unawaited(_persist());
  }

  void setOriginal(bool value) {
    original = value;
    _update();
  }

  void note(String value) {
    status = value;
    _update();
  }

  void _update() {
    if (!_dead) notifyListeners();
  }

  Future<void> chooseAndImport({bool markNew = false}) async {
    if (busy || _dead) return;
    _choosingPhotos = true;
    _update();
    List<String> paths = const [];
    Object? failure;
    try {
      paths = await platform.choosePhotos();
    } catch (e) {
      failure = e;
    } finally {
      _choosingPhotos = false;
    }
    if (_dead) return;
    if (failure != null) {
      note(stringifyError(failure));
    } else if (paths.isEmpty) {
      _update();
    } else {
      await import(paths, markNew: markNew);
    }
  }

  Future<void> importFiles(List<String> paths) async {
    if (paths.isEmpty || busy || _dead) return;
    final adapter = platform;
    _expanding = true;
    note('正在查找照片…');
    List<String> files = const [];
    Object? failure;
    try {
      files = await adapter.expandPhotoInputs(paths);
    } catch (e) {
      failure = e;
    } finally {
      _expanding = false;
    }
    if (_dead) return;
    if (failure != null) {
      note('无法读取要导入的文件：${stringifyError(failure)}');
    } else if (files.isEmpty) {
      note('没有找到支持的照片');
    } else {
      await import(files);
    }
  }

  Future<void> import(List<String> paths, {bool markNew = false}) async {
    if (paths.isEmpty || busy || _dead) return;
    importing = true;
    importFailures.clear();
    final existing = photos.map((p) => p.source.path).toSet();
    var added = 0;
    var duplicates = 0;
    note('正在读取照片…');
    try {
      for (final (position, path) in paths.indexed) {
        if (_dead) return;
        if (existing.contains(path)) {
          duplicates++;
          continue;
        }
        if (photos.length >= maxPhotos) {
          importFailures[path] = '批次最多保留 $maxPhotos 张照片，请先移出部分照片';
          continue;
        }
        note('正在读取 ${position + 1} / ${paths.length} · 已加入 $added 张');
        ui.Image? thumb;
        try {
          final photo = await platform.inspect(path);
          thumb = await platform.decode(path, maxEdge: 260);
          final palette = await paletteFrom(thumb);
          if (_dead) break;
          final entry = PhotoEntry(photo, thumb, palette);
          thumb = null;
          photos.add(entry);
          if (markNew) _marked.add(entry);
          existing.add(path);
          added++;
          if (selection < 0) select(0);
          _update();
        } catch (e) {
          importFailures[path] = stringifyError(e);
        } finally {
          thumb?.dispose();
        }
      }
    } finally {
      importing = false;
      final bad = importFailures.length;
      note(
        '已加入 $added 张${duplicates == 0 ? '' : ' · 已跳过 $duplicates 张重复'}${bad == 0 ? '' : ' · $bad 张读取失败'}',
      );
      _requestPreview();
    }
  }

  void select(int index) {
    if (index < 0 || index >= photos.length || _dead) return;
    selection = index;
    _update();
    _requestPreview();
  }

  void step(int delta) {
    if (photos.isNotEmpty) {
      select((selection + delta).clamp(0, photos.length - 1));
    }
  }

  void removeCurrent() {
    final p = current;
    if (busy || _dead || p == null) return;
    photos.removeAt(selection);
    if (_brandSecondary == p) _brandSecondary = null;
    if (_xpanMiddle == p) _xpanMiddle = null;
    if (_xpanBottom == p) _xpanBottom = null;
    _marked.remove(p);
    _retire(p);
    selection = photos.isEmpty ? -1 : selection.clamp(0, photos.length - 1);
    if (photos.isEmpty) original = false;
    note('已移出 ${p.source.filename} · 原文件未改变');
    _requestPreview();
  }

  void clearBatch() {
    if (busy || _dead || photos.isEmpty) return;
    for (final p in photos) {
      _retire(p);
    }
    photos.clear();
    _brandSecondary = _xpanMiddle = _xpanBottom = null;
    _marked.clear();
    importFailures.clear();
    lastReport = null;
    selection = -1;
    original = false;
    note('已清空批次 · 原文件未改变');
  }

  void _retire(PhotoEntry p) {
    _previewOrder.remove(p);
    SchedulerBinding.instance.addPostFrameCallback((_) => p.dispose());
  }

  void _requestPreview() {
    final p = current;
    if (_dead || busy || p == null) return;
    if (p.preview != null) {
      _previewOrder.remove(p);
      _previewOrder.add(p);
      return;
    }
    if (_previewPending == null) unawaited(_ensurePreview(p));
  }

  Future<void> _ensurePreview(PhotoEntry p) async {
    _previewPending = p;
    try {
      final decoded = await platform.decode(p.source.path, maxEdge: 1440);
      if (_dead || !photos.contains(p)) {
        decoded.dispose();
        return;
      }
      p.preview = decoded;
      _previewOrder.add(p);
      while (_previewOrder.length > 3) {
        final victim = _previewOrder.firstWhere((e) => e != current);
        _previewOrder.remove(victim);
        final old = victim.preview;
        victim.preview = null;
        _disposeAfterFrame(old);
      }
      _update();
    } catch (e) {
      if (current == p) note('大图读取失败，暂显示缩略图：${stringifyError(e)}');
    } finally {
      _previewPending = null;
      if (current != p) _requestPreview();
    }
  }

  void setStyle(FrameStyle value) {
    style = value;
    original = false;
    _update();
  }

  FrameStyle editableStyleFor(PhotoEntry entry) {
    final base = entry.templateOverride == null
        ? style
        : style.copyWith(templateId: entry.templateOverride);
    final mark = style.markLayout;
    final point = entry.markPoint;
    final positioned = mark != null && point != null
        ? base.copyWith(markLayout: mark.copyWith(point: point))
        : base;
    final text = entry.markText;
    return text == null
        ? positioned
        : positioned.copyWith(
            signature: text.signature,
            subtitle: text.subtitle,
          );
  }

  FrameStyle styleFor(PhotoEntry entry, {int? ordinal}) {
    final raw = editableStyleFor(entry);
    if (!containsWatermarkTokens(raw)) return raw;
    return resolveWatermarkTokens(
      raw,
      entry.displayed,
      ordinal ?? photos.indexOf(entry) + 1,
    );
  }

  void syncCurrent({
    required bool text,
    required bool position,
    required bool fields,
    bool template = false,
    bool markedOnly = false,
  }) {
    final entry = current;
    final targets = markedOnly ? markedPhotos : photos;
    if (entry == null ||
        photos.length < 2 ||
        targets.isEmpty ||
        busy ||
        !(text || position || fields || template)) {
      return;
    }
    final from = editableStyleFor(entry);
    final everyPhoto = !markedOnly || targets.length == photos.length;
    if (text && everyPhoto) {
      style = style.copyWith(
        signature: from.signature,
        subtitle: from.subtitle,
      );
    }
    if (position && everyPhoto && from.markLayout != null) {
      style = style.copyWith(markLayout: from.markLayout);
    }
    if (template && everyPhoto) {
      style = style.copyWith(templateId: from.templateId);
    }
    final overrides = entry.manualFields;
    for (final target in targets) {
      if (text) {
        target.markText = everyPhoto
            ? null
            : (signature: from.signature, subtitle: from.subtitle);
      }
      if (position && from.markLayout != null) {
        target.markPoint = everyPhoto ? null : from.markLayout!.point;
      }
      if (template) {
        target.templateOverride = everyPhoto ? null : from.templateId;
      }
      if (fields) {
        for (final e in overrides.entries) {
          target.edit(e.key, e.value);
        }
      }
    }
    original = false;
    note('已将选定设置应用到 ${targets.length} 张 · 原照片未改变');
  }

  void setCurrentTemplateException(bool value) {
    final entry = current;
    if (entry == null || busy) return;
    entry.templateOverride = value
        ? entry.templateOverride ?? style.templateId
        : null;
    original = false;
    _update();
  }

  void setCurrentTextException(bool value) {
    final entry = current;
    if (entry == null) return;
    entry.markText = value
        ? entry.markText ??
              (signature: style.signature, subtitle: style.subtitle)
        : null;
    original = false;
    _update();
  }

  void setWatermarkText({String? signature, String? subtitle}) {
    final entry = current;
    final text = entry?.markText;
    if (text == null) {
      setStyle(style.copyWith(signature: signature, subtitle: subtitle));
      return;
    }
    entry!.markText = (
      signature: signature ?? text.signature,
      subtitle: subtitle ?? text.subtitle,
    );
    original = false;
    _update();
  }

  void setCurrentMarkException(bool value) {
    final entry = current;
    final mark = style.markLayout;
    if (entry == null || mark == null || busy) return;
    entry.markPoint = value ? entry.markPoint ?? mark.point : null;
    original = false;
    _update();
  }

  void moveCurrentMark(MarkPoint point) {
    final entry = current;
    final mark = style.markLayout;
    if (entry == null || mark == null || busy) return;
    if (entry.markPoint != null) {
      entry.markPoint = point;
      _update();
    } else {
      setStyle(style.copyWith(markLayout: mark.copyWith(point: point)));
    }
  }

  void useTemplate(String id) {
    if (!FrameTemplate.all.any((t) => t.id == id)) return;
    final recentChanged =
        recentTemplates.isEmpty || recentTemplates.first != id;
    if (recentChanged) {
      recentTemplates.remove(id);
      recentTemplates.insert(0, id);
      if (recentTemplates.length > 12) recentTemplates.removeLast();
    }
    final entry = current;
    if (entry != null && entry.templateOverride != null) {
      entry.templateOverride = id;
      original = false;
      _update();
    } else {
      setStyle(style.copyWith(templateId: id, clearSolid: true));
    }
    if (recentChanged) unawaited(_persist());
  }

  void editCurrent(PhotoField f, String? value) {
    current?.edit(f, value);
    original = false;
    _update();
  }

  Future<void> pickLogo() async {
    try {
      final path = await platform.chooseLogo();
      if (path == null) return;
      final file = File(path);
      if (!path.toLowerCase().endsWith('.png') ||
          await file.length() > SavedLogo.maxBytes) {
        throw const FormatException('请选择不超过 1 MB 的 PNG 标识');
      }
      final reader = await file.open();
      final Uint8List bytes;
      try {
        bytes = await reader.read(SavedLogo.maxBytes + 1);
      } finally {
        await reader.close();
      }
      await _setLogo(bytes);
    } catch (e) {
      note('标识导入失败：${stringifyError(e)}');
    }
  }

  Future<void> pickAvatar() async {
    if (busy) return;
    final request = ++_avatarVersion;
    try {
      final path = await platform.chooseLogo();
      if (path == null || _dead || request != _avatarVersion) return;
      final file = File(path);
      if (!path.toLowerCase().endsWith('.png') ||
          await file.length() > SavedLogo.maxBytes) {
        throw const FormatException('请选择不超过 1 MB 的头像 PNG');
      }
      final reader = await file.open();
      final Uint8List bytes;
      try {
        bytes = await reader.read(SavedLogo.maxBytes + 1);
      } finally {
        await reader.close();
      }
      await BrandAssets.instance.loadAvatar(bytes);
      if (_dead || busy || request != _avatarVersion) return;
      setStyle(
        style.copyWith(
          personalBrand: style.personalBrand.copyWith(avatar: bytes),
        ),
      );
    } catch (e) {
      if (!_dead) note('头像导入失败：${stringifyError(e)}');
    }
  }

  void clearAvatar() {
    if (busy) return;
    _avatarVersion++;
    setStyle(
      style.copyWith(
        personalBrand: style.personalBrand.copyWith(clearAvatar: true),
      ),
    );
  }

  Future<void> _setLogo(Uint8List? bytes) async {
    final request = ++_logoVersion;
    final decoded = bytes == null ? null : await decodeLogo(bytes);
    if (_dead || request != _logoVersion) {
      decoded?.dispose();
      return;
    }
    final old = logo;
    logo = decoded;
    style = style.copyWith(logo: bytes, removeLogo: bytes == null);
    original = false;
    _update();
    _disposeAfterFrame(old);
  }

  void clearLogo() {
    unawaited(_setLogo(null));
  }

  Future<void> saveCurrentLogo(String name) async {
    final b = style.logo;
    final label = name.trim();
    if (b == null || label.isEmpty || label.length > 40) return;
    final rest = savedLogos.where((e) => e.name != label).toList();
    if (rest.length >= 12 ||
        b.length + rest.fold<int>(0, (sum, e) => sum + e.bytes.length) >
            2 * 1024 * 1024) {
      note('标识库空间不足，请先移除不再使用的标识');
      return;
    }
    savedLogos
      ..clear()
      ..add(SavedLogo(label, Uint8List.fromList(b)))
      ..addAll(rest);
    note('已保存标识「$label」');
    await _persist();
  }

  Future<void> useSavedLogo(SavedLogo item) async {
    try {
      await _setLogo(Uint8List.fromList(item.bytes));
    } catch (e) {
      note('无法读取已保存的标识：${stringifyError(e)}');
    }
  }

  Future<void> removeSavedLogo(SavedLogo item) async {
    if (!savedLogos.remove(item)) return;
    _update();
    await _persist();
  }

  static const _presetLimit = 24;
  static const _presetLogoBytes = 8 * 1024 * 1024;

  bool _fitsPresets(List<SavedStyle> next) =>
      next.length <= _presetLimit &&
      next.fold<int>(
            0,
            (n, p) =>
                n +
                (p.style.logo?.length ?? 0) +
                (p.style.personalBrand.avatar?.length ?? 0),
          ) <=
          _presetLogoBytes;

  Future<void> savePreset(String name, {FrameStyle? captured}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 40) return;
    final next = [
      SavedStyle(trimmed, captured ?? style),
      ...presets.where((p) => p.name != trimmed),
    ];
    if (!_fitsPresets(next)) {
      note('我的模板库已满，请先移除不再使用的模板');
      return;
    }
    presets
      ..clear()
      ..addAll(next);
    note('已保存模板「$trimmed」');
    await _persist();
  }

  Future<void> applyPreset(SavedStyle preset) async {
    try {
      final request = ++_logoVersion;
      final bytes = preset.style.logo;
      final decoded = bytes == null ? null : await decodeLogo(bytes);
      if (_dead || request != _logoVersion) {
        decoded?.dispose();
        return;
      }
      final old = logo;
      logo = decoded;
      style = preset.style;
      original = false;
      note('已套用模板「${preset.name}」');
      _disposeAfterFrame(old);
    } catch (e) {
      note('无法应用模板：${stringifyError(e)}');
    }
  }

  Future<void> removePreset(SavedStyle preset) async {
    presets.remove(preset);
    _update();
    await _persist();
  }

  Future<void> renamePreset(SavedStyle preset, String name) async {
    final i = presets.indexOf(preset);
    final label = name.trim();
    if (i < 0 || label.isEmpty || label.length > 40 || label == preset.name) {
      return;
    }
    if (presets.any((p) => p.name == label)) {
      note('已有同名模板，未覆盖');
      return;
    }
    presets[i] = SavedStyle(label, preset.style);
    note('已重命名模板「$label」');
    await _persist();
  }

  Future<void> duplicatePreset(SavedStyle preset) async {
    if (!presets.contains(preset)) return;
    final copy = SavedStyle(
      _uniquePresetName(preset.name, keepOriginal: false),
      preset.style,
    );
    final next = [copy, ...presets];
    if (!_fitsPresets(next)) {
      note('我的模板库已满，未复制模板');
      return;
    }
    presets.insert(0, copy);
    note('已复制为「${copy.name}」');
    await _persist();
  }

  String _uniquePresetName(String label, {bool keepOriginal = true}) {
    if (keepOriginal && !presets.any((e) => e.name == label)) return label;
    for (var i = 1; ; i++) {
      final suffix = ' (${i + 1})';
      final bare = label.length + suffix.length <= 40
          ? label
          : label.substring(0, 40 - suffix.length);
      final name = '$bare$suffix';
      if (!presets.any((e) => e.name == name)) return name;
    }
  }

  Future<(int, List<String>)> importPresets(List<String> paths) async {
    var count = 0;
    final errors = <String>[];
    for (final p in paths.take(_presetLimit)) {
      if (_dead) break;
      try {
        final imported = await readTemplateFile(p);
        final label = _uniquePresetName(imported.name);
        final saved = SavedStyle(label, imported.style);
        if (!_fitsPresets([saved, ...presets])) {
          throw const FormatException('模板库空间不足；未覆盖已有模板');
        }
        if (_dead) break;
        presets.insert(0, saved);
        count++;
      } catch (e) {
        errors.add(
          '${p.split(Platform.pathSeparator).last}：${stringifyError(e)}',
        );
      }
    }
    if (paths.length > _presetLimit) errors.add('一次最多导入 $_presetLimit 个模板');
    if (!_dead && count > 0) {
      note('已导入 $count 个模板');
      await _persist();
    }
    return (count, errors);
  }

  void cancelExport() {
    final p = progress;
    if (p == null) return;
    _cancel = true;
    progress = JobProgress(
      total: p.total,
      done: p.done,
      current: p.current,
      cancelRequested: true,
    );
    note('正在取消；已完成文件将保留');
  }

  Future<ExportReport> export(
    List<PhotoEntry> selection,
    ExportOptions options,
  ) => _exportBatch(selection, [options]);

  Future<ExportReport> exportMultiple(
    List<PhotoEntry> selection, {
    required List<ExportVariant> variants,
    required String directory,
    String? filenameStem,
  }) {
    if (!ExportVariant.acceptable(variants)) {
      throw ArgumentError('请检查输出规格或文件名后缀');
    }
    return _exportBatch(selection, [
      for (final variant in variants)
        variant.at(directory, filenameStem: filenameStem),
    ], remember: variants);
  }

  Future<ExportReport> _exportBatch(
    List<PhotoEntry> selection,
    List<ExportOptions> outputs, {
    List<ExportVariant>? remember,
  }) async {
    if (_dead || busy || selection.isEmpty || !style.active) {
      throw StateError('没有可导出的任务');
    }
    final ordinals = {for (final (i, p) in photos.indexed) p: i + 1};
    if (selection.any((photo) => !ordinals.containsKey(photo))) {
      throw StateError('照片列表已改变，请重新选择导出范围');
    }
    if (selection.length > 1 && selection.any(_xpanFor)) {
      throw StateError('索尼三片展页一次只导出一个组合，请选择“仅当前”');
    }
    final jobs = [
      for (final entry in selection)
        (
          entry.displayed,
          entry.palette,
          styleFor(entry, ordinal: ordinals[entry]),
          brandSecondaryFor(entry)?.displayed,
          brandThirdFor(entry)?.displayed,
        ),
    ];
    final multi = outputs.length > 1;
    final variants = [
      for (final output in outputs)
        ExportVariantResult(
          multi
              ? '${output.format.label} · ${output.filenameSuffix}'
              : output.format.label,
          jobs.length,
        ),
    ];
    final total = jobs.length * outputs.length;
    var done = 0;
    final exportLogo = logo?.clone();
    _cancel = false;
    final report = ExportReport(
      outputs.first.directory,
      variants: List.unmodifiable(variants),
    );
    progress = JobProgress(total: total);
    note('正在准备批量导出…');
    try {
      if (remember != null) {
        _exportVariants = List.unmodifiable(remember);
        unawaited(_persist());
      }
      photosLoop:
      for (final (index, job) in jobs.indexed) {
        if (_cancel || _dead) break;
        final (photo, palette, renderStyle, secondarySnapshot, thirdSnapshot) =
            job;
        FrameGeometry? geometry;
        ui.Image? input;
        final companionCache = <int, (int?, ui.Image)>{};
        int? cachedEdge;
        Future<ui.Image> companion(
          PhotoData source,
          ui.Rect? slot,
          int? maxEdge,
          int role,
        ) async {
          final cap = slot?.longestSide.ceil() ?? maxEdge;
          final edge = cap == null || maxEdge == null
              ? cap ?? maxEdge
              : (cap < maxEdge ? cap : maxEdge);
          final cached = companionCache[role];
          if (cached != null && cached.$1 == edge) return cached.$2;
          final latest = await platform.inspect(source.path);
          if (latest.width != source.width || latest.height != source.height) {
            throw StateError('第${role == 2 ? '二' : '三'}张照片尺寸已改变，请重新导入');
          }
          companionCache.remove(role)?.$2.dispose();
          final loaded = await platform.decode(source.path, maxEdge: edge);
          companionCache[role] = (edge, loaded);
          return loaded;
        }

        var dimensionsChecked = false;
        // Keep one primary, at most one explicitly selected secondary, and one output.
        try {
          for (final (variantIndex, options) in outputs.indexed) {
            if (_cancel || _dead) break photosLoop;
            final variant = variants[variantIndex];
            final current = multi
                ? '${photo.filename} · ${variant.label}'
                : photo.filename;
            progress = JobProgress(total: total, done: done, current: current);
            note('正在导出 ${done + 1} / $total · $current');
            ui.Image? output;
            try {
              final maxLongEdge = options.maxLongEdge;
              final frame = geometry ??= FrameGeometry.resolve(
                photo,
                renderStyle,
                secondaryPhoto: secondarySnapshot,
                thirdPhoto: thirdSnapshot,
              );
              final brand = renderStyle.template;
              final needsSecond =
                  brand is BrandWatermarkTemplate &&
                  brand.requiresSecondPhoto &&
                  renderStyle.border;
              final needsThird =
                  renderStyle.border &&
                  brand is BrandWatermarkTemplate &&
                  brand.requiresThirdPhoto;
              if (needsThird &&
                  (secondarySnapshot == null ||
                      thirdSnapshot == null ||
                      {
                            photo.path,
                            secondarySnapshot.path,
                            thirdSnapshot.path,
                          }.length !=
                          3)) {
                throw StateError('索尼三片展页需要三张不同照片，请选择中段和底段');
              }
              if (needsSecond &&
                  (secondarySnapshot == null ||
                      secondarySnapshot.path == photo.path)) {
                throw StateError('此品牌模板需要两张不同照片，请在检查器选择第二张照片');
              }
              if (!frame.supportsOutput(maxLongEdge)) {
                throw StateError('成片尺寸超出处理上限，请改用原比例或减小边框');
              }
              int? decodeEdge = maxLongEdge;
              if (frame.cameraShell != null ||
                  brand is BrandWatermarkTemplate &&
                      (brand.cameraPage || brand.requiresThirdPhoto)) {
                final sourceLongest = photo.width > photo.height
                    ? photo.width
                    : photo.height;
                final cap = frame.photo.longestSide.ceil();
                if (cap > 0 &&
                    cap < sourceLongest &&
                    (decodeEdge == null || cap < decodeEdge)) {
                  decodeEdge = cap;
                }
              }
              if (decodeEdge != null && !dimensionsChecked) {
                final latest = await platform.inspect(photo.path);
                if (latest.width != photo.width ||
                    latest.height != photo.height) {
                  throw StateError('原照片尺寸已改变，请重新导入');
                }
                dimensionsChecked = true;
              }
              if (_cancel || _dead) break photosLoop;
              if (input == null || cachedEdge != decodeEdge) {
                input?.dispose();
                input = null;
                input = await platform.decode(photo.path, maxEdge: decodeEdge);
                cachedEdge = decodeEdge;
              }
              if (_cancel || _dead) break photosLoop;
              if (decodeEdge == null &&
                  (input.width != photo.width ||
                      input.height != photo.height)) {
                throw StateError('原照片尺寸已改变，请重新导入');
              }
              final secondaryInput = needsSecond
                  ? await companion(
                      secondarySnapshot!,
                      frame.secondaryPhoto,
                      maxLongEdge,
                      2,
                    )
                  : null;
              if (_cancel || _dead) break photosLoop;
              final thirdInput = needsThird
                  ? await companion(
                      thirdSnapshot!,
                      frame.thirdPhoto,
                      maxLongEdge,
                      3,
                    )
                  : null;
              if (_cancel || _dead) break photosLoop;
              output = await _renderer.render(
                image: input,
                photo: photo,
                style: renderStyle,
                palette: palette,
                logo: exportLogo,
                flatten: options.format.flatten,
                maxLongEdge: maxLongEdge,
                secondaryImage: secondaryInput,
                thirdImage: thirdInput,
                thirdPhoto: needsThird ? thirdSnapshot : null,
                secondaryPhoto: needsSecond ? secondarySnapshot : null,
              );
              if (_cancel || _dead) break photosLoop;
              final chosenName = options.filenameStem?.trim();
              final target =
                  chosenName == null || chosenName.isEmpty || jobs.length == 1
                  ? options
                  : options.withName(
                      '$chosenName-${(index + 1).toString().padLeft(3, '0')}',
                    );
              report.files.add(
                await platform.write(
                  image: output,
                  photo: photo,
                  options: needsSecond ? target.withoutMetadata() : target,
                ),
              );
              variant.succeeded++;
            } catch (e) {
              if (_cancel || _dead) break photosLoop;
              variant.failed++;
              final key = multi
                  ? '${photo.path}〔${variant.label}〕'
                  : photo.path;
              report.failures[key] = stringifyError(e);
            } finally {
              output?.dispose();
            }
            done++;
            progress = JobProgress(
              total: total,
              done: done,
              current: current,
              cancelRequested: _cancel,
            );
            _update();
            await Future<void>.delayed(Duration.zero);
          }
        } finally {
          input?.dispose();
          for (final cached in companionCache.values) {
            cached.$2.dispose();
          }
        }
      }
    } finally {
      exportLogo?.dispose();
      report.cancelled = _cancel || _dead;
      progress = null;
      lastReport = report;
      final unit = multi ? '个文件' : '张';
      note(
        '${report.cancelled ? '已取消' : '导出结束'} · 成功 ${report.files.length} $unit · 失败 ${report.failures.length} $unit',
      );
      _requestPreview();
    }
    return report;
  }

  void _disposeAfterFrame(ui.Image? image) {
    if (image == null) return;
    SchedulerBinding.instance.addPostFrameCallback((_) => image.dispose());
  }

  @override
  void dispose() {
    _dead = true;
    for (final p in photos) {
      p.dispose();
    }
    logo?.dispose();
    super.dispose();
  }
}
