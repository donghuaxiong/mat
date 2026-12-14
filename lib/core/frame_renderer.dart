import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

import 'models.dart';
import 'photo_paint.dart';
import 'brand_assets.dart';
import 'brand_camera_pages.dart';

part 'brand_watermark_painter.dart';
part 'brand_extended_painter.dart';
part 'brand_supplement_painter.dart';
part 'personal_brand_painter.dart';
part 'brand_editorial_pages.dart';
part 'brand_xpan_triptych.dart';
part 'brand_theme_painter.dart';
part 'hasselblad_inset_painter.dart';

bool _hasCaption(PhotoData source, FrameStyle style) =>
    style.watermark &&
    style.markLayout == null &&
    (style.signature.trim().isNotEmpty ||
        style.subtitle.trim().isNotEmpty ||
        style.templateUsesLogo ||
        BrandAssets.logoFor(source, style) != null ||
        style.fields.any((f) => source.fields[f]?.trim().isNotEmpty == true));

class FloatingLogoGeometry {
  const FloatingLogoGeometry(this.dest, this.bounds, this.angle);
  final Rect dest, bounds;
  final double angle;

  /// Uses final-canvas coordinates, including any fixed-ratio padding.
  static Rect anchorRect(FrameGeometry frame, LogoLayout layout) =>
      layout.area == LogoAnchorArea.canvas
      ? Offset.zero & frame.size
      : frame.photo;

  static FloatingLogoGeometry? resolve(
    Rect area,
    LogoLayout layout,
    int pixelsW,
    int pixelsH,
  ) {
    final short = area.shortestSide;
    if (short < 2 || pixelsW <= 0 || pixelsH <= 0) return null;
    // Leave extra inline air for image corner decorations and high contrast.
    final safe = area.deflate(short * .035);
    final requested =
        short * layout.scale.clamp(LogoLayout.minScale, LogoLayout.maxScale);
    final scale = requested / math.max(pixelsW, pixelsH);
    final w = pixelsW * scale, h = pixelsH * scale;
    final angle = layout.degrees.clamp(-180.0, 180.0) * math.pi / 180;
    final cos = math.cos(angle).abs(), sin = math.sin(angle).abs();
    final ow = w * cos + h * sin, oh = w * sin + h * cos;
    final fit = math.min(1.0, math.min(safe.width / ow, safe.height / oh));
    final bw = ow * fit, bh = oh * fit;
    final dx = math.max(0.0, (safe.width - bw) / 2);
    final dy = math.max(0.0, (safe.height - bh) / 2);
    final center = Offset(
      (area.left + layout.point.x * area.width).clamp(
        safe.center.dx - dx,
        safe.center.dx + dx,
      ),
      (area.top + layout.point.y * area.height).clamp(
        safe.center.dy - dy,
        safe.center.dy + dy,
      ),
    );
    return FloatingLogoGeometry(
      Rect.fromCenter(center: center, width: w * fit, height: h * fit),
      Rect.fromCenter(center: center, width: bw, height: bh),
      angle,
    );
  }
}

class CameraShellGeometry {
  const CameraShellGeometry(this.profile, this.body, this.aperture);
  final CameraShellProfile profile;
  final Rect body;
  final Rect aperture;

  CameraShellGeometry shift(Offset offset) =>
      CameraShellGeometry(profile, body.shift(offset), aperture.shift(offset));
}

class FrameGeometry {
  const FrameGeometry(
    this.size,
    this.photo, {
    this.composition,
    this.cameraShell,
    this.secondaryPhoto,
    this.thirdPhoto,
  });
  static const maxEdge = 16384, maxPixels = 80000000;
  final Size size;
  final Rect photo;
  final Rect? composition;
  final CameraShellGeometry? cameraShell;
  final Rect? secondaryPhoto, thirdPhoto;
  bool get supported => supportsOutput(null);

  Size outputSize(int? maxLongEdge) {
    if (maxLongEdge == null || maxLongEdge <= 0) return size;
    final long = math.max(size.width, size.height);
    if (long <= maxLongEdge) return size;
    final scale = maxLongEdge / long;
    return Size(
      math.max(1.0, (size.width * scale).roundToDouble()),
      math.max(1.0, (size.height * scale).roundToDouble()),
    );
  }

  bool supportsOutput(int? maxLongEdge) {
    final output = outputSize(maxLongEdge);
    return output.width > 0 &&
        output.height > 0 &&
        output.width <= maxEdge &&
        output.height <= maxEdge &&
        output.width * output.height <= maxPixels;
  }

  static FrameGeometry resolve(
    PhotoData source,
    FrameStyle style, {
    PhotoData? secondaryPhoto,
    PhotoData? thirdPhoto,
  }) {
    final natural = _natural(
      source,
      style,
      secondaryPhoto: secondaryPhoto,
      thirdPhoto: thirdPhoto,
    );
    final a = style.canvasAspect;
    if (a == CanvasAspect.natural) return natural;
    final n = math.max(
      (natural.size.width / a.unitsX).ceil(),
      (natural.size.height / a.unitsY).ceil(),
    );
    final size = Size((n * a.unitsX).toDouble(), (n * a.unitsY).toDouble());
    final origin = Offset(
      ((size.width - natural.size.width) / 2).floorToDouble(),
      ((size.height - natural.size.height) * style.canvasTop.clamp(0, 1))
          .roundToDouble(),
    );
    return FrameGeometry(
      size,
      natural.photo.shift(origin),
      composition: origin & natural.size,
      cameraShell: natural.cameraShell?.shift(origin),
      secondaryPhoto: natural.secondaryPhoto?.shift(origin),
      thirdPhoto: natural.thirdPhoto?.shift(origin),
    );
  }

  static FrameGeometry _natural(
    PhotoData source,
    FrameStyle style, {
    PhotoData? secondaryPhoto,
    PhotoData? thirdPhoto,
  }) {
    if (style.border &&
        style.template is BrandWatermarkTemplate &&
        (style.template as BrandWatermarkTemplate).requiresThirdPhoto) {
      return _BrandXpanTriptych.geometry(source, secondaryPhoto, thirdPhoto);
    }
    if (style.template case final BrandWatermarkTemplate t
        when t.editorialPage && style.border) {
      return _BrandEditorialPage.forLayout(t.layout).geometry(source);
    }
    if (style.template case final BrandWatermarkTemplate t when t.cameraPage) {
      final page = BrandCameraPages.geometry(
        source,
        style,
        t,
        secondaryPhoto: secondaryPhoto,
      );
      return FrameGeometry(
        page.size,
        page.primaryPhoto,
        secondaryPhoto: page.secondaryPhoto,
      );
    }
    final w = source.width.toDouble(), h = source.height.toDouble();
    final short = math.min(w, h);
    final s = short * style.borderScale;
    final kind = style.template.kind;
    final shell = kind == FrameKind.cameraShell && style.border
        ? CameraShellProfile.byId(style.templateId)
        : null;
    if (shell != null && short > 0) {
      return _cameraGeometry(w, h, style, shell);
    }
    final recipe = kind == FrameKind.recipe
        ? FrameRecipe.forStyle(style)
        : null;
    final standardMark = style.watermark && style.markLayout == null;
    var x = 0.0, top = 0.0, bottom = 0.0;
    if (style.border) {
      (x, top, bottom) = switch (kind) {
        FrameKind.white => (
          .033,
          .033,
          _hasCaption(source, style) ? .142 : .033,
        ),
        FrameKind.black => (.033, .033, standardMark ? .142 : .033),
        FrameKind.plate => (
          .043,
          .043,
          _hasCaption(source, style) ? .218 : .043,
        ),
        FrameKind.centered => (.037, .037, standardMark ? .157 : .037),
        FrameKind.thin => (.014, .014, .014),
        FrameKind.gallery => (.092, .092, .092),
        FrameKind.corner || FrameKind.stamp =>
          style.solid != null || !style.watermark
              ? (.032, .032, .032)
              : (0.0, 0.0, 0.0),
        FrameKind.blur => (.142, .138, standardMark ? .188 : .138),
        FrameKind.film => (.036, .074, .074),
        FrameKind.instant => (.059, .059, .227),
        FrameKind.cinema => (0.0, .105, .105),
        FrameKind.magazine => (.057, .206, .072),
        FrameKind.color => (.045, .045, .187),
        FrameKind.folio => (
          .055,
          .055,
          w >= h && _folioHasCaption(source, style) ? .235 : .055,
        ),
        FrameKind.roundedCard => (
          .075,
          .075,
          _hasCaption(source, style) ? .158 : .075,
        ),
        FrameKind.recipe => (
          recipe?.side ?? 0.0,
          recipe?.top ?? 0.0,
          recipe?.bottom ?? 0.0,
        ),
        FrameKind.cameraShell => (0.0, 0.0, 0.0),
      };
      if (style.template case final BrandWatermarkTemplate brand) {
        final wide = w >= h;
        final side = wide ? brand.landscapeSide ?? brand.side : brand.side;
        (x, top, bottom) = (
          side,
          wide ? brand.landscapeTop ?? brand.top : brand.top,
          standardMark
              ? (wide ? brand.landscapeBottom ?? brand.bottom : brand.bottom)
              : side,
        );
      }
    }
    final side = (x * s).roundToDouble(),
        leading = (top * s).roundToDouble(),
        trailing = (bottom * s).roundToDouble();
    final brandRail = style.border && style.template is BrandWatermarkTemplate
        ? (style.template as BrandWatermarkTemplate).rail * s
        : 0.0;
    final sidebar =
        brandRail +
        (style.border &&
                kind == FrameKind.folio &&
                w < h &&
                _folioHasCaption(source, style)
            ? (s * .57).roundToDouble()
            : (style.border ? (s * (recipe?.rail ?? 0)).roundToDouble() : 0.0));
    final adjust = style.border ? style.edgeAdjust : null;
    double edge(double base, double? each) => each == null
        ? base
        : math.max(0.0, base + each.clamp(-.3, .3) * short).roundToDouble();
    final leftRail = style.border
        ? (s * (recipe?.leftRail ?? 0)).roundToDouble()
        : 0.0;
    final left = edge(side + leftRail, adjust?.left);
    final right = edge(side + sidebar, adjust?.right);
    final upper = edge(leading, adjust?.top);
    final lower = edge(trailing, adjust?.bottom);
    return FrameGeometry(
      Size(w + left + right, h + upper + lower),
      Rect.fromLTWH(left, upper, w, h),
    );
  }

  static FrameGeometry _cameraGeometry(
    double width,
    double height,
    FrameStyle style,
    CameraShellProfile profile,
  ) {
    // Preserve source pixels whenever the natural screen opening can hold
    // them. A small aperture must not allocate an unbounded inverse-size
    // camera body, so large originals get a uniform, contain-only reduction.
    const bodyMaxEdge = 8192.0, bodyMaxPixels = 36000000.0;
    final aspect = profile.aspect;
    final heightNeeded = math.max(
      width / (profile.slotWidth * aspect),
      height / profile.slotHeight,
    );
    final maxBodyHeight = math.min(
      bodyMaxEdge / math.max(1.0, aspect),
      math.sqrt(bodyMaxPixels / aspect),
    );
    final bodyHeight = math.min(heightNeeded, maxBodyHeight);
    final bodyWidth = bodyHeight * aspect;
    final photoShort = math.min(width, height);
    final baseEdge =
        math.min(bodyWidth, bodyHeight) * .045 * style.borderScale.clamp(.5, 2);
    final adjust = style.edgeAdjust;
    double outer(double? delta) => math
        .max(0.0, baseEdge + (delta ?? 0.0).clamp(-.3, .3) * photoShort)
        .roundToDouble();
    final left = outer(adjust?.left);
    final top = outer(adjust?.top);
    final body = Rect.fromLTWH(left, top, bodyWidth, bodyHeight);
    final aperture = Rect.fromLTWH(
      body.left + profile.slotLeft * body.width,
      body.top + profile.slotTop * body.height,
      profile.slotWidth * body.width,
      profile.slotHeight * body.height,
    );
    final photoScale = math.min(
      1.0,
      math.min(aperture.width / width, aperture.height / height),
    );
    final photo = Rect.fromCenter(
      center: aperture.center,
      width: width * photoScale,
      height: height * photoScale,
    );
    final size = Size(
      (body.right + outer(adjust?.right)).ceilToDouble(),
      (body.bottom + outer(adjust?.bottom)).ceilToDouble(),
    );
    return FrameGeometry(
      size,
      photo,
      cameraShell: CameraShellGeometry(profile, body, aperture),
    );
  }
}

String _shootDate(PhotoData photo) {
  final m = RegExp(
    r'^(\d{4})[:-](\d{2})[:-](\d{2})',
  ).firstMatch(photo.date ?? '');
  return m == null ? '' : '${m[1]}.${m[2]}.${m[3]}';
}

bool _folioHasCaption(PhotoData source, FrameStyle style) =>
    _hasCaption(source, style) ||
    (style.watermark &&
        style.markLayout == null &&
        _shootDate(source).isNotEmpty);

class ManualMark {
  const ManualMark(
    this.box,
    this.primary,
    this.secondary,
    this.textSize,
    this.logoSide,
  );
  final Rect box;
  final String primary, secondary;
  final double textSize, logoSide;

  static ManualMark? resolve(
    Rect photo,
    PhotoData data,
    FrameStyle style, {
    required bool hasLogo,
  }) {
    final layout = style.markLayout;
    if (layout == null || !style.watermark || photo.isEmpty) return null;
    final entries = [
      for (final f in PhotoField.values)
        if (style.fields.contains(f) &&
            (data.fields[f] ?? '').trim().isNotEmpty)
          data.fields[f]!.trim(),
    ];
    final signature = style.signature.trim(), subtitle = style.subtitle.trim();
    final primary = signature.isNotEmpty
        ? signature
        : (subtitle.isNotEmpty
              ? subtitle
              : (entries.isEmpty ? '' : entries.first));
    final secondary = signature.isNotEmpty && subtitle.isNotEmpty
        ? subtitle
        : (signature.isEmpty && subtitle.isEmpty ? entries.skip(1) : entries)
              .join('  ·  ');
    final lines = primary.isEmpty ? 0 : (secondary.isEmpty ? 1 : 2);
    if (lines == 0 && !hasLogo) return null;
    final short = math.min(photo.width, photo.height);
    final safe = photo.deflate(short * layout.inset);
    final textSize = short * .036 * layout.textScale;
    final logo = hasLogo ? short * .11 * layout.logoScale : 0.0;
    final textLimit = math.min(safe.width, short * .68 * layout.textScale);
    double measure(
      String text,
      double size,
      FontWeight weight, {
      bool heading = false,
    }) {
      if (text.isEmpty || textLimit <= 1) return 0;
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: size,
            fontWeight: weight,
            fontFamily: layout.fontFamily,
            fontStyle: heading && layout.italic ? FontStyle.italic : null,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: textLimit);
      final width = painter.width;
      painter.dispose();
      return width;
    }

    final textWidth = lines == 0
        ? 0.0
        : math.min(
            textLimit,
            math.max(
                  measure(primary, textSize, FontWeight.w600, heading: true),
                  measure(secondary, textSize * .72, FontWeight.w400),
                ) +
                short * .016,
          );
    final w = math.min(safe.width, math.max(logo * 1.8, textWidth));
    final h = math.min(
      safe.height,
      logo +
          (logo > 0 && lines > 0 ? short * .012 : 0) +
          (lines == 2 ? textSize * 2.55 : (lines == 1 ? textSize * 1.55 : 0)),
    );
    if (w < 1 || h < 1) return null;
    final dx = (safe.width - w) / 2, dy = (safe.height - h) / 2;
    final cx = (photo.left + layout.point.x * photo.width).clamp(
      safe.center.dx - dx,
      safe.center.dx + dx,
    );
    final cy = (photo.top + layout.point.y * photo.height).clamp(
      safe.center.dy - dy,
      safe.center.dy + dy,
    );
    return ManualMark(
      Rect.fromCenter(center: Offset(cx, cy), width: w, height: h),
      primary,
      secondary,
      textSize,
      logo,
    );
  }
}

class FrameRenderer {
  const FrameRenderer();

  static const paper = Color(0xfffcfaf5);
  static const black = Color(0xff171817);
  static const ink = Color(0xff232a27);
  static const fallbackPalette = [
    Color(0xff41473e),
    Color(0xff868b75),
    Color(0xffb49a79),
    Color(0xffe8decb),
  ];

