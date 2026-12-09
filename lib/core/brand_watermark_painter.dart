part of 'frame_renderer.dart';

extension _BrandWatermarkPainting on FrameRenderer {
  void _brandLogo(
    Canvas c,
    PhotoData photo,
    FrameStyle style,
    ui.Image? custom,
    Rect box,
    Color ink, {
    Alignment align = Alignment.center,
    bool preserveInk = false,
    bool forceInk = false,
  }) {
    if (box.isEmpty) return;
    final asset = BrandAssets.logoFor(photo, style);
    final bitmap = asset == null
        ? null
        : BrandAssets.instance.bitmap(asset.assetPath);
    final image = custom ?? bitmap?.image;
    if (image == null) return;
    final src = bitmap != null && identical(image, bitmap.image)
        ? bitmap.inkBounds
        : Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    final fit = applyBoxFit(BoxFit.contain, src.size, box.size).destination;
    final paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..color = const Color(0xffffffff).withValues(alpha: style.opacity);
    if (forceInk ||
        (!preserveInk &&
            bitmap?.monochrome == true &&
            ink.computeLuminance() > .5 &&
            identical(image, bitmap?.image))) {
      paint.colorFilter = ColorFilter.mode(
        ink.withValues(alpha: 1),
        BlendMode.srcIn,
      );
    }
    c.drawImageRect(image, src, align.inscribe(fit, box), paint);
  }

