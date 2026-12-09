import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'models.dart';
import '../platform/photo_platform.dart' show decodeLogo;

class BrandBitmap {
  const BrandBitmap(this.image, this.inkBounds, this.monochrome);
  final ui.Image image;
  final ui.Rect inkBounds;
  final bool monochrome;
}

/// Bundled assets only. Persisted IDs never become arbitrary filesystem paths.
/// One shared decode per asset; preview and export use the same bitmap.
class BrandAssets extends ChangeNotifier {
  BrandAssets._();
  static final instance = BrandAssets._();
  final _ready = <String, BrandBitmap>{};
  final _pending = <String, Future<BrandBitmap>>{};
  final _errors = <String, Object>{};
  // Weak byte keys let discarded preset/identity images be collected.
  final _avatarReady = Expando<ui.Image>('Mat identity PNG');
  final _avatarPending = Expando<Future<ui.Image>>('Mat identity decode');
  final _avatarErrors = Expando<Object>('Mat identity errors');
  ui.Image? avatarFor(FrameStyle style) {
    final bytes = _avatarBytes(style);
    return bytes == null ? null : _avatarReady[bytes];
  }

  static Uint8List? _avatarBytes(FrameStyle style) {
    final t = style.template;
    return style.watermark &&
            t is BrandWatermarkTemplate &&
            t.personal &&
            style.personalBrand.showAvatar
        ? style.personalBrand.avatar
        : null;
  }

  int revision = 0;
  BrandBitmap? bitmap(String path) => _ready[path];

  static BrandLogoAsset? logoFor(PhotoData photo, FrameStyle style) {
    if (!style.watermark || style.logo != null || style.brandLogoId == 'none') {
      return null;
    }
    final fixed = BrandCatalog.logoById(style.brandLogoId);
    if (fixed != null) return fixed;
    final template = style.template;
    if (style.autoBrandLogo ||
        (template is BrandWatermarkTemplate && template.defaultExifBrand)) {
      final brand = BrandCatalog.detectBrand(
        photo.fields[PhotoField.make],
        photo.fields[PhotoField.camera],
      );
      if (brand != null && brand.logoIds.isNotEmpty) {
        return BrandCatalog.logoById(brand.logoIds.first);
      }
    }
    // A physical camera already carries its own badges; do not stamp a second
    // automatic Logo over the controls on the original artwork.
    if (template is BrandWatermarkTemplate && template.defaultPrimaryHidden) {
      return null;
    }
    return template is BrandWatermarkTemplate
        ? BrandCatalog.logoById(template.defaultLogoId)
        : null;
  }

  static const leafPaper = 'assets/brands/decorations/leaf-paper.png';
  static const dragonBoat = 'assets/brands/decorations/dragon-boat.png';
  static const moonCake = 'assets/brands/decorations/moon-cake.png';
  static const fullMoon = 'assets/brands/decorations/full-moon.png';

  static String? festivePathFor(FrameStyle style) {
    if (!style.border || !style.watermark || style.markLayout != null) {
      return null;
    }
    if (style.template case BrandWatermarkTemplate(:final layout)) {
      if (layout == BrandWatermarkLayout.hasselbladLeafPaper) return dragonBoat;
      if (layout == BrandWatermarkLayout.sonyMidAutumnBar) {
        return switch (style.festiveIcon) {
          FestiveIcon.template || FestiveIcon.moonCake => moonCake,
          FestiveIcon.fullMoon => fullMoon,
          FestiveIcon.none => null,
        };
      }
    }
    return null;
  }

  static List<String> pathsFor(PhotoData photo, FrameStyle style) => [
    if ((style.border ? BrandCatalog.bodyByTemplate(style.templateId) : null)
        case final body?)
      body.assetPath,
    if (logoFor(photo, style) case final logo?) logo.assetPath,
    ?festivePathFor(style),
    if (style.template case BrandWatermarkTemplate(
      layout: BrandWatermarkLayout.hasselbladLeafPaper,
    ) when style.border && style.solid == null)
      leafPaper,
    if (style.template case final BrandWatermarkTemplate t) ...[
      if (style.border && t.cameraBodyTemplateId != null)
        if (BrandCatalog.bodyByTemplate(t.cameraBodyTemplateId)
            case final body?)
          body.assetPath,
      if (t.layout == BrandWatermarkLayout.dualBrandBar && style.watermark)
        if (secondaryLogoFor(style) case final extra?) extra.assetPath,
      if (t.layout != BrandWatermarkLayout.dualBrandBar &&
          style.watermark &&
          style.brandLogoId != 'none' &&
          style.logo == null)
        for (final id in t.extraLogoIds)
          if (BrandCatalog.logoById(id) case final extra?) extra.assetPath,
    ],
  ];