  Future<ui.Image> render({
    required ui.Image image,
    required PhotoData photo,
    required FrameStyle style,
    ui.Image? logo,
    ui.Image? secondaryImage,
    ui.Image? thirdImage,
    PhotoData? secondaryPhoto,
    PhotoData? thirdPhoto,
    List<Color> palette = fallbackPalette,
    bool flatten = false,
    int? maxLongEdge,
  }) async {
    final template = style.template;
    if (template is BrandWatermarkTemplate &&
        template.requiresSecondPhoto &&
        !template.requiresThirdPhoto &&
        style.border &&
        (secondaryImage == null ||
            secondaryPhoto == null ||
            secondaryPhoto.path == photo.path)) {
      throw StateError('此品牌模板需要两张不同照片，请在检查器选择第二张照片');
    }
    if (style.border &&
        template is BrandWatermarkTemplate &&
        template.requiresThirdPhoto &&
        (secondaryImage == null ||
            secondaryPhoto == null ||
            secondaryPhoto.path == photo.path ||
            thirdImage == null ||
            thirdPhoto == null ||
            thirdPhoto.path == photo.path ||
            thirdPhoto.path == secondaryPhoto.path)) {
      throw StateError('索尼三片展页需要三张不同照片，请在检查器选择中段和底段');
    }
    await BrandAssets.instance.prepare(photo, style);
    final geometry = FrameGeometry.resolve(
      photo,
      style,
      secondaryPhoto: secondaryPhoto,
      thirdPhoto: thirdPhoto,
    );
    final output = geometry.outputSize(maxLongEdge);
    final w = output.width.round(), h = output.height.round();
    if (!geometry.supportsOutput(maxLongEdge)) {
      throw StateError('成片尺寸超出处理上限，请改用原比例、减小边框或选用较小的照片');
    }
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    if (output != geometry.size) {
      canvas.scale(
        output.width / geometry.size.width,
        output.height / geometry.size.height,
      );
    }
    draw(
      canvas,
      image: image,
      photo: photo,
      style: style,
      logo: logo,
      secondaryImage: secondaryImage,
      thirdImage: thirdImage,
      thirdPhoto: thirdPhoto,
      secondaryPhoto: secondaryPhoto,
      palette: palette,
      flatten: flatten,
      smoothPhoto: output != geometry.size,
    );
    final recorded = rec.endRecording();
    try {
      return await recorded.toImage(w, h);
    } finally {
      recorded.dispose();
    }
  }

  void draw(
    Canvas canvas, {
    required ui.Image image,
    required PhotoData photo,
    required FrameStyle style,
    ui.Image? logo,
    ui.Image? secondaryImage,
    ui.Image? thirdImage,
    PhotoData? secondaryPhoto,
    PhotoData? thirdPhoto,
    List<Color> palette = fallbackPalette,
    bool flatten = false,
    bool smoothPhoto = false,
  }) {
    final brandMark = BrandAssets.logoFor(photo, style);
    logo ??= brandMark == null
        ? null
        : BrandAssets.instance.bitmap(brandMark.assetPath)?.image;
    final kind = style.template.kind;
    final recipe = kind == FrameKind.recipe
        ? FrameRecipe.forStyle(style)
        : null;
    final full = FrameGeometry.resolve(
      photo,
      style,
      secondaryPhoto: secondaryPhoto,
      thirdPhoto: thirdPhoto,
    );
    final camera = full.cameraShell?.profile;
    final dark = {
      FrameKind.black,
      FrameKind.film,
      FrameKind.cinema,
      FrameKind.blur,
    }.contains(kind);
    final branded = style.template is BrandWatermarkTemplate
        ? style.template as BrandWatermarkTemplate
        : null;
    final surface = style.solid != null
        ? Color(style.solid!)
        : branded?.leicaEditorial == true
        ? const Color(0xff000000)
        : branded?.darkPaper == true
        ? const Color(0xff080808)
        : style.template is BrandWatermarkTemplate ||
              (camera != null &&
                  BrandCatalog.bodyByTemplate(style.templateId) != null)
        ? const Color(0xffffffff)
        : camera != null
        ? Color(camera.paper)
        : recipe != null
        ? Color(recipe.paper)
        : (dark
              ? black
              : (kind == FrameKind.color || kind == FrameKind.instant
                    ? const Color(0xfff6efe4)
                    : (kind == FrameKind.folio
                          ? const Color(0xfff5f1e8)
                          : paper)));
    final inner = full.composition;
    canvas.save();
    if (kind == FrameKind.roundedCard &&
        style.border &&
        full.photo.size != full.size) {
      final roundedBounds = Offset.zero & full.size;
      final radius = math.min(full.photo.left, full.photo.shortestSide * .055);
      if (flatten) {
        canvas.drawRect(
          roundedBounds,
          Paint()..color = const Color(0xffffffff),
        );
      }
      canvas.clipRRect(
        RRect.fromRectAndRadius(roundedBounds, Radius.circular(radius)),
      );
    }
    if (inner != null) {
      canvas.drawRect(Offset.zero & full.size, Paint()..color = surface);
      canvas.translate(inner.left, inner.top);
    }
    final g = inner == null
        ? full
        : FrameGeometry._natural(
            photo,
            style,
            secondaryPhoto: secondaryPhoto,
            thirdPhoto: thirdPhoto,
          );
    // Keep the old draw geometry intact inside a fixed-ratio canvas.
    try {
      _drawComposition(
        canvas,
        image,
        photo,
        style,
        style.logoLayout == null ? logo : null,
        palette,
        flatten,
        g,
        kind,
        surface,
        padded: inner != null,
        recipe: recipe,
        smoothPhoto: smoothPhoto,
        secondaryImage: secondaryImage,
        secondaryPhoto: secondaryPhoto,
        thirdImage: thirdImage,
      );
      if (style.watermark && style.textLayers.isNotEmpty) {
        _drawTextLayers(canvas, g.photo, style);
      }
      final placement = style.logoLayout;
      if (style.watermark && placement != null && logo != null) {
        if (inner != null) canvas.translate(-inner.left, -inner.top);
        _drawFloatingLogo(canvas, full, placement, logo, style.opacity);
      }
    } finally {
      canvas.restore();
    }
  }

  void _drawFloatingLogo(
    Canvas c,
    FrameGeometry frame,
    LogoLayout layout,
    ui.Image logo,
    double styleOpacity,
  ) {
    final clip = FloatingLogoGeometry.anchorRect(frame, layout);
    final placement = FloatingLogoGeometry.resolve(
      clip,
      layout,
      logo.width,
      logo.height,
    );
    if (placement == null) return;
    final dest = placement.dest;
    c.save();
    try {
      c.clipRect(clip);
      c.translate(dest.center.dx, dest.center.dy);
      c.rotate(placement.angle);
      c.drawImageRect(
        logo,
        Rect.fromLTWH(0, 0, logo.width.toDouble(), logo.height.toDouble()),
        Rect.fromCenter(
          center: Offset.zero,
          width: dest.width,
          height: dest.height,
        ),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = const Color(
            0xffffffff,
          ).withValues(alpha: (styleOpacity * layout.opacity).clamp(0.0, 1.0)),
      );
    } finally {
      c.restore();
    }
  }