  void _drawBrandCaption(
    Canvas c,
    FrameGeometry g,
    PhotoData data,
    FrameStyle style,
    BrandWatermarkTemplate t,
    ui.Image? logo,
    Color normalInk,
    List<Color> palette,
  ) {
    final p = g.photo, bounds = Offset.zero & g.size;
    final s = p.shortestSide;
    if (s < 2) return;
    if (t.layout == BrandWatermarkLayout.hasselbladInsetMark) {
      _drawHasselbladInset(c, data, style, p, logo);
      return;
    }
    if (style.border &&
        t.layout == BrandWatermarkLayout.hasselbladInfoBar &&
        g.size.height > p.bottom) {
      _drawHasselbladInfoBar(c, g, data, style, logo, normalInk);
      return;
    }
    if (style.border &&
        t.layout == BrandWatermarkLayout.hasselbladModelLensBar &&
        g.size.height > p.bottom) {
      _drawHasselbladModelLensBar(c, g, data, style, logo, normalInk);
      return;
    }
    if (style.border &&
        t.layout == BrandWatermarkLayout.hasselbladCenteredDevice &&
        g.size.height > p.bottom) {
      _drawHasselbladCenteredDevice(c, g, data, style, logo, normalInk);
      return;
    }
    if (t.layout == BrandWatermarkLayout.centeredBrandStamp) {
      if (style.brandLogoId != 'none' || style.logo != null) {
        _brandLogo(
          c,
          data,
          style,
          logo,
          Rect.fromCenter(
            center: p.center,
            width: p.width * 246 / 684,
            height: p.height * 35 / 1026,
          ),
          const Color(0xffffffff).withValues(alpha: style.opacity),
          forceInk: true,
        );
      }
      return;
    }
    if (t.personal) {
      _drawPersonalBrand(c, g, data, style, t, logo, normalInk);
      return;
    }
    if (t.layout == BrandWatermarkLayout.dualBrandBar) {
      _drawDualBrandBar(c, g, data, style, logo, normalInk);
      return;
    }
    if (t.layout == BrandWatermarkLayout.deviceOverlay) {
      final profile = DeviceOverlayProfile.byCover(t.referenceCover);
      if (profile == null) return;
      if (style.brandLogoId == 'none' && style.logo == null) return;
      for (final part in profile.parts) {
        final r = Rect.fromLTWH(
          p.left + p.width * part.left,
          p.top + p.height * part.top,
          p.width * part.width,
          p.height * part.height,
        );
        // Default device composites retain their native gold/red/white ink.
        // Explicit user substitutions still use the chosen mark, never both.
        _brandLogo(
          c,
          data,
          style,
          logo,
          r,
          Color(part.ink ?? 0xffffffff),
          preserveInk:
              style.brandLogoId == null &&
              !style.autoBrandLogo &&
              style.logo == null,
        );
      }
      return;
    }
    if (t.extended) {
      _drawExtendedBrandCaption(c, g, data, style, t, logo, normalInk, palette);
      return;
    }
    if (const {
      BrandWatermarkLayout.signatureOverlay,
      BrandWatermarkLayout.leftBrandRail,
      BrandWatermarkLayout.deviceBadge,
      BrandWatermarkLayout.leicaCentenary,
      BrandWatermarkLayout.inlineBrandOverlay,
      BrandWatermarkLayout.moonSignature,
    }.contains(t.layout)) {
      _drawSupplementBrandCaption(c, g, data, style, t, logo, normalInk);
      return;
    }
    final over =
        !style.border || t.layout == BrandWatermarkLayout.floatingBadge;
    final color = over
        ? Color(t.brandInk ?? 0xffffffff).withValues(alpha: style.opacity)
        : normalInk;
    String field(PhotoField f) =>
        style.fields.contains(f) ? (data.fields[f] ?? '').trim() : '';
    final model = field(PhotoField.camera);
    final lens = field(PhotoField.lens);
    final exposure = _join([
      field(PhotoField.focal),
      field(PhotoField.aperture),
      field(PhotoField.shutter),
      field(PhotoField.iso),
    ]);
    final date = field(PhotoField.captureDate);
    final title = style.signature.trim().isEmpty
        ? model
        : style.signature.trim();
    final subtitle = style.subtitle.trim();
    final captionMain = switch (t.caption) {
      BrandCaptionContent.all => _join([title, exposure]),
      BrandCaptionContent.device => title,
      BrandCaptionContent.exposure => exposure,
      BrandCaptionContent.none => style.signature.trim(),
    };
    final captionSub = switch (t.caption) {
      BrandCaptionContent.device => _join([lens, subtitle]),
      BrandCaptionContent.none => subtitle,
      _ => _join([subtitle, date]),
    };
    final footer = Rect.fromLTRB(p.left, p.bottom, p.right, bounds.bottom);
    final f = footer.deflate(math.min(s * .025, footer.height * .10));
    void mark(Rect box, {Alignment align = Alignment.center}) =>
        _brandLogo(c, data, style, logo, box, color, align: align);
    void pair(
      Rect box,
      String main,
      String sub,
      double size, [
      TextAlign align = TextAlign.center,
    ]) => _pair(c, box, main, sub, color, size, align, tabular: true);
    if (over) {
      final center = Offset(p.center.dx, p.bottom - s * .08);
      final h = s * .035;
      mark(Rect.fromCenter(center: center, width: s * .28, height: h));
      if (captionMain.isNotEmpty || captionSub.isNotEmpty) {
        pair(
          Rect.fromLTWH(
            p.left + s * .04,
            center.dy + h * .65,
            p.width - s * .08,
            s * .035,
          ),
          captionMain,
          captionSub,
          s * .017,
        );
      }
      return;
    }
    switch (t.layout) {
      case BrandWatermarkLayout.leftBadge:
        final row = Rect.fromCenter(
          center: f.center,
          width: math.min(f.width, s * .50),
          height: f.height * .70,
        );
        mark(Rect.fromLTWH(row.left, row.top, row.width * .22, row.height));
        pair(
          Rect.fromLTWH(
            row.left + row.width * .26,
            row.top,
            row.width * .20,
            row.height,
          ),
          model,
          '',
          s * .014,
          TextAlign.left,
        );
        c.drawLine(
          Offset(row.left + row.width * .48, row.top + row.height * .22),
          Offset(row.left + row.width * .48, row.bottom - row.height * .22),
          Paint()
            ..color = color.withValues(alpha: .35)
            ..strokeWidth = math.max(.5, s * .0006),
        );
        pair(
          Rect.fromLTWH(
            row.left + row.width * .52,
            row.top,
            row.width * .48,
            row.height,
          ),
          exposure,
          _join([subtitle, date]),
          s * .0105,
          TextAlign.left,
        );
      case BrandWatermarkLayout.centeredBadge:
      case BrandWatermarkLayout.gallery:
      case BrandWatermarkLayout.shadowCard:
      case BrandWatermarkLayout.minimalFooter:
        final thin = t.layout == BrandWatermarkLayout.minimalFooter;
        final logoHeight = math.min(f.height * .35, s * (thin ? .018 : .035));
        final center = Offset(f.center.dx, f.top + f.height * .37);
        mark(
          Rect.fromCenter(
            center: center,
            width: s * (thin ? .20 : .30),
            height: logoHeight,
          ),
        );
        pair(
          Rect.fromLTWH(
            f.left,
            center.dy + logoHeight * .8,
            f.width,
            math.max(1, f.bottom - center.dy - logoHeight * .8),
          ),
          captionMain,
          captionSub,
          s * (thin ? .008 : .014),
        );
      case BrandWatermarkLayout.stackedCard:
        final h = math.min(f.height * .22, s * .033);
        mark(
          Rect.fromCenter(
            center: Offset(f.center.dx, f.top + f.height * .25),
            width: s * .43,
            height: h,
          ),
        );
        pair(
          Rect.fromLTWH(
            f.left,
            f.top + f.height * .43,
            f.width,
            f.height * .50,
          ),
          title,
          _join([lens, exposure, subtitle, date]),
          s * .014,
        );
      case BrandWatermarkLayout.tripleRail:
        final gap = s * .022;
        final centerW = math.min(f.width * .16, s * .12);
        final markBox = Rect.fromCenter(
          center: f.center,
          width: centerW,
          height: math.min(f.height * .52, s * .043),
        );
        final a = Rect.fromLTRB(f.left, f.top, markBox.left - gap, f.bottom);
        final b = Rect.fromLTRB(markBox.right + gap, f.top, f.right, f.bottom);
        pair(a, title, _join([lens, date]), s * .015, TextAlign.left);
        mark(markBox);
        pair(b, exposure, subtitle, s * .014, TextAlign.right);
      case BrandWatermarkLayout.hasselbladInfoBar:
      case BrandWatermarkLayout.splitSignature:
        final icon = Rect.fromLTWH(f.right - s * .08, f.top, s * .08, f.height);
        pair(
          Rect.fromLTRB(f.left, f.top, icon.left - s * .03, f.bottom),
          title,
          _join([exposure, subtitle, date]),
          s * .014,
          TextAlign.left,
        );
        mark(icon);
      case BrandWatermarkLayout.parameterGrid:
        final header = Rect.fromLTWH(f.left, f.top, f.width, f.height * .33);
        final iconH = math.min(s * .038, header.height * .72);
        if (t.cameraBrandId == 'leica') {
          final center = header.center;
          pair(
            Rect.fromLTWH(
              center.dx - s * .20,
              header.top,
              s * .22,
              header.height,
            ),
            title,
            '',
            s * .019,
            TextAlign.right,
          );
          mark(
            Rect.fromCenter(
              center: Offset(center.dx + s * .065, center.dy),
              width: iconH,
              height: iconH,
            ),
          );
        } else {
          mark(
            Rect.fromCenter(
              center: header.center,
              width: s * .27,
              height: iconH,
            ),
          );
        }
        _brandGrid(
          c,
          Rect.fromLTRB(
            f.left + f.width * .20,
            f.top + f.height * .41,
            f.right - f.width * .20,
            f.bottom,
          ),
          data,
          style,
          color,
          vertical: false,
        );
      case BrandWatermarkLayout.verticalGrid:
        final rail = Rect.fromLTRB(
          p.right + s * .04,
          p.top,
          bounds.right - s * .045,
          p.bottom,
        );
        _brandGrid(
          c,
          Rect.fromLTWH(rail.left, rail.top, rail.width, rail.height * .70),
          data,
          style,
          color,
          vertical: true,
        );
        pair(
          Rect.fromLTWH(
            rail.left,
            rail.top + rail.height * .72,
            rail.width,
            rail.height * .10,
          ),
          title,
          subtitle,
          s * .025,
        );
        mark(
          Rect.fromLTWH(
            rail.left + rail.width * .17,
            rail.bottom - rail.height * .15,
            rail.width * .66,
            rail.height * .08,
          ),
        );
      case BrandWatermarkLayout.verticalSignature:
        final rail = Rect.fromLTRB(
          p.right + s * .04,
          p.top,
          bounds.right - s * .04,
          p.bottom,
        );
        mark(
          Rect.fromLTWH(
            rail.left,
            rail.top + rail.height * .30,
            rail.width,
            rail.height * .14,
          ),
        );
        pair(
          Rect.fromLTWH(
            rail.left,
            rail.top + rail.height * .48,
            rail.width,
            rail.height * .24,
          ),
          title,
          _join([exposure, subtitle]),
          s * .020,
        );
      case BrandWatermarkLayout.topAndBottom:
        mark(
          Rect.fromCenter(
            center: Offset(p.center.dx, p.top * .50),
            width: s * .28,
            height: math.min(p.top * .4, s * .025),
          ),
        );
        pair(f, title, _join([exposure, subtitle]), s * .019);
      case BrandWatermarkLayout.articleFooter:
        mark(
          Rect.fromLTWH(f.left, f.top, s * .18, f.height),
          align: Alignment.centerLeft,
        );
        pair(
          Rect.fromLTRB(f.left + s * .23, f.top, f.right, f.bottom),
          title,
          _join([exposure, subtitle, date]),
          s * .023,
          TextAlign.right,
        );
      case BrandWatermarkLayout.floatingBadge:
        break;
      default:
        _drawSupplementBrandCaption(c, g, data, style, t, logo, normalInk);
    }
  }