  static BrandLogoAsset? secondaryLogoFor(FrameStyle style) {
    final t = style.template;
    if (!style.watermark ||
        style.secondaryBrandLogoId == 'none' ||
        t is! BrandWatermarkTemplate ||
        t.layout != BrandWatermarkLayout.dualBrandBar) {
      return null;
    }
    return BrandCatalog.logoById(
      style.secondaryBrandLogoId ?? t.extraLogoIds.first,
    );
  }

  bool readyFor(PhotoData p, FrameStyle s) =>
      pathsFor(p, s).every(_ready.containsKey) &&
      (_avatarBytes(s) == null || _avatarReady[_avatarBytes(s)!] != null);
  Object? errorFor(PhotoData p, FrameStyle s) {
    final avatar = _avatarBytes(s);
    if (avatar != null && _avatarErrors[avatar] != null) {
      return _avatarErrors[avatar];
    }
    for (final path in pathsFor(p, s)) {
      if (_errors.containsKey(path)) return _errors[path];
    }
    return null;
  }

  Future<void> prepare(PhotoData photo, FrameStyle style) async {
    await Future.wait([
      ...pathsFor(photo, style).map(load),
      if (_avatarBytes(style) case final bytes?) loadAvatar(bytes),
    ]);
  }

  Future<ui.Image> loadAvatar(Uint8List bytes) {
    final ready = _avatarReady[bytes];
    if (ready != null) return Future.value(ready);
    return _avatarPending[bytes] ??= _decodeAvatar(bytes);
  }

  Future<ui.Image> _decodeAvatar(Uint8List bytes) async {
    try {
      PersonalBrandOptions.validateAvatar(bytes);
      final image = await decodeLogo(bytes);
      _avatarReady[bytes] = image;
      return image;
    } catch (e) {
      _avatarErrors[bytes] = e;
      rethrow;
    } finally {
      _avatarPending[bytes] = null;
      revision++;
      scheduleMicrotask(notifyListeners);
    }
  }

  Future<BrandBitmap> load(String path) {
    final value = _ready[path];
    // Future.wait installs its result list after registering callbacks. A
    // SynchronousFuture can invoke them before that list exists when a warm
    // composite needs both a Logo and a camera body.
    if (value != null) return Future.value(value);
    return _pending.putIfAbsent(path, () => _decode(path));
  }

  Future<BrandBitmap> _decode(String path) async {
    try {
      final data = await rootBundle.load(path);
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      late final ui.Image image;
      try {
        image = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
      var bounds = ui.Rect.fromLTWH(
        0,
        0,
        image.width.toDouble(),
        image.height.toDouble(),
      );
      var mono = true;
      var darkest = 255, lightest = 0;
      if (path.contains('/logos/') || path == moonCake || path == fullMoon) {
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        if (bytes != null) {
          var minX = image.width, minY = image.height, maxX = -1, maxY = -1;
          for (var y = 0; y < image.height; y++) {
            for (var x = 0; x < image.width; x++) {
              final i = (y * image.width + x) * 4;
              if (bytes.getUint8(i + 3) <= 8) continue;
              if (bytes.getUint8(i + 3) >= 200) {
                final tone =
                    (bytes.getUint8(i) +
                        bytes.getUint8(i + 1) +
                        bytes.getUint8(i + 2)) ~/
                    3;
                if (tone < darkest) darkest = tone;
                if (tone > lightest) lightest = tone;
              }
              if (x < minX) minX = x;
              if (y < minY) minY = y;
              if (x > maxX) maxX = x;
              if (y > maxY) maxY = y;
              if ((bytes.getUint8(i) - bytes.getUint8(i + 1)).abs() > 12 ||
                  (bytes.getUint8(i + 1) - bytes.getUint8(i + 2)).abs() > 12) {
                mono = false;
              }
            }
          }
          if (maxX >= minX && maxY >= minY) {
            bounds = ui.Rect.fromLTRB(
              minX.toDouble(),
              minY.toDouble(),
              maxX + 1.0,
              maxY + 1.0,
            );
          }
        }
      }
      // Black/white circular badges contain white *opaque* lettering. A flat
      // srcIn tint would erase the H/lettering and turn them into solid discs.
      // Dark anti-aliased wordmarks may contain gray up to~100, yet still
      // need white ink on an overlay. Reject mixed light/dark badge lettering,
      // not the normal gray fringes of a single dark glyph.
      if (lightest > 160 && lightest - darkest > 96) mono = false;
      final value = BrandBitmap(image, bounds, mono);
      _ready[path] = value;
      revision++;
      // A decode can finish while a Flutter build is active; notify in a later
      // microtask, never mutate an ancestor during its build.
      scheduleMicrotask(notifyListeners);
      return value;
    } catch (e) {
      _errors[path] = e;
      revision++;
      scheduleMicrotask(notifyListeners);
      throw StateError('品牌资源加载失败：$path ($e)');
    }
  }
}