  void _drawTextLayers(Canvas canvas, Rect photo, FrameStyle style) {
    final s = photo.shortestSide;
    if (s < 2) return;
    canvas.save();
    canvas.clipRect(photo);
    try {
      for (final layer in style.textLayers) {
        final text = layer.text.trim();
        if (text.isEmpty) continue;
        final alpha = (style.opacity * layer.opacity).clamp(0.0, 1.0);
        final size = math.max(1.0, s * .039 * layer.scale);
        final tint = Color(layer.color);
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(
              fontSize: size,
              fontWeight: FontWeight.w600,
              fontStyle: layer.italic ? FontStyle.italic : FontStyle.normal,
              color: tint.withValues(alpha: alpha),
              shadows: [
                Shadow(
                  color: (tint.computeLuminance() > .35 ? black : paper)
                      .withValues(alpha: alpha * .5),
                  offset: Offset(0, size * .055),
                  blurRadius: size * .16,
                ),
              ],
            ),
          ),
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center,
          maxLines: 2,
          ellipsis: '…',
        );
        try {
          final repeat = layer.pattern != TextLayerPattern.single;
          painter.layout(
            maxWidth: repeat
                ? math.min(photo.width * .52, s * .85)
                : photo.width * .88,
          );
          if (!repeat && layer.degrees == 0) {
            // Keep exact placement for presets from before layer transforms.
            final safe = photo.deflate(s * .025);
            final x = photo.left + layer.x * photo.width - painter.width / 2;
            final y = photo.top + layer.y * photo.height - painter.height / 2;
            painter.paint(
              canvas,
              Offset(
                x.clamp(
                  safe.left,
                  math.max(safe.left, safe.right - painter.width),
                ),
                y.clamp(
                  safe.top,
                  math.max(safe.top, safe.bottom - painter.height),
                ),
              ),
            );
          } else {
            _paintTransformLayer(canvas, photo, layer, painter);
          }
        } finally {
          painter.dispose();
        }
      }
    } finally {
      canvas.restore();
    }
  }

  void _paintTransformLayer(
    Canvas canvas,
    Rect photo,
    TextWatermarkLayer layer,
    TextPainter painter,
  ) {
    final angle = layer.degrees.clamp(-180.0, 180.0) * math.pi / 180;
    final cos = math.cos(angle).abs(), sin = math.sin(angle).abs();
    final w = painter.width, h = painter.height;
    if (w <= 0 || h <= 0) return;
    final extent = Size(w * cos + h * sin, w * sin + h * cos);
    final short = photo.shortestSide;

    void stamp(double x, double y, [double scale = 1]) {
      canvas.save();
      try {
        canvas.translate(x, y);
        canvas.rotate(angle);
        if (scale != 1) canvas.scale(scale);
        painter.paint(canvas, Offset(-w / 2, -h / 2));
      } finally {
        canvas.restore();
      }
    }

    if (layer.pattern == TextLayerPattern.single) {
      final safe = photo.deflate(short * .025);
      final fit = math.min(
        1.0,
        math.min(safe.width / extent.width, safe.height / extent.height),
      );
      final dx = (safe.width - extent.width * fit).clamp(0.0, safe.width) / 2;
      final dy =
          (safe.height - extent.height * fit).clamp(0.0, safe.height) / 2;
      stamp(
        (photo.left + layer.x * photo.width).clamp(
          safe.center.dx - dx,
          safe.center.dx + dx,
        ),
        (photo.top + layer.y * photo.height).clamp(
          safe.center.dy - dy,
          safe.center.dy + dy,
        ),
        fit,
      );
      return;
    }

    // Preserve enough space for the rotated glyphs; also bound paint cost
    // for panorama and ultra-tall photos. The clip rect is the photo only.
    final (baseX, baseY, gap) = switch (layer.density) {
      TextLayerDensity.loose => (.62, .33, .105),
      TextLayerDensity.regular => (.43, .235, .070),
      TextLayerDensity.dense => (.29, .155, .035),
    };
    final dx = math.max(
      photo.width / 10,
      math.max(short * baseX, extent.width + short * gap),
    );
    final dy = math.max(
      photo.height / 9,
      math.max(short * baseY, extent.height + short * gap),
    );
    final firstY = photo.top + (layer.y - 1) * dy;
    for (var row = 0; row < 12; row++) {
      final cy = firstY + dy * row;
      if (cy - extent.height / 2 > photo.bottom) break;
      if (cy + extent.height / 2 < photo.top) continue;
      final odd = layer.pattern == TextLayerPattern.staggered && row.isOdd;
      final firstX = photo.left + (layer.x - 1 + (odd ? .5 : 0)) * dx;
      for (var col = 0; col < 13; col++) {
        final cx = firstX + dx * col;
        if (cx - extent.width / 2 > photo.right) break;
        if (cx + extent.width / 2 >= photo.left) stamp(cx, cy);
      }
    }
  }

  void _drawComposition(
    Canvas canvas,
    ui.Image image,
    PhotoData photo,
    FrameStyle style,
    ui.Image? logo,
    List<Color> palette,
    bool flatten,
    FrameGeometry g,
    FrameKind kind,
    Color surface, {
    required bool padded,
    FrameRecipe? recipe,
    required bool smoothPhoto,
    ui.Image? secondaryImage,
    ui.Image? thirdImage,
    PhotoData? secondaryPhoto,
  }) {
    final p = g.photo;
    final bounds = Offset.zero & g.size;
    final s = math.min(p.width, p.height);
    final framed = g.size != p.size;
    // A selected frame is always opaque; a watermark-only PNG can keep source alpha.
    if (framed || (flatten && !padded)) {
      canvas.drawRect(
        bounds,
        Paint()..color = framed ? surface : const Color(0xffffffff),
      );
    }
    // Brand layouts use neutral original-style ink, not Mat's green/cream
    // presentation palette. Keep the legacy172 layouts unchanged.
    final brandInk = style.template is BrandWatermarkTemplate;
    final front = surface.computeLuminance() > .33
        ? (brandInk ? const Color(0xff000000) : ink)
        : (brandInk ? const Color(0xffffffff) : paper);
    final brand = style.template is BrandWatermarkTemplate
        ? style.template as BrandWatermarkTemplate
        : null;
    if (style.border && brand?.hasThemeFooter == true) {
      _drawBrandTheme(canvas, image, photo, style, brand!, g, logo, front);
      if (style.watermark && style.markLayout != null) {
        _manual(canvas, p, photo, style, logo, style.opacity);
      }
      return;
    }
    if (style.border && brand?.requiresThirdPhoto == true) {
      _drawBrandXpanTriptych(
        canvas,
        image,
        photo,
        style,
        g,
        logo,
        front,
        secondaryImage,
        thirdImage,
      );
      if (style.watermark && style.markLayout != null) {
        _manual(canvas, p, photo, style, logo, style.opacity);
      }
      return;
    }
    if (style.border && brand?.editorialPage == true) {
      _drawBrandEditorialPage(
        canvas,
        image,
        photo,
        style,
        brand!,
        g,
        logo,
        front,
      );
      if (style.watermark && style.markLayout != null) {
        _manual(canvas, p, photo, style, logo, style.opacity);
      }
      return;
    }
    if (brand?.cameraPage == true) {
      BrandCameraPages.paint(
        canvas,
        image,
        photo,
        style.markLayout == null ? style : style.copyWith(watermark: false),
        brand!,
        secondary: secondaryImage,
        secondaryPhoto: secondaryPhoto,
        logo: logo,
        palette: palette,
      );
      if (style.watermark && style.markLayout != null) {
        _manual(canvas, p, photo, style, logo, style.opacity);
      }
      return;
    }
    if (brand?.extended == true && style.border) {
      _drawExtendedBrandSurface(
        canvas,
        image,
        g,
        photo,
        style,
        brand!,
        surface,
      );
    }

    if (recipe != null && framed && style.border) {
      _recipeSurface(canvas, bounds, p, recipe, style, image, surface, palette);
      _recipeArt(canvas, g, recipe, palette, surface, style);
      if (style.recipeOptions.outline) {
        final outer = Path.combine(
          PathOperation.difference,
          Path()..addRect(bounds),
          Path()..addRect(p),
        );
        canvas.save();
        try {
          canvas.clipPath(outer, doAntiAlias: false);
          final width = math.max(1.0, s * .002);
          canvas.drawRect(
            p.inflate(width * .5),
            Paint()
              ..color = front.withValues(alpha: .68)
              ..strokeWidth = width
              ..style = PaintingStyle.stroke,
          );
        } finally {
          canvas.restore();
        }
      }
    }
    final shell = g.cameraShell;
    final bodyAsset = shell == null
        ? null
        : BrandCatalog.bodyByTemplate(style.templateId);
    final originalBody = bodyAsset == null
        ? null
        : BrandAssets.instance.bitmap(bodyAsset.assetPath)?.image;
    if (shell != null) {
      if (originalBody == null) {
        _drawCameraShell(canvas, shell);
      } else {
        canvas.drawRect(
          shell.aperture,
          Paint()..color = const Color(0xff111111),
        );
      }
    }

    if (framed && kind == FrameKind.blur) {
      canvas.save();
      canvas.clipRect(bounds);
      final source = _coverRect(image, bounds.size);
      canvas.drawImageRect(
        image,
        source,
        bounds.inflate(s * .12),
        photoPaint(style)
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: s * .042,
            sigmaY: s * .042,
          )
          ..filterQuality = FilterQuality.low,
      );
      canvas.drawRect(bounds, Paint()..color = const Color(0x4d11191c));
      canvas.restore();
      final shadow = Path()..addRect(p.shift(Offset(0, s * .012)));
      canvas.drawShadow(shadow, const Color(0x9e000000), s * .029, true);
    }

    final brandTemplate = style.template is BrandWatermarkTemplate
        ? style.template as BrandWatermarkTemplate
        : null;
    final rounded = brandTemplate != null && style.border
        ? RRect.fromRectAndRadius(
            p,
            Radius.circular(
              s *
                  (brandTemplate.personal
                      ? (style.personalBrand.cornerRadius ??
                            brandTemplate.cornerRadius)
                      : brandTemplate.cornerRadius),
            ),
          )
        : null;
    if (brandTemplate != null &&
        (brandTemplate.personal
            ? (style.personalBrand.shadow ??
                      (brandTemplate.shadow
                          ? brandTemplate.defaultShadowScale
                          : 0)) >
                  0
            : brandTemplate.shadow) &&
        style.border &&
        style.paperShadow) {
      if (brandTemplate.personal) {
        canvas.drawRRect(
          rounded!,
          Paint()
            ..color = const Color(0x80000000)
            ..maskFilter = MaskFilter.blur(
              BlurStyle.normal,
              s *
                  (style.personalBrand.shadow ??
                      brandTemplate.defaultShadowScale),
            ),
        );
      } else {
        canvas.drawShadow(
          Path()..addRRect(rounded!),
          const Color(0x77000000),
          s * brandTemplate.defaultShadowScale,
          false,
        );
      }
    }
    canvas.save();
    if (rounded != null && rounded.tlRadiusX > 0) {
      canvas.clipRRect(rounded);
    }
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      p,
      photoPaint(style)
        ..filterQuality =
            !smoothPhoto && image.width == p.width && image.height == p.height
            ? FilterQuality.none
            : FilterQuality.medium,
    );
    canvas.restore();
    if (originalBody != null && shell != null) {
      canvas.drawImageRect(
        originalBody,
        Rect.fromLTWH(
          0,
          0,
          originalBody.width.toDouble(),
          originalBody.height.toDouble(),
        ),
        shell.body,
        Paint()..filterQuality = FilterQuality.medium,
      );
    }

    final opacity = style.opacity.clamp(.2, 1.0);
    final textInk = (kind == FrameKind.blur && framed ? paper : front)
        .withValues(alpha: opacity);
    final signature = style.signature.trim();
    final subtitle = style.subtitle.trim();
    String field(PhotoField f) =>
        style.fields.contains(f) ? (photo.fields[f] ?? '').trim() : '';
    final camera = field(PhotoField.camera), lens = field(PhotoField.lens);
    final details = [
      field(PhotoField.focal),
      field(PhotoField.aperture),
      field(PhotoField.shutter),
      field(PhotoField.iso),
    ];
    final device = _join([camera, lens]);
    final exposure = _join(details);
    final lines = _join([device, exposure]);
    final show = style.watermark;

    if (framed && kind == FrameKind.film) {
      _film(canvas, g, front, s);
    }
    if (framed && kind == FrameKind.color) _swatches(canvas, g, palette, s);
    if (!show) return;
    if (recipe != null && recipe.calendar) {
      _drawRecipeCalendar(
        canvas,
        p,
        photo,
        recipe,
        opacity,
        style.calendarWeekStart,
        style.recipeOptions.finishing,
      );
    }
    if (recipe != null && style.border) {
      _drawFinishing(canvas, g, photo, style, recipe, front);
    }
    if (style.markLayout != null) {
      _manual(canvas, p, photo, style, logo, opacity);
      return;
    }
    if (brandTemplate != null) {
      _drawBrandCaption(
        canvas,
        g,
        photo,
        style,
        brandTemplate,
        logo,
        textInk,
        palette,
      );
      return;
    }
    if (recipe != null) {
      _recipeCaption(canvas, g, photo, style, recipe, front, logo);
      return;
    }
    if (shell != null) {
      if (originalBody != null) {
        // Keep physical controls/markings intact. User-added marks go on the
        // photo, not across the original camera's dials or screen surround.
        if (signature.isNotEmpty ||
            subtitle.isNotEmpty ||
            style.logo != null ||
            style.brandLogoId != null && style.brandLogoId != 'none') {
          _overlay(
            canvas,
            p,
            s,
            signature,
            subtitle,
            style.corner,
            opacity,
            logo,
            finePrint: true,
          );
        }
      } else {
        _drawCameraCaption(canvas, g, shell, photo, style, logo);
      }
      return;
    }

    if (!framed ||
        {
          FrameKind.thin,
          FrameKind.corner,
          FrameKind.stamp,
          FrameKind.gallery,
        }.contains(kind)) {
      final minimalist =
          kind == FrameKind.gallery ||
          kind == FrameKind.corner ||
          kind == FrameKind.stamp;
      final preferredText = signature.isNotEmpty
          ? signature
          : (minimalist ? '' : lines);
      final second = subtitle.isNotEmpty
          ? subtitle
          : (minimalist || signature.isEmpty ? '' : exposure);
      final pin = kind == FrameKind.stamp ? 'bottomCenter' : style.corner;
      _overlay(
        canvas,
        p,
        s,
        preferredText,
        second,
        pin,
        opacity,
        logo,
        finePrint: kind == FrameKind.thin,
        signatureStyle: kind == FrameKind.corner,
      );
      return;
    }

    final footer = Rect.fromLTRB(0, p.bottom, g.size.width, g.size.height);
    switch (kind) {
      case FrameKind.white || FrameKind.black:
        _dual(
          canvas,
          footer,
          p,
          s,
          signature,
          subtitle,
          device,
          exposure,
          textInk,
          opacity,
          logo,
        );
      case FrameKind.plate:
        _plate(
          canvas,
          footer,
          s,
          signature.isNotEmpty ? signature : subtitle,
          _join([if (signature.isNotEmpty) subtitle, device]),
          details,
          textInk,
          opacity,
          logo,
        );
      case FrameKind.centered:
        _caption(
          canvas,
          footer,
          s,
          signature.isEmpty ? device : signature,
          _join([if (signature.isNotEmpty) device, exposure]),
          textInk,
          opacity,
          logo,
        );
      case FrameKind.blur:
        _caption(
          canvas,
          footer,
          s,
          signature,
          subtitle.isNotEmpty ? subtitle : exposure,
          textInk,
          opacity,
          logo,
        );
      case FrameKind.film:
        // The perforation track stays independent of the watermark.
        _overlay(
          canvas,
          p,
          s,
          signature,
          exposure,
          style.corner,
          opacity,
          logo,
        );
      case FrameKind.instant:
        _caption(
          canvas,
          footer.deflate(s * .016),
          s,
          signature.isNotEmpty ? signature : subtitle,
          photo.date?.split(' ').first.replaceAll(':', '.') ?? '',
          textInk,
          opacity,
          logo,
          italic: true,
        );
      case FrameKind.cinema:
        _caption(
          canvas,
          footer,
          s,
          subtitle.isNotEmpty ? subtitle : signature,
          '',
          textInk,
          opacity,
          logo,
        );
      case FrameKind.magazine:
        final header = Rect.fromLTWH(0, 0, g.size.width, p.top);
        _magazine(
          canvas,
          header,
          s,
          signature,
          subtitle,
          textInk,
          logo,
          opacity,
        );
        _caption(canvas, footer, s * .72, device, '', textInk, opacity, null);
      case FrameKind.color:
        final caption = Rect.fromLTWH(
          0,
          footer.top + footer.height * .34,
          footer.width,
          footer.height * .66,
        );
        _caption(
          canvas,
          caption,
          s,
          signature,
          subtitle,
          textInk,
          opacity,
          logo,
        );
      case FrameKind.folio:
        _folio(
          canvas,
          g,
          photo,
          s,
          signature,
          subtitle,
          device,
          details,
          textInk,
          logo,
          opacity,
        );
      case FrameKind.roundedCard:
        _caption(
          canvas,
          footer.deflate(s * .017),
          s,
          _join([
            signature.isNotEmpty ? signature : subtitle,
            device,
            exposure,
          ]),
          '',
          textInk,
          opacity,
          logo,
        );
      case FrameKind.thin ||
          FrameKind.corner ||
          FrameKind.stamp ||
          FrameKind.gallery ||
          FrameKind.recipe ||
          FrameKind.cameraShell:
        break;
    }
  }

  void _drawCameraShell(Canvas c, CameraShellGeometry shell) {
    final body = shell.body, screen = shell.aperture;
    final tone = Color(shell.profile.body);
    final trim = Color(shell.profile.trim);
    final slot = Color(shell.profile.slotFill);
    final s = body.shortestSide;
    if (s <= 0) return;
    final corner = Radius.circular(s * .037);
    final outline = RRect.fromRectAndRadius(body, corner);
    final penWidth = math.min(s * .0038, 5.0);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = penWidth
      ..color = trim.withValues(alpha: .53);
    final metallic = Paint()..color = trim.withValues(alpha: .77);
    final subtle = Paint()..color = trim.withValues(alpha: .32);
    final shade = Paint()..color = slot.withValues(alpha: .34);

    c.save();
    c.clipRRect(outline);
    c.drawRect(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          body.topLeft,
          body.bottomRight,
          [Color.lerp(tone, trim, .17)!, tone, Color.lerp(tone, slot, .31)!],
          [0.0, .46, 1.0],
        ),
    );
    final topGap = screen.top - body.top;
    if (topGap > s * .025) {
      final band = Rect.fromLTWH(body.left, body.top, body.width, topGap * .64);
      c.drawRect(band, shade);
      c.drawLine(band.bottomLeft, band.bottomRight, pen);
    }
    final footGap = body.bottom - screen.bottom;
    if (footGap > s * .024) {
      final band = Rect.fromLTWH(
        body.left,
        body.bottom - footGap * .34,
        body.width,
        footGap * .34,
      );
      c.drawRect(band, shade);
      c.drawLine(band.topLeft, band.topRight, pen);
    }

    // Choose an accessory panel without covering the measured screen window.
    final rightGap = body.right - screen.right,
        leftGap = screen.left - body.left;
    final accessoryLeft = leftGap > rightGap;
    final gutter = math.max(leftGap, rightGap);
    if (gutter > s * .075) {
      final centerX = accessoryLeft
          ? body.left + gutter * .47
          : body.right - gutter * .47;
      final capacity = math.min(s * .105, gutter * .58);
      final dial = Offset(centerX, screen.top + screen.height * .46);
      switch (shell.profile.form) {
        case CameraShellForm.rangefinder:
          final r = capacity * .49;
          c.drawCircle(dial, r, subtle);
          c.drawCircle(dial, r * .68, pen);
          c.drawCircle(dial, r * .21, metallic);
          for (var i = 0; i < 8; i++) {
            final angle = i * math.pi / 4;
            final v = Offset(math.cos(angle), math.sin(angle));
            c.drawLine(dial + v * (r * .77), dial + v * (r * .93), pen);
          }
        case CameraShellForm.compact:
          final w = capacity,
              h = math.min(screen.height * .36, capacity * 1.10);
          final selector = Rect.fromCenter(center: dial, width: w, height: h);
          c.drawRRect(
            RRect.fromRectAndRadius(selector, Radius.circular(w * .30)),
            pen,
          );
          c.drawLine(
            Offset(dial.dx - w * .32, dial.dy),
            Offset(dial.dx + w * .32, dial.dy),
            pen,
          );
          c.drawCircle(
            Offset(dial.dx, dial.dy - h * .23),
            capacity * .085,
            metallic,
          );
          c.drawCircle(
            Offset(dial.dx, dial.dy + h * .23),
            capacity * .085,
            metallic,
          );
        case CameraShellForm.folding:
          final w = capacity * .65,
              len = math.min(screen.height * .52, capacity * 2.0);
          final hinge = Rect.fromCenter(center: dial, width: w, height: len);
          c.drawRRect(
            RRect.fromRectAndRadius(hinge, Radius.circular(w * .18)),
            shade,
          );
          for (var i = 1; i <= 4; i++) {
            final y = hinge.top + hinge.height * i / 5;
            c.drawLine(
              Offset(hinge.left + w * .13, y),
              Offset(hinge.right - w * .13, y),
              pen,
            );
          }
        case CameraShellForm.reflex:
          final r = capacity * .40;
          final block = Rect.fromCenter(
            center: dial,
            width: capacity * 1.05,
            height: math.min(screen.height * .64, capacity * 2.3),
          );
          c.drawRRect(
            RRect.fromRectAndRadius(block, Radius.circular(r * .54)),
            shade,
          );
          c.drawCircle(dial, r, pen);
          c.drawCircle(dial, r * .42, metallic);
        case CameraShellForm.twinLens:
          final r = math.min(capacity * .39, screen.height * .13);
          for (final direction in const [-1, 1]) {
            final middle = dial.translate(0, direction * r * 1.47);
            c.drawCircle(middle, r, pen);
            c.drawCircle(middle, r * .64, shade);
            c.drawCircle(
              middle.translate(-r * .16, -r * .17),
              r * .17,
              metallic,
            );
          }
      }
    }
    final rimThickness = s * .010;
    final frame = RRect.fromRectAndRadius(
      screen.inflate(rimThickness),
      Radius.circular(rimThickness * 1.12),
    );
    c.drawRRect(frame, Paint()..color = slot.withValues(alpha: .93));
    c.drawRRect(frame, pen);
    // Matte letterbox bars remain visible only where the source and measured
    // aperture have different aspect ratios. No image is stretched or clipped.
    c.drawRect(screen, Paint()..color = slot);
    c.restore();
    c.drawRRect(outline.deflate(penWidth * .52), pen);
  }

  void _drawCameraCaption(
    Canvas c,
    FrameGeometry geometry,
    CameraShellGeometry shell,
    PhotoData data,
    FrameStyle style,
    ui.Image? logo,
  ) {
    final body = shell.body, screen = shell.aperture, photo = geometry.photo;
    final s = body.shortestSide;
    if (s < 2) return;
    String field(PhotoField f) =>
        style.fields.contains(f) ? (data.fields[f] ?? '').trim() : '';
    final model = field(PhotoField.camera);
    final maker = field(PhotoField.make);
    final cameraName = _join([
      if (!model.toLowerCase().startsWith(maker.toLowerCase())) maker,
      model,
    ]);
    final meta = _join([
      field(PhotoField.lens),
      field(PhotoField.focal),
      field(PhotoField.aperture),
      field(PhotoField.shutter),
      field(PhotoField.iso),
    ]);
    final signature = style.signature.trim();
    final title = signature.isEmpty ? cameraName : signature;
    final detail = _join([
      style.subtitle.trim(),
      if (signature.isNotEmpty) cameraName,
      meta,
    ]);
    if (title.isEmpty && detail.isEmpty && logo == null) return;
    final opacity = style.opacity.clamp(.2, 1.0);
    final above = screen.top - body.top, below = body.bottom - screen.bottom;
    final top = above >= below;
    final deck = top
        ? Rect.fromLTRB(body.left, body.top, body.right, screen.top)
        : Rect.fromLTRB(body.left, screen.bottom, body.right, body.bottom);
    final inset = math.min(s * .030, deck.height * .14);
    final safe = deck.deflate(inset);
    if (safe.height < s * .037 || safe.width < s * .37) {
      _overlay(
        c,
        photo,
        photo.shortestSide,
        title,
        detail,
        style.corner,
        opacity,
        logo,
        finePrint: true,
      );
      return;
    }
    final fg = paper.withValues(alpha: opacity);
    final iconWidth = logo == null
        ? 0.0
        : math.min(safe.height * 1.36, s * .18);
    if (logo != null && iconWidth >= 1) {
      _logo(
        c,
        logo,
        Rect.fromLTWH(safe.left, safe.top, iconWidth, safe.height),
        opacity,
      );
    }
    final text = Rect.fromLTRB(
      safe.left + iconWidth + (iconWidth == 0 ? 0 : inset),
      safe.top,
      safe.right,
      safe.bottom,
    );
    _pair(
      c,
      text,
      title,
      detail,
      fg,
      math.min(s * .029, text.height * .34),
      TextAlign.center,
      tabular: true,
    );
  }

  /// Draw only in the frame ring. The original photo is composited afterwards
  /// with its unchanged source/destination rectangles.
  void _recipeSurface(
    Canvas c,
    Rect bounds,
    Rect photo,
    FrameRecipe recipe,
    FrameStyle style,
    ui.Image image,
    Color surface,
    List<Color> palette,
  ) {
    final short = photo.shortestSide;
    if (recipe.surface == RecipeSurface.plain || short < 2) return;
    final ring = Path.combine(
      PathOperation.difference,
      Path()..addRect(bounds),
      Path()..addRect(photo),
    );
    final seed = palette.isEmpty ? fallbackPalette.first : palette.first;
    c.save();
    try {
      c.clipPath(ring, doAntiAlias: false);
      switch (recipe.surface) {
        case RecipeSurface.plain:
          break;
        case RecipeSurface.glass || RecipeSurface.glassCard:
          final sigma = math.min(56.0, short * .04);
          // This duplicate of the source is solely the backdrop. Native photo
          // pixels in the main slot are neither blurred nor scaled by this.
          final sourceRect = _coverRect(image, bounds.size);
          c.drawImageRect(
            image,
            sourceRect,
            bounds,
            photoPaint(style)
              ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma)
              ..filterQuality = FilterQuality.low,
          );
          c.drawRect(
            bounds,
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  paper.withValues(alpha: .18),
                  surface.withValues(alpha: .66),
                ],
              ).createShader(bounds),
          );
          c.drawRect(
            photo.inflate(short * .004),
            Paint()
              ..color = paper.withValues(alpha: .61)
              ..strokeWidth = math.max(1.0, short * .003)
              ..style = PaintingStyle.stroke,
          );
          if (recipe.surface == RecipeSurface.glassCard) {
            final pad = short * .038;
            final card = recipe.content == RecipeContent.longNote
                ? Rect.fromLTRB(
                    short * .06,
                    photo.top - pad,
                    photo.right + pad,
                    photo.bottom + pad,
                  )
                : Rect.fromLTRB(
                    photo.left - pad,
                    short * .095,
                    photo.right + pad,
                    bounds.bottom - short * .095,
                  );
            c.drawRRect(
              RRect.fromRectAndRadius(card, Radius.circular(short * .012)),
              Paint()..color = surface,
            );
            c.drawRRect(
              RRect.fromRectAndRadius(card, Radius.circular(short * .012)),
              Paint()
                ..color = black.withValues(alpha: .14)
                ..strokeWidth = math.max(1.0, short * .002)
                ..style = PaintingStyle.stroke,
            );
          }
        case RecipeSurface.cameraPage:
          final topArea = Rect.fromLTRB(
            bounds.left + short * .06,
            short * .035,
            bounds.right - short * .06,
            photo.top - short * .075,
          );
          if (topArea.width > 2 && topArea.height > 2) {
            final bodyH = math.min(topArea.height * .88, short * .52);
            final bodyW = math.min(topArea.width * .82, bodyH * 1.65);
            final body = Rect.fromCenter(
              center: topArea.center,
              width: bodyW,
              height: bodyH,
            );
            final plate = RRect.fromRectAndRadius(
              body,
              Radius.circular(bodyH * .065),
            );
            c.drawShadow(
              Path()..addRRect(plate),
              black.withValues(alpha: .38),
              short * .018,
              true,
            );
            c.drawRRect(plate, Paint()..color = const Color(0xff2a3030));
            final screen = Rect.fromLTWH(
              body.left + bodyW * .055,
              body.top + bodyH * .13,
              bodyW * .70,
              bodyH * .73,
            );
            c.drawRect(
              screen.inflate(bodyH * .025),
              Paint()..color = const Color(0xff121616),
            );
            // The tiny preview is contain-only: no crop of either image.
            final fitted = applyBoxFit(
              BoxFit.contain,
              photo.size,
              screen.size,
            ).destination;
            final dest = Alignment.center.inscribe(fitted, screen);
            c.drawImageRect(
              image,
              Rect.fromLTWH(
                0,
                0,
                image.width.toDouble(),
                image.height.toDouble(),
              ),
              dest,
              photoPaint(style)..filterQuality = FilterQuality.medium,
            );
            final x = body.left + bodyW * .87;
            c.drawCircle(
              Offset(x, body.top + bodyH * .36),
              bodyH * .05,
              Paint()..color = const Color(0xff83918b),
            );
            c.drawCircle(
              Offset(x, body.top + bodyH * .65),
              bodyH * .105,
              Paint()
                ..color = const Color(0xff67716c)
                ..style = PaintingStyle.stroke
                ..strokeWidth = bodyH * .025,
            );
          }
        case RecipeSurface.softPaper:
          if (style.paperShadow) {
            final shadow = RRect.fromRectAndRadius(
              photo.shift(Offset(0, short * .028)),
              Radius.circular(short * .022),
            );
            c.drawRRect(
              shadow,
              Paint()
                ..color = black.withValues(alpha: .47)
                ..maskFilter = MaskFilter.blur(
                  BlurStyle.normal,
                  math.min(48.0, short * .045),
                ),
            );
          }
        case RecipeSurface.insetCard:
          c.drawRect(
            bounds,
            Paint()
              ..shader = LinearGradient(
                colors: [Color.lerp(surface, seed, .41)!, black],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ).createShader(bounds),
          );
          final lhs = math.min(photo.left, short * .083);
          final card = Rect.fromLTRB(
            lhs,
            math.max(bounds.top, photo.top - short * .026),
            math.min(bounds.right, photo.right + short * .022),
            math.min(bounds.bottom, photo.bottom + short * .026),
          );
          final rim = RRect.fromRectAndRadius(
            card,
            Radius.circular(short * .035),
          );
          c.drawShadow(
            Path()..addRRect(rim),
            black.withValues(alpha: .58),
            math.min(16.0, short * .018),
            true,
          );
          c.drawRRect(
            rim,
            Paint()
              ..shader = LinearGradient(
                colors: [
                  Color.lerp(surface, Color(recipe.accent), .28)!,
                  surface,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ).createShader(card),
          );
          c.drawRRect(
            rim,
            Paint()
              ..color = Color(recipe.accent).withValues(alpha: .69)
              ..strokeWidth = math.max(.7, short * .005)
              ..style = PaintingStyle.stroke,
          );
      }
    } finally {
      c.restore();
    }
  }

  void _recipeArt(
    Canvas c,
    FrameGeometry g,
    FrameRecipe recipe,
    List<Color> palette,
    Color surface,
    FrameStyle style,
  ) {
    if (recipe.art == RecipeArt.none) return;
    final p = g.photo, bounds = Offset.zero & g.size;
    final s = p.shortestSide;
    if (s < 2) return;
    final sw = math.max(1.0, s * .002);
    final top = p.top, lower = bounds.bottom - p.bottom;
    final side = math.min(p.left, bounds.right - p.right);
    final margin = math.min(top, math.min(lower, side));
    final pigment = Color(recipe.accent);
    final solid = Paint()..color = pigment;
    final faint = Paint()..color = pigment.withValues(alpha: .68);
    final line = Paint()
      ..color = pigment.withValues(alpha: .78)
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw;
    final lineInk = Paint()
      ..color = pigment.withValues(alpha: .78)
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round;

    void cutMark(Offset vertex, int dx, int dy) {
      final run = math.min(s * .047, margin * .8);
      if (run < 1) return;
      c.drawLine(vertex, vertex.translate(run * dx, 0), lineInk);
      c.drawLine(vertex, vertex.translate(0, run * dy), lineInk);
    }

    void rays(Offset center, double radius, int beams, {double start = 0}) {
      if (radius < 1) return;
      for (var i = 0; i < beams; i++) {
        final angle = start + math.pi * 2 * i / beams;
        final vector = Offset(math.cos(angle), math.sin(angle)) * radius;
        c.drawLine(center + vector * .48, center + vector, lineInk);
      }
      c.drawCircle(center, math.max(.65, radius * .1), solid);
    }

    c.save();
    c.clipRect(bounds);
    switch (recipe.art) {
      case RecipeArt.none:
        break;
      case RecipeArt.doubleRule:
        if (margin >= sw * 4) {
          c.drawRect(p.inflate(margin * .24), line);
          c.drawRect(p.inflate(margin * .67), line);
        }
      case RecipeArt.rail:
        if (side > 2) {
          final strip = math.min(side * .27, s * .015);
          for (final x in [p.left - side * .55, p.right + side * .55]) {
            c.drawRect(Rect.fromLTWH(x, p.top, strip, p.height), faint);
            for (var y = p.top + s * .03; y < p.bottom - sw; y += s * .071) {
              c.drawRect(
                Rect.fromLTWH(x - strip * .5, y, strip * 2, sw),
                solid,
              );
            }
          }
        }
      case RecipeArt.sprockets:
        if (top > 2) {
          for (
            var x = p.left + s * .027;
            x + s * .040 < p.right;
            x += s * .077
          ) {
            final chip = Rect.fromLTWH(x, top * .28, s * .042, top * .36);
            c.drawRRect(
              RRect.fromRectAndRadius(chip, Radius.circular(top * .09)),
              solid,
            );
          }
        }
        if (lower > sw * 4) {
          c.drawLine(
            Offset(p.left, p.bottom + lower * .10),
            Offset(p.right, p.bottom + lower * .10),
            lineInk,
          );
        }
      case RecipeArt.halfGauge:
        final calibrated = recipe.placement == RecipePlacement.side;
        if (calibrated) {
          final x = p.right + (bounds.right - p.right) * .18;
          c.drawLine(Offset(x, p.top), Offset(x, p.bottom), lineInk);
          for (var i = 0; i < 9; i++) {
            final y = p.top + p.height * (i / 8);
            c.drawLine(
              Offset(x, y),
              Offset(x + s * (i.isEven ? .020 : .009), y),
              lineInk,
            );
          }
        } else if (top >= 2) {
          final width = s * .16;
          final y = top * .51;
          c.drawRect(
            Rect.fromCenter(
              center: Offset(p.center.dx, y),
              width: width,
              height: top * .50,
            ),
            line,
          );
          c.drawLine(
            Offset(p.center.dx, y - top * .25),
            Offset(p.center.dx, y + top * .25),
            lineInk,
          );
        }
      case RecipeArt.ticks:
        final y = p.bottom + lower * .20;
        if (lower >= 2) {
          c.drawLine(Offset(p.left, y), Offset(p.right, y), lineInk);
          for (final fx in [.0, .25, .5, .75, 1.0]) {
            final x = p.left + p.width * fx;
            c.drawLine(Offset(x, y), Offset(x, y + lower * .08), lineInk);
          }
        }
      case RecipeArt.regMarks:
        if (margin >= 3) {
          final q = p.inflate(margin * .53);
          cutMark(q.topLeft, -1, -1);
          cutMark(q.topRight, 1, -1);
          cutMark(q.bottomLeft, -1, 1);
          cutMark(q.bottomRight, 1, 1);
        }
      case RecipeArt.dots:
        if (top >= 2) {
          final radius = math.min(top * .16, s * .014);
          for (final fx in [.01, .06, .94, .99]) {
            c.drawCircle(
              Offset(p.left + p.width * fx, top * .5),
              radius,
              solid,
            );
          }
        }
      case RecipeArt.diagonal:
        if (top >= 2) {
          for (
            var x = p.left;
            x + s * .03 < p.left + p.width * .29;
            x += s * .041
          ) {
            c.drawLine(
              Offset(x, top * .69),
              Offset(x + s * .023, top * .30),
              lineInk,
            );
          }
        }
      case RecipeArt.palette:
        if (top >= 2) {
          final colors = palette.isEmpty ? fallbackPalette : palette;
          final swatch = math.min(s * .065, p.width / 7);
          for (var i = 0; i < 4; i++) {
            c.drawRect(
              Rect.fromLTWH(
                p.center.dx - swatch * 2 + i * swatch,
                top * .28,
                swatch,
                top * .45,
              ),
              Paint()..color = colors[i % colors.length],
            );
          }
        }
      case RecipeArt.paletteDots ||
          RecipeArt.paletteSquares ||
          RecipeArt.paletteRibbon ||
          RecipeArt.paletteDiamonds:
        _recipePaletteFooter(
          c,
          g,
          style.swatchShape ?? recipe.swatchShape!,
          palette,
          mirrorRibbon: recipe.supportsMirror && style.recipeOptions.mirror,
          roundedSquares: style.recipeOptions.finishing.roundedSwatches,
          labelInk: recipe.art == RecipeArt.paletteDiamonds
              ? (surface.computeLuminance() > .40 ? ink : paper)
              : null,
        );
      case RecipeArt.stampEdge:
        _drawStampEdge(c, p, surface, margin);
      case RecipeArt.calendarGrid || RecipeArt.calendarGridTop:
        // The date-based grid is painted over the photo as a watermarked layer.
        break;
      case RecipeArt.paperGrain:
        _drawPaperGrain(c, bounds, p, surface);
      case RecipeArt.lanterns:
        if (top >= 3) {
          final h = top * .48;
          for (final x in [p.left + s * .023, p.right - s * .023]) {
            final center = Offset(x, top * .53);
            c.drawOval(
              Rect.fromCenter(center: center, width: h * 1.32, height: h),
              line,
            );
            c.drawLine(
              Offset(x, top * .06),
              Offset(x, center.dy - h * .5),
              lineInk,
            );
            c.drawLine(
              Offset(x, center.dy + h * .5),
              Offset(x, top * .9),
              lineInk,
            );
          }
        }
      case RecipeArt.firework:
        for (final mark in [
          (.07, .53, .29, 9),
          (.20, .47, .15, 6),
          (.93, .48, .33, 11),
        ]) {
          rays(
            Offset(p.left + p.width * mark.$1, top * mark.$2),
            top * mark.$3,
            mark.$4,
          );
        }
      case RecipeArt.calendar:
        if (top >= 3) {
          final chip = Rect.fromCenter(
            center: Offset(p.center.dx, top * .54),
            width: math.min(top * 1.05, p.width * .18),
            height: top * .56,
          );
          c.drawRRect(
            RRect.fromRectAndRadius(chip, Radius.circular(top * .055)),
            line,
          );
          final y = chip.top + chip.height * .34;
          c.drawLine(Offset(chip.left, y), Offset(chip.right, y), lineInk);
          for (var i = 1; i <= 3; i++) {
            c.drawCircle(
              Offset(
                chip.left + chip.width * i / 4,
                chip.top + chip.height * .67,
              ),
              sw * .62,
              solid,
            );
          }
        }
      case RecipeArt.laurels:
        if (top >= 3) {
          final center = p.center.dx;
          for (final direction in const [-1, 1]) {
            for (var i = 0; i < 4; i++) {
              c.save();
              c.translate(
                center + direction * s * (.027 + i * .027),
                top * (.68 - i * .08),
              );
              c.rotate(direction * -.40);
              c.drawOval(
                Rect.fromCenter(
                  center: Offset.zero,
                  width: s * .020,
                  height: top * .13,
                ),
                faint,
              );
              c.restore();
            }
          }
        }
      case RecipeArt.yearTabs:
        if (lower >= 2) {
          final width = math.min(p.width * .12, s * .11);
          for (var i = 0; i < 12; i++) {
            c.drawRect(
              Rect.fromLTWH(
                p.center.dx - width * 2 + i * (width / 3),
                p.bottom + lower * .31,
                width * .21,
                lower * (i % 3 == 0 ? .44 : .28),
              ),
              i % 3 == 0 ? solid : faint,
            );
          }
        }
      case RecipeArt.medal:
        if (top >= 3) {
          final point = Offset(p.center.dx, top * .53);
          final r = top * .31;
          c.drawCircle(point, r, line);
          c.drawCircle(point, r * .73, line);
          rays(point, r * .57, 5, start: -math.pi / 2);
        }
    }
    c.restore();
  }

  void _drawPaperGrain(Canvas c, Rect bounds, Rect photo, Color surface) {
    final s = photo.shortestSide;
    if (s < 2 || bounds == photo) return;
    final tint = surface.computeLuminance() < .40 ? paper : black;
    final pen = Paint()..strokeCap = StrokeCap.round;
    var seed = 1397;
    double next() {
      seed = (seed * 16807) % 2147483647;
      return seed / 2147483647;
    }

    final rails = [
      Rect.fromLTRB(bounds.left, bounds.top, bounds.right, photo.top),
      Rect.fromLTRB(bounds.left, photo.bottom, bounds.right, bounds.bottom),
      Rect.fromLTRB(bounds.left, photo.top, photo.left, photo.bottom),
      Rect.fromLTRB(photo.right, photo.top, bounds.right, photo.bottom),
    ];
    for (final rail in rails) {
      if (rail.isEmpty || rail.shortestSide < 1) continue;
      c.save();
      try {
        c.clipRect(rail);
        final count = (rail.width * rail.height / (s * s) * 540).ceil().clamp(
          18,
          260,
        );
        for (var i = 0; i < count; i++) {
          final point = Offset(
            rail.left + next() * rail.width,
            rail.top + next() * rail.height,
          );
          final len = s * (.003 + next() * .014);
          pen
            ..strokeWidth = math.max(.55, s * (.00052 + next() * .00062))
            ..color = tint.withValues(alpha: .035 + next() * .12);
          c.drawLine(point, point.translate(len, len * (next() - .5)), pen);
        }
      } finally {
        c.restore();
      }
    }
  }

  static final _datePrefix = RegExp(
    r'^(\d{4})[-:.](\d{1,2})[-:.](\d{1,2})(?:[ T]|$)',
  );

  DateTime? _calendarDate(PhotoData photo) {
    final raw = (photo.fields[PhotoField.captureDate] ?? photo.date ?? '')
        .trim();
    final match = _datePrefix.firstMatch(raw);
    if (match == null) return null;
    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);
    if (year == 0 || month < 1 || month > 12 || day < 1 || day > 31) {
      return null;
    }
    final date = DateTime.utc(year, month, day);
    return date.month == month && date.day == day ? date : null;
  }

  void _drawRecipeCalendar(
    Canvas c,
    Rect p,
    PhotoData photo,
    FrameRecipe recipe,
    double opacity,
    CalendarWeekStart weekStart,
    RecipeFinishing finishing,
  ) {
    final date = _calendarDate(photo);
    final s = p.shortestSide;
    if (date == null || s < 24) return;
    final span = s * .48;
    final tall = s * .405;
    final gap = s * .048;
    final left = switch (recipe.anchor) {
      RecipeAnchor.left => p.left + gap,
      RecipeAnchor.center => p.center.dx - span / 2,
      RecipeAnchor.right => p.right - gap - span,
    };
    final top = recipe.art == RecipeArt.calendarGridTop
        ? p.top + gap
        : p.bottom - gap - tall;
    final box = Rect.fromLTWH(left, top, span, tall);
    final tint = Color(recipe.accent);
    final dark = switch (finishing.calendarInk) {
      CalendarInk.light => true,
      CalendarInk.dark => false,
      CalendarInk.template => tint.computeLuminance() > .43,
    };
    final foreground = (dark ? paper : black).withValues(alpha: opacity);
    final backing = (dark ? black : paper).withValues(
      alpha: finishing.calendarPlateOpacity * opacity,
    );
    final accent = tint.withValues(alpha: opacity);
    c.save();
    try {
      c.clipRect(p);
      if (finishing.calendarBackdrop) {
        c.drawRRect(
          RRect.fromRectAndRadius(box, Radius.circular(s * .012)),
          Paint()..color = backing,
        );
      }
      final inner = box.deflate(s * .018);
      final col = inner.width / 7;
      final row = inner.height * .74 / 7;
      final head = DateTime.utc(date.year, date.month);
      final days = DateTime.utc(date.year, date.month + 1, 0).day;
      const monthNames = [
        'January',
        'February',
        'March',
        'April',
        'May',
        'June',
        'July',
        'August',
        'September',
        'October',
        'November',
        'December',
      ];
      final month = finishing.calendarMonthName
          ? (finishing.dateLanguage == DateLanguage.chinese
                ? '${date.month}月'
                : monthNames[date.month - 1])
          : '${date.year} / ${date.month.toString().padLeft(2, '0')}';
      _calendarLabel(
        c,
        month,
        Offset(inner.center.dx, inner.top + inner.height * .11),
        s * .043,
        foreground,
      );
      final gridY = inner.top + inner.height * .245;
      for (final (i, symbol) in weekStart.weekdayLabels.indexed) {
        _calendarLabel(
          c,
          symbol,
          Offset(inner.left + (i + .5) * col, gridY + row * .5),
          s * .022,
          foreground,
        );
      }
      for (var day = 1; day <= days; day++) {
        final i = weekStart.column(head.weekday) + day - 1;
        final center = Offset(
          inner.left + ((i % 7) + .5) * col,
          gridY + ((i ~/ 7) + 1.5) * row,
        );
        if (day == date.day) {
          c.drawCircle(
            center,
            math.min(col, row) * .44,
            Paint()..color = accent,
          );
        }
        final ink = day == date.day
            ? (accent.computeLuminance() > .43 ? black : paper).withValues(
                alpha: opacity,
              )
            : foreground;
        _calendarLabel(c, '$day', center, s * .027, ink);
      }
    } finally {
      c.restore();
    }
  }

  void _calendarLabel(
    Canvas c,
    String text,
    Offset center,
    double size,
    Color color,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontWeight: FontWeight.w600,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    try {
      painter.paint(c, center - Offset(painter.width / 2, painter.height / 2));
    } finally {
      painter.dispose();
    }
  }

  void _drawStampEdge(Canvas c, Rect photo, Color surface, double margin) {
    final ring = math.min(photo.shortestSide * .042, margin * .58);
    if (ring < 1) return;
    final outline = photo.inflate(ring);
    // The cutouts are in the paper ring only; the photograph is untouched.
    final light = surface.computeLuminance() > .86;
    final paperColor = light ? const Color(0xffe9e6df) : paper;
    final radius = ring * .31;
    c.drawRRect(
      RRect.fromRectAndRadius(outline, Radius.circular(radius)),
      Paint()..color = paperColor,
    );
    final hole = Paint()..color = surface;
    final spacing = ring * 1.65;
    final columns = (outline.width / spacing).floor().clamp(1, 42);
    final rows = (outline.height / spacing).floor().clamp(1, 42);
    for (var i = 1; i <= columns; i++) {
      final x = outline.left + outline.width * i / (columns + 1);
      c.drawCircle(Offset(x, outline.top), radius, hole);
      c.drawCircle(Offset(x, outline.bottom), radius, hole);
    }
    for (var i = 1; i <= rows; i++) {
      final y = outline.top + outline.height * i / (rows + 1);
      c.drawCircle(Offset(outline.left, y), radius, hole);
      c.drawCircle(Offset(outline.right, y), radius, hole);
    }
  }

  void _recipePaletteFooter(
    Canvas c,
    FrameGeometry g,
    SwatchShape shape,
    List<Color> palette, {
    Color? labelInk,
    bool mirrorRibbon = false,
    bool roundedSquares = false,
  }) {
    final p = g.photo;
    final lower = g.size.height - p.bottom;
    if (lower < 4 || p.width < 5) return;
    final source = palette.isEmpty ? fallbackPalette : palette;
    final colors = List<Color>.generate(5, (i) {
      if (source.length >= 5) return source[i];
      final sample = (source.length - 1) * i / 4;
      return Color.lerp(
        source[sample.floor()],
        source[sample.ceil()],
        sample - sample.floor(),
      )!;
    });
    final ribbon = shape == SwatchShape.ribbon;
    final width = ribbon ? p.width * .36 : p.width * .85;
    final x = ribbon
        ? (mirrorRibbon ? p.left : p.right - width)
        : p.center.dx - width / 2;
    final step = width / colors.length;
    final count = colors.length;
    final edge = math.min(step * .72, lower * .38);
    final y = p.bottom + lower * .30;
    final h = math.min(lower * .09, p.shortestSide * .035);
    for (var i = 0; i < count; i++) {
      final fill = Paint()..color = colors[i];
      if (ribbon) {
        c.drawRect(Rect.fromLTWH(x + step * i, y, step, h), fill);
      } else {
        final center = Offset(x + step * (i + .5), y);
        switch (shape) {
          case SwatchShape.circle:
            c.drawCircle(center, edge / 2, fill);
          case SwatchShape.diamond:
            final r = edge / 2;
            final diamond = Path()
              ..moveTo(center.dx, center.dy - r)
              ..lineTo(center.dx + r, center.dy)
              ..lineTo(center.dx, center.dy + r)
              ..lineTo(center.dx - r, center.dy)
              ..close();
            c.drawPath(diamond, fill);
          case SwatchShape.square:
            final square = Rect.fromCenter(
              center: center,
              width: edge,
              height: edge,
            );
            if (roundedSquares) {
              c.drawRRect(
                RRect.fromRectAndRadius(square, Radius.circular(edge * .17)),
                fill,
              );
            } else {
              c.drawRect(square, fill);
            }
          case SwatchShape.ribbon:
            break;
        }
      }
      if (labelInk != null) {
        final label = (colors[i].toARGB32() & 0xffffff)
            .toRadixString(16)
            .padLeft(6, '0')
            .toUpperCase();
        final sz = math.min(step * .117, lower * .14);
        if (sz > 1) {
          _calendarLabel(
            c,
            '#$label',
            Offset(x + step * (i + .5), p.bottom + lower * .72),
            sz,
            labelInk,
          );
        }
      }
    }
  }

  void _glassParameterRail(
    Canvas c,
    FrameGeometry g,
    PhotoData photo,
    FrameStyle style,
    Color normalInk,
    ui.Image? logo,
  ) {
    final p = g.photo, s = p.shortestSide;
    final width = g.size.width - p.right;
    final box = Rect.fromLTRB(
      p.right + width * .13,
      p.top + s * .029,
      g.size.width - width * .12,
      p.bottom - s * .029,
    );
    final alpha = style.opacity.clamp(.2, 1.0);
    String field(PhotoField f) =>
        style.fields.contains(f) ? (photo.fields[f] ?? '').trim() : '';
    final title = style.signature.trim();
    final subtitle = style.subtitle.trim();
    final camera = field(PhotoField.camera);
    final entries = [
      for (final (tag, f) in const [
        ('F', PhotoField.aperture),
        ('mm', PhotoField.focal),
        ('S', PhotoField.shutter),
        ('ISO', PhotoField.iso),
      ])
        if (field(f).isNotEmpty) (tag, field(f)),
    ];
    if (title.isEmpty &&
        subtitle.isEmpty &&
        camera.isEmpty &&
        entries.isEmpty &&
        logo == null) {
      return;
    }
    final body = normalInk.withValues(alpha: alpha);
    final border = Paint()
      ..color = body.withValues(alpha: alpha * .72)
      ..strokeWidth = math.max(.65, s * .0014)
      ..style = PaintingStyle.stroke;
    final slot = math.min(s * .123, box.height / (entries.length + 2));
    final stackH = (entries.length + 2) * slot;
    var top = box.center.dy - stackH / 2;
    c.save();
    try {
      c.clipRect(box);
      c.drawRRect(
        RRect.fromRectAndRadius(box, Radius.circular(s * .016)),
        Paint()
          ..color = (normalInk.computeLuminance() > .40 ? black : paper)
              .withValues(alpha: alpha * .38),
      );
      if (logo != null) {
        _logo(c, logo, Rect.fromLTWH(box.left, top, box.width, slot), alpha);
      }
      top += slot;
      _pair(
        c,
        Rect.fromLTWH(box.left + box.width * .05, top, box.width * .90, slot),
        title.isEmpty ? camera : title,
        subtitle.isEmpty && title.isNotEmpty ? camera : subtitle,
        body,
        math.min(s * .031, slot * .30),
        TextAlign.center,
        tabular: true,
      );
      top += slot;
      for (final (tag, value) in entries) {
        final cell = Rect.fromLTWH(
          box.left + box.width * .34,
          top + slot * .10,
          box.width * .59,
          slot * .64,
        );
        final keyBox = Rect.fromLTRB(
          box.left + box.width * .035,
          cell.top,
          cell.left - box.width * .035,
          cell.bottom,
        );
        c.drawRRect(
          RRect.fromRectAndRadius(cell, Radius.circular(s * .008)),
          border,
        );
        final size = math.min(
          s * .028,
          math.min(cell.height * .54, keyBox.width * .29),
        );
        _pair(c, keyBox, tag, '', body, size, TextAlign.center, tabular: true);
        _pair(
          c,
          cell.deflate(cell.width * .04),
          value,
          '',
          body,
          size,
          TextAlign.center,
          tabular: true,
        );
        top += slot;
      }
    } finally {
      c.restore();
    }
  }

  void _verticalSignature(
    Canvas c,
    Rect photo,
    FrameStyle style,
    FrameRecipe recipe,
    ui.Image? logo,
  ) {
    final s = photo.shortestSide;
    final useSubtitle = style.signature.trim().isEmpty;
    final value = useSubtitle ? style.subtitle : style.signature;
    final glyphs = value.characters
        .where((glyph) => glyph.trim().isNotEmpty)
        .take(25)
        .toList();
    if (glyphs.length == 25) {
      glyphs.removeLast();
      glyphs[23] = '…';
    }
    if (glyphs.isEmpty && logo == null) return;
    final alpha = style.opacity.clamp(.2, 1.0);
    final cols = math.max(1, (glyphs.length + 7) ~/ 8);
    final front = paper.withValues(alpha: alpha);
    final rows = math.max(1, math.min(8, glyphs.length));
    final step = math.min(
      s * .108,
      math.min(
        (photo.width * .72) / cols,
        (photo.height - s * .20) / (rows + 1.25),
      ),
    );
    final target = switch (style.recipeOptions.finishing.verticalAnchor) {
      RecipeAnchor.left => photo.left + s * .16 + (cols - 1) * step * .5,
      RecipeAnchor.right => photo.right - s * .16 - (cols - 1) * step * .5,
      _ => photo.center.dx,
    };
    final x = target + (cols - 1) * step * .5;
    final top = photo.top + s * .10;
    c.save();
    try {
      c.clipRect(photo);
      for (final (i, glyph) in glyphs.indexed) {
        final at = Offset(x - (i ~/ 8) * step, top + (i % 8 + .5) * step);
        final font = step * .70;
        _calendarLabel(
          c,
          glyph,
          at.translate(0, font * .018),
          font * 1.035,
          black.withValues(alpha: alpha * .53),
        );
        _calendarLabel(c, glyph, at, font, front);
      }
      if (glyphs.isNotEmpty) {
        final mark = Rect.fromCenter(
          center: Offset(x - (cols - .45) * step, top + step * .82),
          width: step * .32,
          height: step * .43,
        );
        c.drawRRect(
          RRect.fromRectAndRadius(mark, Radius.circular(step * .035)),
          Paint()..color = Color(recipe.accent).withValues(alpha: alpha),
        );
        c.drawLine(
          Offset(mark.center.dx, mark.top + mark.height * .23),
          Offset(mark.center.dx, mark.bottom - mark.height * .23),
          Paint()
            ..color = front
            ..strokeWidth = math.max(.7, step * .019),
        );
        c.drawLine(
          Offset(mark.left + mark.width * .19, mark.center.dy),
          Offset(mark.right - mark.width * .19, mark.center.dy),
          Paint()
            ..color = front
            ..strokeWidth = math.max(.7, step * .019),
        );
      }
      final footY = top + (math.min(8, glyphs.length) + .34) * step;
      if (!useSubtitle && style.subtitle.trim().isNotEmpty) {
        _pair(
          c,
          Rect.fromLTWH(
            photo.left + s * .11,
            footY,
            photo.width - s * .22,
            step * .63,
          ),
          style.subtitle.trim(),
          '',
          front,
          step * .28,
          TextAlign.center,
          shadow: true,
        );
      }
      if (logo != null) {
        _logo(
          c,
          logo,
          Rect.fromCenter(
            center: Offset(photo.center.dx, photo.bottom - step * .62),
            width: s * .19,
            height: step,
          ),
          alpha,
        );
      }
    } finally {
      c.restore();
    }
  }

  void _contentText(
    Canvas c,
    String text,
    Rect box,
    double font,
    Color color, {
    TextAlign align = TextAlign.center,
    int lines = 2,
    bool bold = false,
  }) {
    if (text.trim().isEmpty || box.width <= 1 || box.height <= 1 || font < 1) {
      return;
    }
    final painter = TextPainter(
      text: TextSpan(
        text: text.trim(),
        style: TextStyle(
          color: color,
          fontSize: font,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          height: 1.18,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: align,
      maxLines: lines,
      ellipsis: '…',
    );
    try {
      painter.layout(maxWidth: box.width);
      c.save();
      try {
        c.clipRect(box);
        final x = switch (align) {
          TextAlign.right || TextAlign.end => box.right - painter.width,
          TextAlign.left || TextAlign.start => box.left,
          _ => box.center.dx - painter.width / 2,
        };
        painter.paint(c, Offset(x, box.top));
      } finally {
        c.restore();
      }
    } finally {
      painter.dispose();
    }
  }

  void _recipeContent(
    Canvas c,
    FrameGeometry g,
    PhotoData data,
    FrameStyle style,
    FrameRecipe recipe,
    Color normalInk,
    ui.Image? logo,
  ) {
    final p = g.photo, s = p.shortestSide;
    if (s < 2) return;
    final opacity = style.opacity.clamp(.2, 1.0);
    final fg = paper.withValues(alpha: opacity);
    final title = style.signature.trim(), note = style.subtitle.trim();
    final day = _calendarDate(data);
    final area = p.deflate(s * .065);
    c.save();
    try {
      if (recipe.content == RecipeContent.longNote &&
          style.border &&
          p.left > s * .25) {
        final box = Rect.fromLTRB(
          s * .105,
          p.top + s * .05,
          p.left - s * .045,
          p.bottom - s * .05,
        );
        if (box.isEmpty) return;
        c.clipRect(box);
        final inkColor = normalInk.withValues(alpha: opacity);
        var y = box.top;
        if (logo != null) {
          _logo(
            c,
            logo,
            Rect.fromLTWH(box.left, y, box.width, s * .085),
            opacity,
          );
          y += s * .115;
        }
        _contentText(
          c,
          title,
          Rect.fromLTRB(box.left, y, box.right, y + s * .18),
          math.min(s * .047, box.width * .12),
          inkColor,
          align: TextAlign.left,
          bold: true,
          lines: 3,
        );
        y += s * .21;
        c.drawLine(
          Offset(box.left, y),
          Offset(box.right, y),
          Paint()
            ..color = inkColor.withValues(alpha: opacity * .35)
            ..strokeWidth = math.max(.7, s * .0014),
        );
        y += s * .03;
        _contentText(
          c,
          note,
          Rect.fromLTRB(box.left, y, box.right, box.bottom),
          math.min(s * .027, box.width * .081),
          inkColor,
          align: TextAlign.left,
          lines: 18,
        );
        return;
      }
      c.clipRect(p);
      if (recipe.content == RecipeContent.year ||
          recipe.content == RecipeContent.month) {
        final fine = style.recipeOptions.finishing;
        final titleFirst = fine.annualDisplay == AnnualDisplay.titleFirst;
        final groupedNote = day != null && titleFirst && note.isNotEmpty;
        final foot = [
          if (recipe.content == RecipeContent.month || day == null) title,
          if (!groupedNote) note,
        ].where((x) => x.isNotEmpty).join(' · ');
        if (day != null) {
          final monthMode = recipe.content == RecipeContent.month;
          final number = monthMode
              ? day.month.toString().padLeft(2, '0')
              : '${day.year}';
          final numberOnly = fine.annualDisplay == AnnualDisplay.numberOnly;
          final big = s * (titleFirst ? .076 : (monthMode ? .23 : .16));
          final headHeight = titleFirst ? s * .23 : big * 1.25;
          final groupHeight =
              headHeight +
              (numberOnly ? 0 : s * .112) +
              (groupedNote ? s * .06 : 0);
          // A low anchor must not push the second line into the independent
          // bottom note. Keep the whole group inside the photo's safe area.
          final groupBottom = area.bottom - (foot.isEmpty ? 0 : s * .115);
          final top = (p.top + p.height * fine.annualY - headHeight / 2).clamp(
            area.top,
            math.max(area.top, groupBottom - groupHeight),
          );
          final numberBox = Rect.fromCenter(
            center: Offset(p.center.dx, top + headHeight / 2),
            width: area.width,
            height: headHeight,
          );
          const months = [
            'January',
            'February',
            'March',
            'April',
            'May',
            'June',
            'July',
            'August',
            'September',
            'October',
            'November',
            'December',
          ];
          final language = style.recipeOptions.finishing.dateLanguage;
          final caption = monthMode
              ? (language == DateLanguage.chinese
                    ? '${day.month}月'
                    : months[day.month - 1])
              : (title.isEmpty
                    ? (language == DateLanguage.chinese ? '年度记忆' : 'YEAR NOTES')
                    : title);
          _contentText(
            c,
            titleFirst ? caption : number,
            numberBox,
            titleFirst ? s * .095 : big,
            fg,
            bold: true,
            lines: titleFirst ? 2 : 1,
          );
          if (groupedNote) {
            _contentText(
              c,
              note,
              Rect.fromLTWH(
                area.left,
                numberBox.bottom + s * .012,
                area.width,
                s * .055,
              ),
              s * .028,
              fg,
              lines: 1,
            );
          }
          if (!numberOnly) {
            _contentText(
              c,
              titleFirst ? number : caption,
              Rect.fromLTWH(
                area.left,
                numberBox.bottom + s * .012 + (groupedNote ? s * .06 : 0),
                area.width,
                s * .10,
              ),
              s * (titleFirst ? .045 : .057),
              fg,
              bold: true,
            );
          }
        }
        _contentText(
          c,
          foot,
          Rect.fromLTWH(area.left, area.bottom - s * .09, area.width, s * .09),
          s * .027,
          fg,
          lines: 2,
        );
      } else if (recipe.content == RecipeContent.poster) {
        final rim = p.deflate(s * .078);
        final pen = Paint()
          ..color = Color(recipe.accent).withValues(alpha: opacity)
          ..strokeWidth = s * .025
          ..style = PaintingStyle.stroke;
        c.drawRect(rim, pen);
        final inner = rim.deflate(s * .04);
        c.drawRect(
          Rect.fromLTWH(inner.left, inner.top, inner.width, s * .23),
          Paint()..color = black.withValues(alpha: .20 * opacity),
        );
        _contentText(
          c,
          title,
          Rect.fromLTWH(inner.left, inner.top + s * .015, inner.width, s * .23),
          s * .065,
          fg,
          bold: true,
          lines: 3,
        );
        _contentText(
          c,
          note,
          Rect.fromLTWH(
            inner.left,
            inner.bottom - s * .14,
            inner.width,
            s * .14,
          ),
          s * .036,
          fg,
          lines: 3,
        );
      } else {
        // Narrative panel, or a long-note layout when the border is disabled.
        final box = Rect.fromLTWH(
          p.right - s * .65,
          p.top + p.height * .43,
          s * .56,
          math.min(s * .66, p.height * .49),
        );
        c.drawRRect(
          RRect.fromRectAndRadius(
            box.inflate(s * .015),
            Radius.circular(s * .012),
          ),
          Paint()..color = black.withValues(alpha: .25 * opacity),
        );
        _contentText(
          c,
          title,
          Rect.fromLTWH(box.left, box.top, box.width, box.height * .36),
          s * .059,
          fg,
          align: TextAlign.right,
          bold: true,
          lines: 3,
        );
        final y = box.top + box.height * .40;
        c.drawLine(
          Offset(box.left, y),
          Offset(box.right, y),
          Paint()
            ..color = fg
            ..strokeWidth = math.max(.7, s * .0014),
        );
        _contentText(
          c,
          note,
          Rect.fromLTRB(box.left, y + s * .02, box.right, box.bottom),
          s * .027,
          fg,
          align: TextAlign.right,
          lines: 9,
        );
      }
      if (logo != null) {
        _logo(
          c,
          logo,
          Rect.fromLTWH(area.left, area.top, s * .16, s * .08),
          opacity,
        );
      }
    } finally {
      c.restore();
    }
  }

  void _customParameterGrid(
    Canvas c,
    Rect box,
    PhotoData source,
    FrameStyle style,
    Color color,
    double short,
    ui.Image? logo,
  ) {
    final settings = style.recipeOptions;
    final items = [
      for (final field in settings.parameterFields.take(4))
        (
          field.label,
          style.fields.contains(field)
              ? (source.fields[field] ?? '').trim()
              : '',
        ),
    ];
    final hasValues = items.any((item) => item.$2.isNotEmpty);
    if (!hasValues && style.signature.trim().isEmpty && logo == null) return;
    final inset = math.min(box.width, box.height) * .045;
    final inner = box.deflate(inset);
    if (inner.isEmpty) return;
    c.save();
    try {
      c.clipRect(box);
      var top = inner.top;
      if (style.signature.trim().isNotEmpty || logo != null) {
        final h = math.min(inner.height * .22, short * .075);
        final icon = logo == null ? 0.0 : math.min(h, inner.width * .14);
        if (logo != null) {
          _logo(
            c,
            logo,
            Rect.fromLTWH(inner.left, top, icon, h),
            style.opacity,
          );
        }
        _contentText(
          c,
          style.signature,
          Rect.fromLTWH(inner.left + icon, top, inner.width - icon, h),
          math.min(h * .65, short * .037),
          color,
          bold: true,
          lines: 1,
        );
        top += h + inner.height * .035;
      }
      if (!hasValues) return;
      final rect = Rect.fromLTRB(inner.left, top, inner.right, inner.bottom);
      final rowsMode = settings.gridMode == ParameterGridMode.rows;
      final cols = rowsMode ? 1 : 2;
      final rows = (items.length + cols - 1) ~/ cols;
      final gap = math.min(rect.width, rect.height) * .055;
      final width = (rect.width - gap * (cols - 1)) / cols;
      final height = (rect.height - gap * (rows - 1)) / rows;
      if (width <= 1 || height <= 1) return;
      for (final (i, item) in items.indexed) {
        if (item.$2.isEmpty) continue;
        final slot = Rect.fromLTWH(
          rect.left + (i % cols) * (width + gap),
          rect.top + (i ~/ cols) * (height + gap),
          width,
          height,
        );
        c.drawRRect(
          RRect.fromRectAndRadius(slot, Radius.circular(height * .07)),
          Paint()
            ..color = color.withValues(alpha: color.a * .26)
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(.6, short * .001),
        );
        final font = math.min(
          short * .034,
          height * (settings.parameterLabels ? .28 : .46),
        );
        if (settings.parameterLabels) {
          _contentText(
            c,
            item.$1,
            Rect.fromLTWH(
              slot.left + width * .04,
              slot.top + height * .08,
              width * .92,
              height * .32,
            ),
            font * .69,
            color,
            lines: 1,
          );
        }
        _contentText(
          c,
          item.$2,
          Rect.fromLTWH(
            slot.left + width * .04,
            slot.top + height * (settings.parameterLabels ? .43 : .25),
            width * .92,
            height * .54,
          ),
          font,
          color,
          bold: true,
          lines: 1,
        );
      }
    } finally {
      c.restore();
    }
  }

  Rect _captionArea(Rect b, Rect p, CaptionRegion region, double pad) =>
      switch (region) {
        CaptionRegion.top => Rect.fromLTRB(
          p.left + pad,
          b.top + pad,
          p.right - pad,
          p.top - pad,
        ),
        CaptionRegion.bottom => Rect.fromLTRB(
          p.left + pad,
          p.bottom + pad,
          p.right - pad,
          b.bottom - pad,
        ),
        CaptionRegion.left => Rect.fromLTRB(
          b.left + pad,
          p.top + pad,
          p.left - pad,
          p.bottom - pad,
        ),
        CaptionRegion.right => Rect.fromLTRB(
          p.right + pad,
          p.top + pad,
          b.right - pad,
          p.bottom - pad,
        ),
        CaptionRegion.template => Rect.zero,
      };

  Rect? _footerStripRect(FrameGeometry g, RecipeFinishing finish) {
    final p = g.photo, s = p.shortestSide;
    final lower = g.size.height - p.bottom;
    if (!finish.footerStrip || lower < s * .09) return null;
    final h = math.min(lower * .30, s * .085);
    return finish.stripAtPhoto
        ? Rect.fromLTWH(p.left, p.bottom, p.width, h)
        : Rect.fromLTWH(0, g.size.height - h, g.size.width, h);
  }

  Rect _avoidFooterStrip(Rect area, Rect? strip, double pad) {
    if (strip == null || !area.overlaps(strip)) return area;
    return strip.center.dy < area.center.dy
        ? Rect.fromLTRB(
            area.left,
            math.min(area.bottom, strip.bottom + pad),
            area.right,
            area.bottom,
          )
        : Rect.fromLTRB(
            area.left,
            area.top,
            area.right,
            math.max(area.top, strip.top - pad),
          );
  }

  Rect? _badgeSpace(FrameGeometry g, FrameRecipe recipe, FrameStyle style) {
    final original = FrameRecipe.byId(style.templateId);
    final opts = style.recipeOptions;
    final spot =
        opts.finishing.badgeRegion == BadgeRegion.template &&
            (opts.finishing.badgeCount == 2 ||
                opts.finishing.badgeAnchor != RecipeAnchor.center ||
                opts.finishing.badgePosition != .85)
        ? BadgeRegion.top
        : opts.finishing.badgeRegion;
    if (original?.supportsBadge != true ||
        spot == BadgeRegion.template ||
        opts.badge == RecipeBadge.none) {
      return null;
    }
    final art = opts.badge == RecipeBadge.template
        ? original!.art
        : opts.badge == RecipeBadge.laurels
        ? RecipeArt.laurels
        : RecipeArt.medal;
    if (art != RecipeArt.laurels && art != RecipeArt.medal) return null;
    final all = Offset.zero & g.size, p = g.photo, s = p.shortestSide;
    var area = _captionArea(all, p, switch (spot) {
      BadgeRegion.top => CaptionRegion.top,
      BadgeRegion.bottom => CaptionRegion.bottom,
      BadgeRegion.left => CaptionRegion.left,
      BadgeRegion.right => CaptionRegion.right,
      BadgeRegion.template => CaptionRegion.template,
    }, s * .022);
    final strip = _footerStripRect(g, opts.finishing);
    if (strip != null && spot == BadgeRegion.bottom) {
      area = _avoidFooterStrip(area, strip, s * .015);
    }
    if (area.width < s * .09 || area.height < s * .055) return null;
    final h = math.min(s * .15, area.height * .42);
    final width = math.min(
      area.width,
      s * (opts.finishing.badgeCount == 2 ? .46 : .25),
    );
    final y =
        area.top + h * .5 + (area.height - h) * opts.finishing.badgePosition;
    final x = switch (opts.finishing.badgeAnchor) {
      RecipeAnchor.left => area.left + width / 2,
      RecipeAnchor.center => area.center.dx,
      RecipeAnchor.right => area.right - width / 2,
    };
    return Rect.fromCenter(center: Offset(x, y), width: width, height: h);
  }

  Rect _avoidBadge(Rect rect, Rect? badge, double pad) {
    if (badge == null || !rect.overlaps(badge)) return rect;
    return badge.center.dy > rect.center.dy
        ? Rect.fromLTRB(
            rect.left,
            rect.top,
            rect.right,
            math.max(rect.top, badge.top - pad),
          )
        : Rect.fromLTRB(
            rect.left,
            math.min(rect.bottom, badge.bottom + pad),
            rect.right,
            rect.bottom,
          );
  }

  void _drawFinishing(
    Canvas c,
    FrameGeometry g,
    PhotoData data,
    FrameStyle style,
    FrameRecipe recipe,
    Color fg,
  ) {
    final finish = style.recipeOptions.finishing;
    final opacity = style.opacity.clamp(.2, 1.0);
    final strip = recipe.content == RecipeContent.standard
        ? _footerStripRect(g, finish)
        : null;
    if (strip != null) {
      c.drawRect(strip, Paint()..color = Color(finish.stripPaper));
      final detail = [
        for (final f in PhotoField.values)
          if (style.fields.contains(f) &&
              (data.fields[f] ?? '').trim().isNotEmpty)
            data.fields[f]!.trim(),
      ].join(' · ');
      _contentText(
        c,
        finish.stripText.isNotEmpty
            ? finish.stripText
            : (detail.isEmpty ? style.subtitle : detail),
        strip.deflate(strip.height * .16),
        strip.height * .36,
        Color(finish.stripInk).withValues(alpha: opacity),
        align: switch (finish.stripAlign) {
          RecipeAnchor.left => TextAlign.left,
          RecipeAnchor.center => TextAlign.center,
          RecipeAnchor.right => TextAlign.right,
        },
        lines: 1,
      );
    }
    if (finish.secondaryFields.isNotEmpty &&
        recipe.layout == RecipeLayout.cells &&
        recipe.placement == RecipePlacement.above) {
      final s = g.photo.shortestSide;
      var area = _captionArea(
        Offset.zero & g.size,
        g.photo,
        CaptionRegion.bottom,
        s * .023,
      );
      area = _avoidFooterStrip(area, strip, s * .015);
      area = _avoidBadge(area, _badgeSpace(g, recipe, style), s * .02);
      if (!area.isEmpty) {
        final values = [
          for (final f in finish.secondaryFields)
            style.fields.contains(f) ? (data.fields[f] ?? '').trim() : '',
        ];
        final cellWidth = area.width / values.length;
        for (var i = 0; i < values.length; i++) {
          _contentText(
            c,
            values[i],
            Rect.fromLTWH(
              area.left + i * cellWidth,
              area.top,
              cellWidth,
              area.height,
            ).deflate(s * .008),
            s * .026,
            fg.withValues(alpha: opacity),
            lines: 2,
          );
        }
      }
    }
    final badge = _badgeSpace(g, recipe, style);
    if (badge == null) return;
    final original = FrameRecipe.byId(style.templateId)!;
    final art = style.recipeOptions.badge == RecipeBadge.template
        ? original.art
        : (style.recipeOptions.badge == RecipeBadge.laurels
              ? RecipeArt.laurels
              : RecipeArt.medal);
    final count = finish.badgeCount.clamp(1, 2);
    final width = badge.width / count;
    final pen = Paint()
      ..color = fg.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(.7, badge.height * .024);
    c.save();
    try {
      c.clipRect(badge);
      for (var index = 0; index < count; index++) {
        final center = Offset(
          badge.left + width * (index + .5),
          badge.center.dy,
        );
        final radius = math.min(width * .30, badge.height * .43);
        if (art == RecipeArt.medal) {
          c.drawCircle(center, radius, pen);
          c.drawCircle(center, radius * .74, pen);
          for (var i = 0; i < 8; i++) {
            final a = math.pi * i / 4;
            final delta = Offset(math.cos(a), math.sin(a)) * radius;
            c.drawLine(center + delta * .35, center + delta * .60, pen);
          }
        } else {
          for (final direction in [-1, 1]) {
            for (var i = 0; i < 6; i++) {
              final a = (i / 5 * .72 + .14) * math.pi;
              final point =
                  center +
                  Offset(
                    direction * math.sin(a) * radius,
                    math.cos(a) * radius,
                  );
              c.save();
              c.translate(point.dx, point.dy);
              c.rotate(direction * (.5 - a));
              c.drawOval(
                Rect.fromCenter(
                  center: Offset.zero,
                  width: radius * .22,
                  height: radius * .49,
                ),
                Paint()..color = fg.withValues(alpha: opacity),
              );
              c.restore();
            }
          }
        }
      }
    } finally {
      c.restore();
    }
  }

  void _verticalCardText(
    Canvas c,
    Rect box,
    FrameStyle style,
    Color color,
    double s,
    ui.Image? logo,
  ) {
    final glyphs = style.signature.characters
        .where((v) => v.trim().isNotEmpty)
        .take(24)
        .toList();
    if (glyphs.isEmpty) {
      _contentText(
        c,
        style.subtitle,
        box,
        math.min(s * .05, box.width * .17),
        color,
        lines: 6,
      );
      return;
    }
    final cols = (glyphs.length + 7) ~/ 8;
    final rows = math.min(8, glyphs.length);
    final step = math.min(
      s * .096,
      math.min(box.width / (cols + 1), box.height * .70 / (rows + .3)),
    );
    if (step < 1) return;
    c.save();
    try {
      c.clipRect(box);
      final right = box.center.dx + (cols - 1) * step * .5;
      for (final (i, glyph) in glyphs.indexed) {
        _calendarLabel(
          c,
          glyph,
          Offset(right - i ~/ 8 * step, box.top + (i % 8 + .5) * step),
          step * .76,
          color,
        );
      }
      final y = box.top + rows * step + step * .25;
      _contentText(
        c,
        style.subtitle,
        Rect.fromLTRB(box.left, y, box.right, box.bottom),
        step * .30,
        color,
        lines: 4,
      );
      if (logo != null) {
        _logo(
          c,
          logo,
          Rect.fromLTWH(
            box.left,
            box.bottom - step * .42,
            box.width,
            step * .42,
          ),
          style.opacity,
        );
      }
    } finally {
      c.restore();
    }
  }

  void _recipeCaption(
    Canvas c,
    FrameGeometry g,
    PhotoData data,
    FrameStyle style,
    FrameRecipe recipe,
    Color normalInk,
    ui.Image? logo,
  ) {
    final p = g.photo;
    var bounds = Offset.zero & g.size;
    final s = p.shortestSide;
    if (s < 2) return;
    final finish = style.recipeOptions.finishing;
    final strip = style.border ? _footerStripRect(g, finish) : null;
    if (strip != null && !finish.stripAtPhoto) {
      bounds = Rect.fromLTRB(
        bounds.left,
        bounds.top,
        bounds.right,
        strip.top - s * .015,
      );
    }
    final edge = s * .023;
    var requested = _captionArea(bounds, p, finish.caption, edge);
    requested = _avoidFooterStrip(requested, strip, s * .015);
    final outside =
        style.border &&
        recipe.placement != RecipePlacement.both &&
        finish.caption != CaptionRegion.template &&
        requested.width > s * .06 &&
        requested.height > s * .04;
    final over =
        !style.border ||
        (recipe.placement == RecipePlacement.overPhoto && !outside);
    final placement = over ? RecipePlacement.overPhoto : recipe.placement;
    final tweaks = recipe.supportsTypography
        ? style.recipeOptions
        : const RecipeOptions();
    final anchor = tweaks.align ?? recipe.anchor;
    final safeSize = s * recipe.size * tweaks.textScale;
    final footerHasPalette = recipe.swatchShape != null;
    if (recipe.content != RecipeContent.standard) {
      _recipeContent(c, g, data, style, recipe, normalInk, logo);
      return;
    }
    if (recipe.verticalSignature) {
      _verticalSignature(c, p, style, recipe, logo);
      return;
    }
    if (recipe.parameterRail &&
        style.border &&
        bounds.right - p.right > s * .16) {
      _glassParameterRail(c, g, data, style, normalInk, logo);
      return;
    }
    var block = switch (placement) {
      RecipePlacement.below => Rect.fromLTRB(
        p.left + edge,
        p.bottom + (bounds.bottom - p.bottom) * (footerHasPalette ? .56 : .24),
        p.right - edge,
        bounds.bottom - edge,
      ),
      RecipePlacement.above || RecipePlacement.both => Rect.fromLTRB(
        p.left + edge,
        edge,
        p.right - edge,
        p.top - edge,
      ),
      RecipePlacement.side => Rect.fromLTRB(
        p.right + (bounds.right - p.right) * .28,
        p.top,
        bounds.right - edge,
        p.bottom,
      ),
      RecipePlacement.leftSide => Rect.fromLTRB(
        bounds.left +
            edge +
            (recipe.surface == RecipeSurface.insetCard ? s * .088 : 0),
        p.top,
        p.left - p.left * .19,
        p.bottom,
      ),
      RecipePlacement.overPhoto => () {
        final safe = p.deflate(s * .043);
        final width = math.min(safe.width, s * .76);
        final height = math.min(safe.height, s * (logo != null ? .183 : .136));
        final x = switch (anchor) {
          RecipeAnchor.left => safe.left,
          RecipeAnchor.center => safe.center.dx - width / 2,
          RecipeAnchor.right => safe.right - width,
        };
        final topCaption =
            recipe.art == RecipeArt.calendarGrid && _calendarDate(data) != null;
        return Rect.fromLTWH(
          x,
          topCaption ? safe.top : safe.bottom - height,
          width,
          height,
        );
      }(),
    };
    if (outside) block = requested;
    block = _avoidFooterStrip(block, strip, s * .015);
    final badgeSpace = style.border ? _badgeSpace(g, recipe, style) : null;
    block = _avoidBadge(block, badgeSpace, s * .02);
    if (block.isEmpty && placement != RecipePlacement.both) return;
    String field(PhotoField f) =>
        (recipe.autoFields ||
                (outside && recipe.surface == RecipeSurface.softPaper)) &&
            style.fields.contains(f)
        ? (data.fields[f] ?? '').trim()
        : '';
    final maker = field(PhotoField.make);
    final camera = field(PhotoField.camera);
    final actual = _join([
      for (final f in PhotoField.values)
        if (f != PhotoField.camera &&
            f != PhotoField.make &&
            f != PhotoField.lens &&
            (!recipe.includeDate || f != PhotoField.captureDate))
          field(f),
    ]);
    final title = style.signature.trim();
    final extra = style.subtitle.trim();
    final date = recipe.includeDate ? _shootDate(data) : '';
    final device = _join([
      if (!camera.toLowerCase().startsWith(maker.toLowerCase())) maker,
      camera,
      field(PhotoField.lens),
    ]);
    final named = _join([extra, date]);
    if (title.isEmpty &&
        named.isEmpty &&
        device.isEmpty &&
        actual.isEmpty &&
        recipe.eyebrow.isEmpty &&
        logo == null &&
        !(recipe.layout == RecipeLayout.split &&
            finish.customSplit &&
            (finish.leftText.isNotEmpty || finish.rightText.isNotEmpty))) {
      return;
    }
    final opacity = style.opacity.clamp(.2, 1.0);
    final color = (over ? paper : normalInk).withValues(alpha: opacity);
    final accent = Color(recipe.accent);
    final tagInk =
        (over ||
            (accent.computeLuminance() - normalInk.computeLuminance()).abs() >
                .60
        ? color
        : accent.withValues(alpha: opacity));
    final align = switch (anchor) {
      RecipeAnchor.left => TextAlign.left,
      RecipeAnchor.center => TextAlign.center,
      RecipeAnchor.right => TextAlign.right,
    };
    if (placement == RecipePlacement.both) {
      final lower = bounds.bottom - p.bottom;
      var trailingCaption = Rect.fromLTRB(
        p.left + edge,
        p.bottom + lower * (footerHasPalette ? .49 : .15),
        p.right - edge,
        bounds.bottom - edge,
      );
      trailingCaption = _avoidBadge(trailingCaption, badgeSpace, s * .02);
      trailingCaption = _avoidFooterStrip(trailingCaption, strip, s * .015);
      if (finish.footerPosition != null && !trailingCaption.isEmpty) {
        final height = math.min(trailingCaption.height, s * .12);
        trailingCaption = Rect.fromLTWH(
          trailingCaption.left,
          trailingCaption.top +
              (trailingCaption.height - height) * finish.footerPosition!,
          trailingCaption.width,
          height,
        );
      }
      _pair(
        c,
        trailingCaption,
        _join([extra, device, date]),
        actual,
        color,
        math.min(safeSize * .77, trailingCaption.height * .39),
        switch (finish.footerAlign) {
          RecipeAnchor.left => TextAlign.left,
          RecipeAnchor.right => TextAlign.right,
          RecipeAnchor.center => TextAlign.center,
          null => align,
        },
        serif: recipe.serif,
        tabular: true,
      );
    }
    if (block.isEmpty) return;
    if (finish.verticalCard &&
        !over &&
        (placement == RecipePlacement.leftSide ||
            placement == RecipePlacement.side)) {
      _verticalCardText(c, block, style, color, s, logo);
      return;
    }
    if (!over && recipe.layout == RecipeLayout.cells) {
      if (style.recipeOptions.needsSchema9) {
        _customParameterGrid(c, block, data, style, color, s, logo);
        return;
      }
      _plate(
        c,
        block,
        s,
        title.isNotEmpty ? title : extra,
        device,
        [
          field(PhotoField.focal),
          field(PhotoField.aperture),
          field(PhotoField.shutter),
          field(PhotoField.iso),
        ],
        color,
        opacity,
        logo,
      );
      return;
    }
    c.save();
    c.clipRect(over ? p : block);
    if (over && recipe.overlayStrength > 0) {
      c.drawRRect(
        RRect.fromRectAndRadius(block, Radius.circular(s * .014)),
        Paint()
          ..color = const Color(
            0xff000000,
          ).withValues(alpha: recipe.overlayStrength * opacity),
      );
    }
    final inset = math.min(edge * .62, block.width * .08);
    final label = block.deflate(inset);
    if (!label.isEmpty) {
      final isLateral =
          placement == RecipePlacement.side ||
          placement == RecipePlacement.leftSide;
      final maxH = math.min(label.height, s * (isLateral ? .30 : .198));
      final centered = Rect.fromCenter(
        center: label.center,
        width: label.width,
        height: maxH,
      );
      final logoArea = logo == null
          ? 0.0
          : math.min(centered.height * .30, s * .062);
      if (logo != null) {
        _logo(
          c,
          logo,
          Rect.fromLTWH(centered.left, centered.top, centered.width, logoArea),
          opacity,
        );
      }
      var text = Rect.fromLTRB(
        centered.left,
        centered.top + logoArea,
        centered.right,
        centered.bottom,
      );
      if (recipe.eyebrow.isNotEmpty && text.height >= safeSize * 2.4) {
        final tagSize = math.min(safeSize * .62, text.height * .22);
        final t = Rect.fromLTWH(
          text.left,
          text.top,
          text.width,
          tagSize * 1.45,
        );
        _pair(c, t, recipe.eyebrow, '', tagInk, tagSize, align, tabular: true);
        text = Rect.fromLTRB(text.left, t.bottom, text.right, text.bottom);
      }
      final fontSize = math.min(safeSize, text.height * .39);
      if (placement == RecipePlacement.both) {
        _pair(c, text, title, '', color, fontSize, align, serif: recipe.serif);
      } else if (recipe.layout == RecipeLayout.split &&
          (text.width >= s * .52 || finish.customSplit)) {
        final split = text.center.dx;
        final gap = math.min(s * .024, text.width * .075);
        c.drawLine(
          Offset(split, text.top + text.height * .16),
          Offset(split, text.bottom - text.height * .16),
          Paint()
            ..color = color.withValues(alpha: opacity * .26)
            ..strokeWidth = math.max(1.0, s * .0014),
        );
        final first = Rect.fromLTRB(
          text.left,
          text.top,
          split - gap,
          text.bottom,
        );
        final second = Rect.fromLTRB(
          split + gap,
          text.top,
          text.right,
          text.bottom,
        );
        final reverse =
            recipe.supportsColumnSwap &&
            (tweaks.reverseColumns !=
                (recipe.supportsMirror && style.recipeOptions.mirror));
        _pair(
          c,
          reverse ? second : first,
          finish.customSplit
              ? finish.leftText
              : (title.isNotEmpty ? title : device),
          finish.customSplit ? '' : named,
          color,
          fontSize,
          reverse ? TextAlign.right : TextAlign.left,
          serif: recipe.serif,
          shadow: over,
        );
        _pair(
          c,
          reverse ? first : second,
          finish.customSplit
              ? finish.rightText
              : (title.isNotEmpty && device.isNotEmpty ? device : actual),
          finish.customSplit
              ? ''
              : (title.isNotEmpty && device.isNotEmpty ? actual : ''),
          color,
          fontSize * .92,
          reverse ? TextAlign.left : TextAlign.right,
          tabular: true,
          shadow: over,
        );
      } else {
        final (headline, supporting) = switch (recipe.layout) {
          RecipeLayout.spec => (
            device.isNotEmpty ? device : title,
            _join([actual, if (device.isNotEmpty) title, named]),
          ),
          RecipeLayout.signature => (
            title.isNotEmpty ? title : device,
            named.isNotEmpty ? named : actual,
          ),
          RecipeLayout.editorial => (
            title.isNotEmpty ? title : (extra.isNotEmpty ? extra : device),
            _join([if (title.isNotEmpty) extra, date, actual]),
          ),
          RecipeLayout.badge ||
          RecipeLayout.centered ||
          RecipeLayout.split ||
          RecipeLayout.cells => (
            title.isNotEmpty ? title : device,
            _join([named, actual]),
          ),
        };
        _pair(
          c,
          text,
          headline,
          supporting,
          color,
          fontSize * (recipe.layout == RecipeLayout.editorial ? 1.07 : 1.0),
          recipe.layout == RecipeLayout.editorial && tweaks.align == null
              ? TextAlign.left
              : align,
          serif: recipe.serif,
          shadow: over,
          tabular: recipe.layout == RecipeLayout.spec,
        );
      }
    }
    c.restore();
  }

  void _manual(
    Canvas c,
    Rect p,
    PhotoData photo,
    FrameStyle style,
    ui.Image? logo,
    double opacity,
  ) {
    final mark = ManualMark.resolve(p, photo, style, hasLogo: logo != null);
    if (mark == null) return;
    final r = mark.box;
    final layout = style.markLayout!;
    final color =
        (layout.inkArgb == null
                ? (layout.darkInk ? ink : paper)
                : Color(layout.inkArgb!))
            .withValues(alpha: opacity);
    final dark = color.computeLuminance() < .44;
    if (logo != null) {
      _logo(
        c,
        logo,
        Rect.fromLTWH(r.left, r.top, r.width, mark.logoSide),
        opacity,
      );
    }
    final top =
        r.top +
        mark.logoSide +
        (logo != null && mark.primary.isNotEmpty
            ? math.min(p.width, p.height) * .012
            : 0);
    if (top >= r.bottom) return;
    _pair(
      c,
      Rect.fromLTRB(r.left, top, r.right, r.bottom),
      mark.primary,
      mark.secondary,
      color,
      mark.textSize,
      TextAlign.center,
      shadow: true,
      italic: layout.italic,
      family: layout.fontFamily,
      shadowInk: dark ? paper : const Color(0xff000000),
    );
  }

  void _folio(
    Canvas c,
    FrameGeometry g,
    PhotoData photo,
    double s,
    String signature,
    String subtitle,
    String device,
    List<String> details,
    Color fg,
    ui.Image? logo,
    double opacity,
  ) {
    final p = g.photo;
    final side = photo.width < photo.height;
    final r = side
        ? Rect.fromLTRB(p.right, p.top, g.size.width - p.left, p.bottom)
        : Rect.fromLTRB(p.left, p.bottom, p.right, g.size.height - p.top);
    if (r.width < s * .10 || r.height < s * .10) return;
    final left = r.left + (side ? s * .065 : 0);
    final available = r.right - left;
    final hasTitle = signature.isNotEmpty || subtitle.isNotEmpty;
    final date = _shootDate(photo);
    final exposure = _join(details.where((v) => v.isNotEmpty).take(3));
    final heading = signature.isNotEmpty
        ? signature
        : (subtitle.isNotEmpty
              ? subtitle
              : (device.isNotEmpty ? device : date));
    final subtitleLine = hasTitle
        ? _join([if (signature.isNotEmpty) subtitle, date])
        : (device.isNotEmpty ? date : '');
    final info1 = hasTitle ? device : '';
    final info2 = exposure;
    final pen = Paint()
      ..color = fg.withValues(alpha: opacity * .24)
      ..strokeWidth = math.max(1, s * .0014);
    c.save();
    c.clipRect(r);
    if (side) {
      final center = r.center.dy;
      final ruleX = r.left + s * .024;
      c.drawLine(
        Offset(ruleX, center - s * .21),
        Offset(ruleX, center + s * .21),
        pen,
      );
      if (logo != null) {
        _logo(
          c,
          logo,
          Rect.fromLTWH(left, center - s * .245, s * .21, s * .075),
          opacity,
          align: Alignment.centerLeft,
        );
      }
      _pair(
        c,
        Rect.fromLTRB(left, center - s * .142, r.right, center + s * .013),
        heading,
        subtitleLine,
        fg,
        s * .041,
        TextAlign.left,
        serif: true,
      );
      _pair(
        c,
        Rect.fromLTRB(left, center + s * .045, r.right, center + s * .183),
        info1.isEmpty ? info2 : info1,
        info1.isEmpty ? '' : info2,
        fg,
        s * .025,
        TextAlign.left,
        tabular: true,
      );
    } else {
      final ruleY = r.top + r.height * .18;
      c.drawLine(Offset(left, ruleY), Offset(r.right, ruleY), pen);
      final split = r.right - available * .42;
      final logoW = logo == null ? 0.0 : math.min(s * .15, available * .16);
      if (logo != null) {
        _logo(
          c,
          logo,
          Rect.fromLTWH(left, ruleY + r.height * .17, logoW, r.height * .46),
          opacity,
          align: Alignment.centerLeft,
        );
      }
      _pair(
        c,
        Rect.fromLTRB(
          left + (logoW > 0 ? logoW + s * .018 : 0),
          ruleY,
          split - s * .015,
          r.bottom,
        ),
        heading,
        subtitleLine,
        fg,
        s * .040,
        TextAlign.left,
        serif: true,
      );
      _pair(
        c,
        Rect.fromLTRB(split, ruleY, r.right, r.bottom),
        info1.isEmpty ? info2 : info1,
        info1.isEmpty ? '' : info2,
        fg,
        s * .026,
        TextAlign.right,
        tabular: true,
      );
    }
    c.restore();
  }

  String _join(Iterable<String> values) =>
      values.where((v) => v.isNotEmpty).join('  ·  ');

  Rect _coverRect(ui.Image image, Size box) {
    final sw = image.width.toDouble(), sh = image.height.toDouble();
    final aspect = box.width / box.height;
    final w = math.min(sw, sh * aspect), h = math.min(sh, sw / aspect);
    return Rect.fromLTWH((sw - w) / 2, (sh - h) / 2, w, h);
  }

  void _dual(
    Canvas c,
    Rect r,
    Rect image,
    double s,
    String signature,
    String subtitle,
    String device,
    String exif,
    Color color,
    double opacity,
    ui.Image? logo,
  ) {
    if (r.height < 1) return;
    final leftOn = signature.isNotEmpty || subtitle.isNotEmpty || logo != null;
    final rightOn = device.isNotEmpty || exif.isNotEmpty;
    if (!leftOn && !rightOn) return;
    final pad = math.max(1.0, math.min(s * .038, image.width * .06));
    final left = math.max(image.left, pad);
    final right = math.min(image.right, r.right - pad);
    final width = right - left;
    if (width <= 2) return;
    final split = left + width * .47;
    final gap = math.min(s * .029, width * .045);
    final top = r.top + math.min(s * .016, r.height * .15);
    final bottom = r.bottom - math.min(s * .018, r.height * .16);
    final leftBlock = Rect.fromLTRB(
      left,
      top,
      rightOn ? split - gap : right,
      bottom,
    );
    final rightBlock = Rect.fromLTRB(
      leftOn ? split + gap : left,
      top,
      right,
      bottom,
    );
    c.save();
    c.clipRect(r);
    if (leftOn && rightOn) {
      c.drawLine(
        Offset(split, r.center.dy - r.height * .22),
        Offset(split, r.center.dy + r.height * .22),
        Paint()
          ..color = color.withValues(alpha: opacity * .20)
          ..strokeWidth = math.max(.8, s * .0017),
      );
    }
    final logoW = logo == null
        ? 0.0
        : math.min(s * .076, leftBlock.width * .23);
    if (logo != null) {
      _logo(
        c,
        logo,
        Rect.fromCenter(
          center: Offset(left + logoW / 2, leftBlock.center.dy),
          width: logoW,
          height: leftBlock.height * .66,
        ),
        opacity,
      );
    }
    final a = Rect.fromLTRB(
      leftBlock.left + (logoW > 0 ? logoW + s * .014 : 0),
      top,
      leftBlock.right,
      bottom,
    );
    final titleSize = math.min(s * .031, r.height * .39);
    final twoRows =
        (signature.isNotEmpty && subtitle.isNotEmpty) ||
        (device.isNotEmpty && exif.isNotEmpty);
    if (leftOn) {
      _pair(
        c,
        a,
        signature,
        subtitle,
        color,
        titleSize,
        TextAlign.left,
        alignedRows: twoRows,
      );
    }
    if (rightOn) {
      _pair(
        c,
        rightBlock,
        device,
        exif,
        color,
        titleSize,
        TextAlign.right,
        tabular: true,
        alignedRows: twoRows,
      );
    }
    c.restore();
  }

  void _caption(
    Canvas c,
    Rect r,
    double s,
    String main,
    String second,
    Color color,
    double opacity,
    ui.Image? logo, {
    bool italic = false,
  }) {
    if (r.isEmpty) return;
    c.save();
    c.clipRect(r);
    final edge = math.min(s * .028, r.width * .05);
    final logoW = logo == null ? 0.0 : math.min(r.height * .50, s * .07);
    if (logo != null) {
      _logo(
        c,
        logo,
        Rect.fromCenter(
          center: Offset(r.center.dx, r.top + r.height * .3),
          width: logoW * 1.85,
          height: logoW,
        ),
        opacity,
      );
    }
    _pair(
      c,
      Rect.fromLTRB(
        r.left + edge,
        r.top + (logoW > 0 ? r.height * .44 : 0),
        r.right - edge,
        r.bottom,
      ),
      main,
      second,
      color,
      math.min(s * (italic ? .046 : .033), r.height * (logoW > 0 ? .25 : .42)),
      TextAlign.center,
      italic: italic,
    );
    c.restore();
  }

  void _plate(
    Canvas c,
    Rect r,
    double s,
    String signature,
    String camera,
    List<String> values,
    Color fg,
    double opacity,
    ui.Image? logo,
  ) {
    if (r.isEmpty) return;
    final items = [
      for (final (index, val) in values.indexed)
        if (val.isNotEmpty) (val, const ['焦距', '光圈', '快门', 'ISO'][index]),
    ];
    final headingVisible =
        signature.isNotEmpty || camera.isNotEmpty || logo != null;
    if (headingVisible) {
      final heading = Rect.fromLTWH(
        r.left,
        r.top,
        r.width,
        r.height * (items.isEmpty ? 1 : .47),
      );
      _caption(
        c,
        heading,
        s,
        signature.isNotEmpty ? signature : camera,
        signature.isNotEmpty ? camera : '',
        fg,
        opacity,
        logo,
      );
    }
    if (items.isEmpty) return;
    final span = math.min(r.width * .86, s * (items.length == 1 ? .35 : 1.03));
    final column = span / items.length;
    final origin = r.center.dx - span / 2;
    final cellsTop = r.top + r.height * (headingVisible ? .47 : .13);
    final cellsHeight = r.height * (headingVisible ? .51 : .74);
    for (final (index, item) in items.indexed) {
      final cell = Rect.fromLTWH(
        origin + index * column,
        cellsTop,
        column,
        cellsHeight,
      );
      if (index > 0) {
        c.drawLine(
          Offset(cell.left, cell.center.dy - cellsHeight * .24),
          Offset(cell.left, cell.center.dy + cellsHeight * .24),
          Paint()
            ..color = fg.withValues(alpha: opacity * .20)
            ..strokeWidth = math.max(.8, s * .0018),
        );
      }
      _pair(
        c,
        cell.deflate(s * .009),
        item.$1,
        item.$2,
        fg,
        math.min(s * .032, cellsHeight * .35),
        TextAlign.center,
        tabular: true,
      );
    }
  }

  void _overlay(
    Canvas c,
    Rect r,
    double s,
    String main,
    String aux,
    String anchor,
    double opacity,
    ui.Image? logo, {
    bool finePrint = false,
    bool signatureStyle = false,
  }) {
    if (main.isEmpty && aux.isEmpty && logo == null) return;
    final left = anchor == 'topLeft' || anchor == 'bottomLeft';
    final top = anchor == 'topLeft' || anchor == 'topRight';
    final center = anchor == 'bottomCenter';
    final pad = s * (finePrint ? .034 : .055);
    final w = math.min(r.width - pad * 2, math.max(s * .62, r.width * .55));
    final h =
        s *
        (finePrint ? (logo == null ? .075 : .15) : (logo == null ? .12 : .21));
    if (w <= 1 || h <= 1) return;
    final x = center
        ? r.center.dx - w / 2
        : (left ? r.left + pad : r.right - pad - w);
    final y = top ? r.top + pad : r.bottom - pad - h;
    final box = Rect.fromLTWH(x, y, w, h);
    c.save();
    c.clipRect(r);
    final fg = paper.withValues(alpha: opacity);
    final align = center
        ? TextAlign.center
        : (left ? TextAlign.left : TextAlign.right);
    if (logo != null) {
      final target = Rect.fromLTWH(
        center ? box.center.dx - s * .10 : (left ? x : box.right - s * .20),
        y,
        s * .20,
        h * .43,
      );
      _logo(c, logo, target, opacity);
    }
    _pair(
      c,
      Rect.fromLTRB(x, y + (logo == null ? 0 : h * .47), box.right, box.bottom),
      main,
      aux,
      fg,
      s * (finePrint ? .023 : .039),
      align,
      shadow: true,
      italic: signatureStyle,
      tabular: finePrint,
    );
    c.restore();
  }

  void _film(Canvas c, FrameGeometry g, Color front, double s) {
    final p = g.photo;
    final step = math.max(4.0, s * .063);
    final hole = Paint()..color = const Color(0xffd2c1a3);
    for (var x = step * .35; x + step * .44 < g.size.width; x += step) {
      for (final y in [
        p.top * .26,
        p.bottom + (g.size.height - p.bottom) * .62,
      ]) {
        final r = Rect.fromLTWH(x, y, step * .46, math.max(1, p.top * .24));
        c.drawRRect(
          RRect.fromRectAndRadius(r, Radius.circular(s * .005)),
          hole,
        );
      }
    }
    final codeArea = Rect.fromLTWH(
      s * .079,
      p.bottom,
      math.max(1.0, g.size.width - s * .158),
      (g.size.height - p.bottom) * .55,
    );
    _pair(
      c,
      codeArea,
      '35 MM   ·   FRAME',
      '',
      front,
      s * .019,
      TextAlign.left,
    );
  }

  void _swatches(Canvas c, FrameGeometry g, List<Color> palette, double s) {
    final h = g.size.height - g.photo.bottom;
    final b = g.photo.bottom + h * .22;
    final w = math.min(s * .145, g.size.width / 6);
    final x = g.size.width / 2 - w * 2;
    for (var i = 0; i < 4; i++) {
      c.drawRect(
        Rect.fromLTWH(x + i * w, b, w, h * .18),
        Paint()..color = palette[i % palette.length],
      );
    }
  }

  void _magazine(
    Canvas c,
    Rect header,
    double s,
    String name,
    String subtitle,
    Color ink,
    ui.Image? logo,
    double opacity,
  ) {
    if (header.isEmpty) return;
    final title = name.isEmpty ? 'PHOTO JOURNAL' : name;
    final inset = s * .057;
    c.save();
    c.clipRect(header);
    _pair(
      c,
      Rect.fromLTRB(inset, header.top, header.right - inset, header.bottom),
      title,
      subtitle,
      ink,
      math.min(s * .08, header.height * .47),
      TextAlign.left,
      italic: true,
    );
    if (logo != null) {
      _logo(
        c,
        logo,
        Rect.fromCenter(
          center: Offset(header.right - inset - s * .043, header.center.dy),
          width: s * .086,
          height: s * .086,
        ),
        opacity,
      );
    }
    c.restore();
  }

  void _logo(
    Canvas c,
    ui.Image image,
    Rect target,
    double opacity, {
    Alignment align = Alignment.center,
  }) {
    if (target.isEmpty) return;
    final fitted = applyBoxFit(
      BoxFit.contain,
      Size(image.width.toDouble(), image.height.toDouble()),
      target.size,
    );
    c.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      align.inscribe(fitted.destination, target),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = const Color(0xffffffff).withValues(alpha: opacity),
    );
  }

  void _pair(
    Canvas c,
    Rect r,
    String main,
    String second,
    Color color,
    double size,
    TextAlign align, {
    bool shadow = false,
    bool italic = false,
    bool tabular = false,
    bool alignedRows = false,
    bool serif = false,
    String? family,
    FontWeight weight = FontWeight.w600,
    Color shadowInk = const Color(0xff000000),
  }) {
    if (r.isEmpty || (main.isEmpty && second.isEmpty)) return;
    final scale = math.max(1.0, size);
    TextPainter build(
      String text,
      double fontSize,
      FontWeight weight, {
      bool oblique = false,
    }) {
      final p = TextPainter(
        textAlign: align,
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      );
      for (final reduction in [1.0, .90, .81]) {
        final fs = fontSize * reduction;
        p.text = TextSpan(
          text: text,
          style: TextStyle(
            fontSize: fs,
            color: color,
            fontWeight: weight,
            fontStyle: oblique ? FontStyle.italic : null,
            fontFamily: family ?? (serif ? 'Georgia' : 'Helvetica Neue'),
            fontFeatures: tabular
                ? const [ui.FontFeature.tabularFigures()]
                : null,
            shadows: shadow
                ? [
                    Shadow(
                      color: shadowInk.withValues(alpha: color.a * .69),
                      offset: Offset(0, fs * .04),
                      blurRadius: math.max(1, fs * .12),
                    ),
                    Shadow(
                      color: shadowInk.withValues(alpha: color.a * .56),
                      offset: Offset(0, fs * .09),
                      blurRadius: math.max(1, fs * .31),
                    ),
                  ]
                : null,
          ),
        );
        p.layout(minWidth: r.width, maxWidth: r.width);
        if (!p.didExceedMaxLines) break;
      }
      return p;
    }

    final large = main.isEmpty
        ? null
        : build(main, scale, weight, oblique: italic);
    final small = second.isEmpty
        ? null
        : build(second, scale * .72, FontWeight.w400);
    final gap = scale * .10;
    final mainY = alignedRows
        ? r.center.dy - (large?.height ?? 0) - gap / 2
        : r.center.dy -
              ((large?.height ?? 0) +
                      (small?.height ?? 0) +
                      (large != null && small != null ? gap : 0)) /
                  2;
    final subY = alignedRows
        ? r.center.dy + gap / 2
        : mainY + (large == null ? 0 : large.height + gap);
    c.save();
    c.clipRect(r);
    large?.paint(c, Offset(r.left, mainY));
    small?.paint(c, Offset(r.left, subY));
    c.restore();
    large?.dispose();
    small?.dispose();
  }
}

Future<List<Color>> paletteFrom(ui.Image source) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawImageRect(
    source,
    Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
    const Rect.fromLTWH(0, 0, 24, 24),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  final tiny = await picture.toImage(24, 24);
  picture.dispose();
  try {
    final data = await tiny.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (data == null) return FrameRenderer.fallbackPalette;
    final values = <(double, int, int, int)>[];
    for (var i = 0; i < data.lengthInBytes; i += 4) {
      final r = data.getUint8(i),
          g = data.getUint8(i + 1),
          b = data.getUint8(i + 2),
          a = data.getUint8(i + 3);
      if (a < 180) continue;
      values.add((r * .2126 + g * .7152 + b * .0722, r, g, b));
    }
    if (values.length < 4) return FrameRenderer.fallbackPalette;
    values.sort((a, b) => a.$1.compareTo(b.$1));
    return [
      for (final q in [.12, .37, .64, .88])
        () {
          final v = values[((values.length - 1) * q).round()];
          return Color.fromARGB(255, v.$2, v.$3, v.$4);
        }(),
    ];
  } finally {
    tiny.dispose();
  }
}
