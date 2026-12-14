import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'brand_assets.dart';
import 'models.dart';
import 'photo_paint.dart';

/// The main photo preserves the full source. A decorative camera screen has
/// its own aperture and can have a different, clipped image placement.
class BrandCameraPageGeometry {
  const BrandCameraPageGeometry({
    required this.size,
    required this.primaryPhoto,
    this.secondaryPhoto,
    this.body,
    this.screen,
    this.screenPhoto,
  });
  final ui.Size size;
  final ui.Rect primaryPhoto;
  final ui.Rect? secondaryPhoto, body, screen;
  final ui.Rect? screenPhoto;
}

/// Camera-page layouts from the installed 248/273–276 compositions. The
/// 273-1 white page also has a measured 3:2 same-input export reference.
class BrandCameraPages {
  BrandCameraPages._();
  static const maxPageEdge = 8192.0;
  static const maxPagePixels = 36000000.0;

  static bool supports(BrandWatermarkTemplate t) => switch (t.layout) {
    BrandWatermarkLayout.ricohCameraPage ||
    BrandWatermarkLayout.ricohColorCameraPage ||
    BrandWatermarkLayout.ricohMonochromeDiptych ||
    BrandWatermarkLayout.ricohMonochrome ||
    BrandWatermarkLayout.hybridCameraPage => true,
    _ => false,
  };

  static BrandCameraPageGeometry geometry(
    PhotoData photo,
    FrameStyle style,
    BrandWatermarkTemplate t, {
    PhotoData? secondaryPhoto,
  }) {
    final natural = ui.Size(photo.width.toDouble(), photo.height.toDouble());
    if (!style.border || t.layout == BrandWatermarkLayout.ricohMonochrome) {
      return BrandCameraPageGeometry(
        size: natural,
        primaryPhoto: ui.Offset.zero & natural,
      );
    }
    final aspect = _aspect(photo);
    if (t.layout == BrandWatermarkLayout.ricohMonochromeDiptych) {
      // Missing secondary metadata is a geometry-only placeholder. paint()
      // refuses to turn this into a duplicate of the first image.
      final secondaryAspect = _aspect(secondaryPhoto ?? photo);
      final heightPerWidth = 1 / aspect + 1 / secondaryAspect;
      final width = _boundedWidth(photo.width.toDouble(), heightPerWidth);
      final firstHeight = width / aspect;
      final secondHeight = width / secondaryAspect;
      return BrandCameraPageGeometry(
        size: ui.Size(
          width.ceilToDouble(),
          (firstHeight + secondHeight).ceilToDouble(),
        ),
        primaryPhoto: ui.Rect.fromLTWH(0, 0, width, firstHeight),
        secondaryPhoto: ui.Rect.fromLTWH(0, firstHeight, width, secondHeight),
      );
    }
    final bodySpec = _bodySpec(t);
    if (t.layout == BrandWatermarkLayout.hybridCameraPage) {
      // Source 248: canvas1026×1368; original907X asset at75,195,876,837.
      const bodyWidthFraction = 876 / 1026;
      final screenWidthFraction = bodyWidthFraction * bodySpec.slotWidth;
      final screenHeightFraction =
          bodyWidthFraction / bodySpec.aspect * bodySpec.slotHeight;
      final requestedWidth = math.max(
        photo.width / screenWidthFraction,
        photo.height / screenHeightFraction,
      );
      final width = _boundedWidth(requestedWidth, 1368 / 1026);
      final body = ui.Rect.fromLTWH(
        width * 75 / 1026,
        width * 195 / 1026,
        width * bodyWidthFraction,
        width * 837 / 1026,
      );
      final screen = _screen(body, bodySpec);
      return BrandCameraPageGeometry(
        size: ui.Size(
          width.ceilToDouble(),
          (width * 1368 / 1026).ceilToDouble(),
        ),
        primaryPhoto: _contain(natural, screen),
        body: body,
        screen: screen,
      );
    }
    final whitePage = t.layout == BrandWatermarkLayout.ricohCameraPage;
    // 273-1 exported at 3665×4885, with the full main photo starting at
    // y=2442. Keep 274-1 on its independent cover-based profile.
    final topRatio = whitePage ? 2442 / 3665 : 1800 / 2700;
    final width = _boundedWidth(photo.width.toDouble(), topRatio + 1 / aspect);
    final topHeight = width * topRatio;
    final primary = ui.Rect.fromLTWH(0, topHeight, width, width / aspect);
    final bodyWidth = width * (whitePage ? 2787 / 3665 : 2057 / 2700);
    final body = ui.Rect.fromLTWH(
      width * (whitePage ? 439 / 3665 : 321 / 2700),
      width * (whitePage ? 382 / 3665 : 276 / 2700),
      bodyWidth,
      bodyWidth / bodySpec.aspect,
    );
    final screen = _screen(body, bodySpec);
    // Feature matching on the measured landscape source puts the thumbnail
    // at the top of the LCD, scaled to aperture width. Outside the measured
    // aspect family keep the original Mat contain behavior.
    final alignThumbnail = whitePage && (aspect - 1.5).abs() <= .015;
    return BrandCameraPageGeometry(
      size: ui.Size(width.ceilToDouble(), primary.bottom.ceilToDouble()),
      primaryPhoto: primary,
      body: body,
      screen: screen,
      screenPhoto: alignThumbnail
          ? ui.Rect.fromLTWH(
              screen.left,
              screen.top,
              screen.width,
              screen.width / aspect,
            )
          : null,
    );
  }