  void _drawHasselbladCenteredDevice(
    Canvas c,
    FrameGeometry g,
    PhotoData data,
    FrameStyle style,
    ui.Image? custom,
    Color ink,
  ) {
    final p = g.photo;
    final footer = Rect.fromLTRB(0, p.bottom, g.size.width, g.size.height);
    final wide = p.width >= p.height;
    final u = math.min(
      p.width / (wide ? 1438 : 996),
      footer.height / (wide ? 133 : 135),
    );
    final scale = style.recipeOptions.textScale;
    String label(PhotoField key, String override) {
      final str = override.trim().isNotEmpty
          ? override
          : (style.fields.contains(key) ? data.fields[key] ?? '' : '');
      return str.trim().replaceAll(RegExp(r'\s+'), ' ');
    }

    void line(
      String value,
      double size,
      double centerY,
      double maxHeight,
      double opacity,
    ) {
      if (value.isEmpty || maxHeight <= 0) return;
      final text = TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(
            color: ink.withValues(alpha: style.opacity * opacity),
            fontSize: size * u * scale,
            fontFamily: 'Helvetica Neue',
            fontFamilyFallback: const ['PingFang SC'],
            fontWeight: FontWeight.w400,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final fit = math.min(
        1.0,
        math.min(
          p.width * .94 / math.max(1, text.width),
          maxHeight / math.max(1, text.height),
        ),
      );
      c.save();
      try {
        c.translate(footer.center.dx, centerY);
        c.scale(fit);
        text.paint(c, Offset(-text.width / 2, -text.height / 2));
      } finally {
        c.restore();
        text.dispose();
      }
    }

    final markY = wide ? 13.5 / 133 : 43.5 / 135;
    final titleY = wide ? 74 / 133 : 83 / 135;
    final lensY = wide ? 113 / 133 : 105 / 135;
    c.save();
    c.clipRect(footer);
    try {
      _brandLogo(
        c,
        data,
        style,
        custom,
        Rect.fromCenter(
          center: Offset(footer.center.dx, footer.top + footer.height * markY),
          width: (wide ? 35 : 38) * u,
          height: (wide ? 27 : 30) * u,
        ),
        ink,
      );
      line(
        label(PhotoField.camera, style.signature),
        wide ? 47 : 16,
        footer.top + footer.height * titleY,
        footer.height * (wide ? .39 : .15),
        1,
      );
      // The original's lens line falls off the landscape canvas. Keep the
      // three anchors and put the optional lens fully inside the footer.
      line(
        label(PhotoField.lens, style.subtitle),
        wide ? 35 : 15,
        footer.top + footer.height * lensY,
        footer.height * (wide ? .24 : .13),
        wide ? 1 : .55,
      );
    } finally {
      c.restore();
    }
  }

  void _drawHasselbladModelLensBar(
    Canvas c,
    FrameGeometry g,
    PhotoData data,
    FrameStyle style,
    ui.Image? custom,
    Color ink,
  ) {
    final p = g.photo;
    final footer = Rect.fromLTRB(0, p.bottom, g.size.width, g.size.height);
    final wide = p.width >= p.height;
    final u = math.min(
      p.width / (wide ? 1440 : 1026),
      footer.height / (wide ? 88 : 93),
    );
    String field(PhotoField key) =>
        style.fields.contains(key) ? data.fields[key]?.trim() ?? '' : '';
    String singleLine(String text) =>
        text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final title = singleLine(
      style.signature.trim().isEmpty
          ? field(PhotoField.camera)
          : style.signature,
    );
    final lens = singleLine(
      style.subtitle.trim().isEmpty ? field(PhotoField.lens) : style.subtitle,
    );
    final hasMark = custom != null || BrandAssets.logoFor(data, style) != null;
    final rightPad = (wide ? 31.5 : 34) * u;
    final left = footer.left + (wide ? 16.5 : 17.5) * u;
    final markWidth = (wide ? 49 : 44) * u;
    final mark = Rect.fromCenter(
      center: Offset(footer.right - rightPad - markWidth / 2, footer.center.dy),
      width: markWidth,
      height: (wide ? 39 : 36) * u,
    );
    final textRight = hasMark ? mark.left - 20 * u : footer.right - rightPad;
    final pair = title.isNotEmpty && lens.isNotEmpty;
    void renderLine(String value, double size, double y, Color lineInk) {
      if (value.isEmpty || textRight <= left) return;
      final painter = TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(
            color: lineInk,
            fontFamily: 'Helvetica Neue',
            fontFamilyFallback: const ['PingFang SC'],
            fontWeight: FontWeight.w400,
            height: 1,
            fontSize: math.min(
              size * u * style.recipeOptions.textScale,
              footer.height * (pair ? .52 : .90),
            ),
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final fit = math.min(
        1.0,
        (textRight - left) / math.max(1.0, painter.width),
      );
      c.save();
      try {
        c.translate(left, y);
        c.scale(fit);
        painter.paint(c, Offset(0, -painter.height / 2));
      } finally {
        c.restore();
        painter.dispose();
      }
    }

    c.save();
    c.clipRect(footer);
    try {
      renderLine(
        title,
        wide ? (pair ? 43 : 64) : 21,
        footer.top + footer.height * (pair ? .38 : .55),
        ink.withValues(alpha: style.opacity),
      );
      renderLine(
        lens,
        wide ? 29 : 19,
        footer.top + footer.height * (pair ? .73 : .55),
        ink.withValues(alpha: style.opacity * .51),
      );
      if (hasMark) _brandLogo(c, data, style, custom, mark, ink);
    } finally {
      c.restore();
    }
  }

  void _drawHasselbladInfoBar(
    Canvas canvas,
    FrameGeometry geometry,
    PhotoData data,
    FrameStyle style,
    ui.Image? custom,
    Color ink,
  ) {
    final p = geometry.photo;
    final footer = Rect.fromLTRB(
      0,
      p.bottom,
      geometry.size.width,
      geometry.size.height,
    );
    final u = math.min(footer.width / 1440, footer.height / 74);
    final centerY = footer.top + .56 * footer.height;
    final split = footer.left + footer.width * (744 / 1440);
    final pad = 24 * u, gap = 20 * u;
    String field(PhotoField k) =>
        style.fields.contains(k) ? data.fields[k]?.trim() ?? '' : '';
    String oneLine(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ');
    final title = oneLine(style.signature).isEmpty
        ? field(PhotoField.camera)
        : oneLine(style.signature);
    final subtitle = oneLine(style.subtitle);
    final focal = field(PhotoField.focal).replaceFirst(RegExp(r'\s+mm$'), 'mm');
    final aperture = field(PhotoField.aperture);
    final fNumber = aperture.replaceFirst(RegExp(r'^[fƒ]\s*/?\s*'), '');
    final fLabel = fNumber.isEmpty
        ? ''
        : 'f/${int.tryParse(fNumber) != null ? '$fNumber.0' : fNumber}';
    final shutter = field(
      PhotoField.shutter,
    ).replaceFirst(RegExp(r'\s+s$'), '');
    final iso = field(PhotoField.iso).replaceFirst(RegExp(r'^ISO\s*'), '');
    final exposure = [
      focal,
      fLabel,
      shutter,
      if (iso.isNotEmpty) 'ISO$iso',
    ].where((v) => v.isNotEmpty).join(' ');
    final hasLogo = custom != null || BrandAssets.logoFor(data, style) != null;
    final logoSize = 44 * u;
    final rgb = ink.withValues(alpha: style.opacity);
    TextPainter text(String contents, Color color, {double tracking = 0}) =>
        TextPainter(
          text: TextSpan(
            text: contents,
            style: TextStyle(
              color: color,
              fontFamily: 'Helvetica Neue',
              fontFamilyFallback: const ['PingFang SC'],
              fontWeight: FontWeight.w600,
              fontSize: 63 * u * style.recipeOptions.textScale,
              letterSpacing: tracking * u,
              height: 1,
            ),
          ),
          maxLines: 1,
          textDirection: TextDirection.ltr,
        )..layout();

    final titlePainter = text(title, rgb, tracking: .83);
    final subPainter = text(
      subtitle,
      rgb.withValues(alpha: style.opacity * .54),
    );
    final exposurePainter = text(exposure, rgb);
    final leftParts = [
      if (title.isNotEmpty) titlePainter.width,
      if (subtitle.isNotEmpty) subPainter.width,
      if (hasLogo) logoSize,
    ];
    final leftWidth =
        leftParts.fold(0.0, (a, b) => a + b) +
        math.max(0, leftParts.length - 1) * gap;
    final leftMax = math.max(1.0, split - footer.left - 2 * pad);
    canvas.save();
    canvas.clipRect(footer);
    try {
      if (leftParts.isNotEmpty) {
        canvas.save();
        canvas.translate(footer.left + pad, centerY);
        final fit = math.min(1.0, leftMax / math.max(1.0, leftWidth));
        canvas.scale(fit);
        var x = 0.0;
        for (final (value, painter, drop) in [
          (title, titlePainter, 5.0),
          (subtitle, subPainter, 9.0),
        ]) {
          if (value.isEmpty) continue;
          painter.paint(canvas, Offset(x, -painter.height / 2 + drop * u));
          x += painter.width + gap;
        }
        if (hasLogo) {
          _brandLogo(
            canvas,
            data,
            style,
            custom,
            Rect.fromLTWH(x, -logoSize / 2 - 4 * u, logoSize, logoSize),
            rgb,
          );
        }
        canvas.restore();
      }
      if (exposure.isNotEmpty) {
        final start = split + 31 * u;
        if (leftParts.isNotEmpty) {
          canvas.drawLine(
            Offset(split, centerY - 22 * u),
            Offset(split, centerY + 22 * u),
            Paint()
              ..color = rgb.withValues(alpha: style.opacity * .15)
              ..strokeWidth = math.max(.5, 1.2 * u),
          );
        }
        canvas.save();
        canvas.translate(
          leftParts.isEmpty ? footer.left + pad : start,
          centerY,
        );
        final room =
            footer.right -
            (leftParts.isEmpty ? footer.left + pad : start) -
            pad;
        final fit = math.min(
          1.0,
          math.max(1.0, room) / math.max(1.0, exposurePainter.width),
        );
        canvas.scale(fit);
        exposurePainter.paint(
          canvas,
          Offset(0, -exposurePainter.height / 2 + 5 * u),
        );
        canvas.restore();
      }
    } finally {
      canvas.restore();
      titlePainter.dispose();
      subPainter.dispose();
      exposurePainter.dispose();
    }
  }

  void _brandGrid(
    Canvas c,
    Rect box,
    PhotoData data,
    FrameStyle style,
    Color ink, {
    required bool vertical,
  }) {
    if (box.isEmpty) return;
    const fields = [
      PhotoField.shutter,
      PhotoField.iso,
      PhotoField.focal,
      PhotoField.aperture,
    ];
    const labels = ['s', 'ISO', 'mm', 'F'];
    final visible = [
      for (var i = 0; i < fields.length; i++)
        if (style.fields.contains(fields[i]) &&
            (data.fields[fields[i]] ?? '').trim().isNotEmpty)
          i,
    ];
    if (visible.isEmpty) return;
    final cellW = vertical ? box.width : box.width / visible.length;
    final cellH = vertical ? box.height / visible.length : box.height;
    for (var j = 0; j < visible.length; j++) {
      final i = visible[j];
      var value = data.fields[fields[i]]!;
      if (fields[i] == PhotoField.iso) {
        value = value.replaceFirst(
          RegExp(r'^ISO\s*', caseSensitive: false),
          '',
        );
      }
      if (fields[i] == PhotoField.focal) {
        value = value.replaceFirst(RegExp(r'\s*mm$', caseSensitive: false), '');
      }
      if (fields[i] == PhotoField.aperture) {
        value = value.replaceFirst(
          RegExp(r'^[fƒ]\s*/?\s*', caseSensitive: false),
          '',
        );
      }
      final cell = Rect.fromLTWH(
        box.left + (vertical ? 0 : j * cellW),
        box.top + (vertical ? j * cellH : 0),
        cellW,
        cellH,
      );
      final w = math.min(cell.width * .64, cell.height * 1.05);
      final h = math.min(cell.height * .40, w * .52);
      final badge = Rect.fromCenter(
        center: Offset(cell.center.dx, cell.top + cell.height * .34),
        width: w,
        height: h,
      );
      c.drawRRect(
        RRect.fromRectAndRadius(badge, Radius.circular(h * .12)),
        Paint()
          ..color = ink.withValues(alpha: .25)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(.5, h * .025),
      );
      _pair(
        c,
        badge.deflate(h * .06),
        value,
        '',
        ink,
        h * .40,
        TextAlign.center,
        tabular: true,
      );
      _pair(
        c,
        Rect.fromLTWH(
          cell.left,
          badge.bottom + h * .12,
          cell.width,
          math.max(1, cell.bottom - badge.bottom - h * .12),
        ),
        labels[i],
        '',
        ink.withValues(alpha: ink.a * .65),
        h * .30,
        TextAlign.center,
      );
    }
  }
}

extension _DualBrandBarPainting on FrameRenderer {
  void _drawDualBrandBar(
    Canvas c,
    FrameGeometry g,
    PhotoData data,
    FrameStyle style,
    ui.Image? custom,
    Color normalInk,
  ) {
    if (!style.watermark) return;
    final p = g.photo, s = g.photo.shortestSide;
    final ink = (!style.border ? const Color(0xffffffff) : normalInk)
        .withValues(alpha: style.opacity);
    final fontSize = s * (52 / 940) * style.recipeOptions.textScale;
    final first = style.signature.trim().isEmpty
        ? 'MAVIC3'
        : style.signature.trim();
    final second = style.subtitle.trim().isEmpty
        ? 'PRO'
        : style.subtitle.trim();
    final text = TextPainter(
      text: TextSpan(
        style: TextStyle(
          fontSize: fontSize,
          color: ink,
          fontFamily: 'Helvetica Neue',
        ),
        children: [
          TextSpan(
            text: first,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              letterSpacing: -s * .7 / 940,
            ),
          ),
          TextSpan(
            text: ' $second',
            style: TextStyle(
              letterSpacing: s * .75 / 940,
              wordSpacing: s * 4 / 940,
            ),
          ),
        ],
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final primaryAsset = BrandAssets.logoFor(data, style);
    final primary =
        custom ??
        (primaryAsset == null
            ? null
            : BrandAssets.instance.bitmap(primaryAsset.assetPath)?.image);
    final secondary = BrandAssets.secondaryLogoFor(style);
    final bitmap = secondary == null
        ? null
        : BrandAssets.instance.bitmap(secondary.assetPath);
    final logoW = bitmap == null ? 0.0 : s * (110 / 940);
    final markW = primary == null ? 0.0 : s * .070;
    final gap = s * (26 / 940);
    final tail = bitmap == null
        ? 0.0
        : (gap - s * 4 / 940) + s * (2 / 940) + gap + logoW;
    final rawWidth = text.width + tail + (primary == null ? 0 : markW + gap);
    final fit = math.min(1.0, (p.width - s * .08) / rawWidth);
    final y = style.border
        ? p.bottom + (g.size.height - p.bottom) * .474
        : p.bottom - s * .08;
    c.save();
    c.translate(p.center.dx + s * (8 / 940), y);
    c.scale(fit);
    var x = -rawWidth / 2;
    if (primary != null) {
      _brandLogo(
        c,
        data,
        style,
        custom,
        Rect.fromCenter(
          center: Offset(x + markW / 2, 0),
          width: markW,
          height: s * .045,
        ),
        ink,
        forceInk: true,
      );
      x += markW + gap;
    }
    text.paint(c, Offset(x, -text.height / 2));
    x += text.width;
    if (bitmap != null) {
      x += gap - s * 4 / 940;
      c.drawRect(
        Rect.fromCenter(
          center: Offset(x + s / 940, 0),
          width: s * (2 / 940),
          height: s * (28 / 940),
        ),
        Paint()..color = ink,
      );
      x += s * (2 / 940) + gap;
      // The original runtime uses a very small secondary wordmark, unlike its
      // catalogue cover. Preserve this measured size, not a generic badge.
      final size = applyBoxFit(
        BoxFit.contain,
        bitmap.inkBounds.size,
        Size(logoW, s * .04),
      ).destination;
      c.drawImageRect(
        bitmap.image,
        bitmap.inkBounds,
        Rect.fromCenter(
          center: Offset(x + logoW / 2, 0),
          width: size.width,
          height: size.height,
        ),
        Paint()
          ..filterQuality = FilterQuality.high
          ..color = const Color(0xffffffff).withValues(alpha: style.opacity)
          ..colorFilter = ColorFilter.mode(
            ink.withValues(alpha: 1),
            BlendMode.srcIn,
          ),
      );
    }
    c.restore();
    text.dispose();
  }
}