  static void paint(
    ui.Canvas canvas,
    ui.Image primary,
    PhotoData data,
    FrameStyle style,
    BrandWatermarkTemplate t, {
    ui.Image? secondary,
    PhotoData? secondaryPhoto,
    ui.Image? logo,
    List<ui.Color> palette = const [],
  }) {
    if (style.border &&
        t.layout == BrandWatermarkLayout.ricohMonochromeDiptych &&
        (secondary == null || secondaryPhoto == null)) {
      throw StateError('理光双照片拼缝模板需要明确选择第二张照片，不能重复主照片代替');
    }
    if (style.border &&
        t.layout == BrandWatermarkLayout.ricohMonochromeDiptych &&
        secondaryPhoto?.path == data.path) {
      throw StateError('请选择与主照片不同的第二张照片');
    }
    final g = geometry(data, style, t, secondaryPhoto: secondaryPhoto);
    final bounds = ui.Offset.zero & g.size;
    var paper = const ui.Color(0xffffffff);
    if (style.solid != null) {
      paper = ui.Color(style.solid!);
    } else if (t.layout == BrandWatermarkLayout.ricohColorCameraPage &&
        palette.isNotEmpty) {
      paper = ui.Color.lerp(palette.first, const ui.Color(0xffffffff), .68)!;
    }
    // Only selected page frames create an opaque paper canvas. Watermark-only
    // output preserves the original image's alpha just like the shared engine.
    if (style.border) canvas.drawRect(bounds, ui.Paint()..color = paper);
    _photo(style, canvas, primary, g.primaryPhoto);
    if (g.secondaryPhoto case final secondRect?) {
      _photo(style, canvas, secondary!, secondRect);
    }
    if (g.body != null && g.screen != null) {
      final bodySpec = _bodySpec(t);
      final bodyImage = BrandAssets.instance.bitmap(bodySpec.assetPath)?.image;
      if (bodyImage == null) {
        throw StateError('机背图形尚未加载：${bodySpec.assetPath}');
      }
      canvas.drawRect(
        g.screen!,
        ui.Paint()..color = const ui.Color(0xff101010),
      );
      if (g.screenPhoto case final screenPhoto?) {
        canvas.save();
        try {
          canvas.clipRect(g.screen!, doAntiAlias: false);
          _photo(style, canvas, primary, screenPhoto);
        } finally {
          canvas.restore();
        }
      } else {
        _photo(
          style,
          canvas,
          primary,
          _contain(
            ui.Size(primary.width.toDouble(), primary.height.toDouble()),
            g.screen!,
          ),
        );
      }
      canvas.drawImageRect(
        bodyImage,
        ui.Rect.fromLTWH(
          0,
          0,
          bodyImage.width.toDouble(),
          bodyImage.height.toDouble(),
        ),
        g.body!,
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
    }
    if (!style.watermark) return;
    if (!style.border) {
      if (t.layout == BrandWatermarkLayout.ricohMonochrome ||
          t.layout == BrandWatermarkLayout.ricohMonochromeDiptych) {
        _monochromeBadge(
          canvas,
          data,
          style,
          logo,
          g,
          titleBaselineY: g.size.height * .23,
          line: true,
        );
      } else {
        _mark(
          canvas,
          data,
          style,
          logo,
          ui.Rect.fromLTWH(
            bounds.width * .35,
            bounds.height - bounds.shortestSide * .12,
            bounds.width * .30,
            bounds.shortestSide * .06,
          ),
          const ui.Color(0xffffffff),
        );
      }
      return;
    }
    if (t.layout == BrandWatermarkLayout.ricohMonochromeDiptych) {
      _monochromeBadge(
        canvas,
        data,
        style,
        logo,
        g,
        titleBaselineY: g.primaryPhoto.bottom - g.size.width * .0035,
        line: false,
      );
      return;
    }
    if (t.layout == BrandWatermarkLayout.ricohMonochrome) {
      _monochromeBadge(
        canvas,
        data,
        style,
        logo,
        g,
        titleBaselineY: g.size.height * .23,
        line: true,
      );
      return;
    }
    if (t.layout == BrandWatermarkLayout.hybridCameraPage) {
      _hybridCaption(canvas, data, style, logo, g);
      return;
    }
    if (t.layout == BrandWatermarkLayout.ricohCameraPage) {
      _ricohWhitePageCaption(canvas, data, style, logo, g);
      return;
    }
    final width = g.size.width;
    final caption = ui.Rect.fromLTWH(
      width * .28,
      width * 1558 / 2700,
      width * .44,
      width * .026,
    );
    if (_originalBrandMode(data, style, 'ricoh')) {
      _text(
        canvas,
        'Ricoh GR IV',
        caption,
        width * .0225,
        const ui.Color(0xff930000).withValues(alpha: style.opacity),
        weight: ui.FontWeight.w800,
      );
    } else {
      _mark(canvas, data, style, logo, caption, const ui.Color(0xff930000));
    }
    if (style.signature.trim().isNotEmpty) {
      _text(
        canvas,
        style.signature.trim(),
        ui.Rect.fromLTWH(
          width * .10,
          caption.bottom + width * .008,
          width * .80,
          width * .025,
        ),
        width * .013,
        const ui.Color(0xff343434).withValues(alpha: style.opacity),
      );
    }
  }

  static void _ricohWhitePageCaption(
    ui.Canvas canvas,
    PhotoData data,
    FrameStyle style,
    ui.Image? logo,
    BrandCameraPageGeometry g,
  ) {
    final width = g.primaryPhoto.width;
    final center = ui.Offset(width / 2, width * 2221 / 3665);
    const ink = ui.Color(0xff880000);
    final signature = style.signature.trim();
    final original = _originalBrandMode(data, style, 'ricoh');
    if (signature.isNotEmpty || original) {
      final camera = style.fields.contains(PhotoField.camera)
          ? (data.fields[PhotoField.camera] ?? '').trim()
          : '';
      final title = (signature.isEmpty ? camera : signature).replaceAll(
        RegExp(r'\s+'),
        ' ',
      );
      _text(
        canvas,
        title,
        ui.Rect.fromCenter(
          center: center,
          width: width * .92,
          height: width * .077,
        ),
        width * 229.5 / 3665 * style.recipeOptions.textScale.clamp(.65, 1.35),
        ink.withValues(alpha: style.opacity),
        fontFamily: 'Helvetica Neue',
        weight: ui.FontWeight.w500,
        tracking: width * 4.8 / 3665,
      );
    } else {
      // Existing explicit logo selection still substitutes for the text label.
      _mark(
        canvas,
        data,
        style,
        logo,
        ui.Rect.fromCenter(
          center: center,
          width: width * .44,
          height: width * .05,
        ),
        ink,
      );
    }
  }

  static void _hybridCaption(
    ui.Canvas c,
    PhotoData data,
    FrameStyle style,
    ui.Image? logo,
    BrandCameraPageGeometry g,
  ) {
    final width = g.size.width;
    _mark(
      c,
      data,
      style,
      logo,
      ui.Rect.fromLTWH(
        width * .35,
        width * 1084 / 1026,
        width * .30,
        width * .022,
      ),
      const ui.Color(0xff161616),
    );
    String field(PhotoField f) =>
        style.fields.contains(f) ? (data.fields[f] ?? '').trim() : '';
    final exposure = [
      field(PhotoField.focal),
      field(PhotoField.aperture),
      field(PhotoField.shutter),
      field(PhotoField.iso),
    ].where((s) => s.isNotEmpty).join('  ');
    final model = field(PhotoField.camera);
    final lines = [
      if (style.signature.trim().isNotEmpty) style.signature.trim(),
      if (model.isNotEmpty) model,
      if (exposure.isNotEmpty) exposure,
      if (style.subtitle.trim().isNotEmpty) style.subtitle.trim(),
    ];
    final top = width * 1124 / 1026;
    for (var i = 0; i < lines.length; i++) {
      _text(
        c,
        lines[i],
        ui.Rect.fromLTWH(
          width * .13,
          top + width * .023 * i,
          width * .74,
          width * .022,
        ),
        width * .0105,
        const ui.Color(0xff333333).withValues(alpha: style.opacity),
      );
    }
  }

  static void _monochromeBadge(
    ui.Canvas c,
    PhotoData data,
    FrameStyle style,
    ui.Image? logo,
    BrandCameraPageGeometry g, {
    required double titleBaselineY,
    required bool line,
  }) {
    final width = g.size.width;
    final scale = style.recipeOptions.textScale.clamp(.65, 1.5);
    final titleBox = ui.Rect.fromLTWH(
      width * .25,
      titleBaselineY - width * .085,
      width * .50,
      width * .10,
    );
    final white = const ui.Color(0xfffcfcfc).withValues(alpha: style.opacity);
    final defaultMark = _originalBrandMode(data, style, 'ricoh');
    if (defaultMark) {
      // The installed covers literally spell RICON. Keep the reference's
      // lettering as visual evidence, not a claim of the official brand name.
      _text(
        c,
        'RICON',
        titleBox,
        width * .072 * scale,
        white,
        weight: ui.FontWeight.w900,
        shadow: true,
        tracking: -width * .0005,
      );
    } else {
      _mark(c, data, style, logo, titleBox.deflate(width * .012), white);
    }
    final showBuiltin =
        defaultMark ||
        style.logo != null && logo != null ||
        style.brandLogoId != 'none' && logo != null;
    if (line && showBuiltin) {
      final y = titleBaselineY + width * .026;
      c.drawLine(
        ui.Offset(width * .39, y),
        ui.Offset(width * .61, y),
        ui.Paint()
          ..color = const ui.Color(
            0xff899393,
          ).withValues(alpha: style.opacity * .7)
          ..strokeWidth = math.max(.6, width * .001),
      );
    }
    final customSubtitle = style.subtitle.trim();
    final subtitle = customSubtitle.isNotEmpty
        ? customSubtitle
        : defaultMark
        ? 'GR IV Monochrome'
        : '';
    if (subtitle.isNotEmpty) {
      _text(
        c,
        subtitle,
        ui.Rect.fromLTWH(
          width * .15,
          titleBaselineY + width * (line ? .036 : .008),
          width * .70,
          width * (line ? .035 : .030),
        ),
        width * .027 * scale,
        white,
        shadow: true,
      );
    }
    if (style.signature.trim().isNotEmpty) {
      _text(
        c,
        style.signature.trim(),
        ui.Rect.fromLTWH(
          width * .15,
          titleBaselineY + width * .09,
          width * .70,
          width * .04,
        ),
        width * .018 * scale,
        white,
        shadow: true,
      );
    }
  }

  static bool _originalBrandMode(
    PhotoData data,
    FrameStyle style,
    String brandId,
  ) {
    if (!style.watermark || style.logo != null || style.brandLogoId != null) {
      return false;
    }
    if (!style.autoBrandLogo) return true;
    final detected = BrandCatalog.detectBrand(
      data.fields[PhotoField.make],
      data.fields[PhotoField.camera],
    );
    return detected == null || detected.id == brandId;
  }

  static void _mark(
    ui.Canvas c,
    PhotoData data,
    FrameStyle style,
    ui.Image? supplied,
    ui.Rect target,
    ui.Color ink,
  ) {
    if (!style.watermark || target.isEmpty) return;
    final selected = BrandAssets.logoFor(data, style);
    final bitmap = selected == null
        ? null
        : BrandAssets.instance.bitmap(selected.assetPath);
    final image = supplied ?? bitmap?.image;
    if (image == null) return;
    // Hidden built-in branding must not delete the user's independent PNG.
    if (style.brandLogoId == 'none' && style.logo == null) return;
    final src = bitmap != null && identical(image, bitmap.image)
        ? bitmap.inkBounds
        : ui.Rect.fromLTWH(
            0,
            0,
            image.width.toDouble(),
            image.height.toDouble(),
          );
    final rect = _contain(src.size, target);
    final paint = ui.Paint()
      ..filterQuality = ui.FilterQuality.medium
      ..color = const ui.Color(0xffffffff).withValues(alpha: style.opacity);
    if (bitmap?.monochrome == true && identical(image, bitmap?.image)) {
      paint.colorFilter = ui.ColorFilter.mode(
        ink.withValues(alpha: 1),
        ui.BlendMode.srcIn,
      );
    }
    c.drawImageRect(image, src, rect, paint);
  }

  static void _photo(
    FrameStyle style,
    ui.Canvas c,
    ui.Image image,
    ui.Rect target,
  ) {
    c.drawImageRect(
      image,
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      target,
      photoPaint(style)..filterQuality = ui.FilterQuality.medium,
    );
  }

  static CameraBodyAsset _bodySpec(BrandWatermarkTemplate t) {
    final fallback = t.layout == BrandWatermarkLayout.hybridCameraPage
        ? '39'
        : '53';
    final body = BrandCatalog.bodyByTemplate(
      t.cameraBodyTemplateId ?? fallback,
    );
    if (body == null) throw StateError('机身模板映射不存在');
    return body;
  }

  static ui.Rect _screen(ui.Rect body, CameraBodyAsset spec) =>
      ui.Rect.fromLTWH(
        body.left + body.width * spec.slotLeft,
        body.top + body.height * spec.slotTop,
        body.width * spec.slotWidth,
        body.height * spec.slotHeight,
      );

  static double _aspect(PhotoData photo) =>
      photo.width > 0 && photo.height > 0 ? photo.width / photo.height : 1;

  static double _boundedWidth(double requested, double heightPerWidth) =>
      math.min(
        math.max(1, requested),
        math.min(
          maxPageEdge / math.max(1, heightPerWidth),
          math.sqrt(maxPagePixels / heightPerWidth),
        ),
      );

  static ui.Rect _contain(ui.Size source, ui.Rect target) {
    final scale = math.min(
      target.width / source.width,
      target.height / source.height,
    );
    return ui.Rect.fromCenter(
      center: target.center,
      width: source.width * scale,
      height: source.height * scale,
    );
  }

  static void _text(
    ui.Canvas c,
    String text,
    ui.Rect box,
    double size,
    ui.Color ink, {
    ui.FontWeight weight = ui.FontWeight.w400,
    String fontFamily = 'Arial',
    bool shadow = false,
    double tracking = 0,
  }) {
    if (text.isEmpty || box.isEmpty) return;
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: fontFamily,
          fontSize: math.max(1, size),
          fontWeight: weight,
          color: ink,
          letterSpacing: tracking,
          shadows: shadow
              ? [
                  ui.Shadow(
                    color: const ui.Color(
                      0xff000000,
                    ).withValues(alpha: ink.a * .22),
                    offset: ui.Offset(0, size * .055),
                    blurRadius: size * .065,
                  ),
                ]
              : null,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
      textAlign: ui.TextAlign.center,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: box.width);
    c.save();
    try {
      c.clipRect(box);
      painter.paint(
        c,
        ui.Offset(
          box.center.dx - painter.width / 2,
          box.center.dy - painter.height / 2,
        ),
      );
    } finally {
      c.restore();
      painter.dispose();
    }
  }
}
