part of 'frame_renderer.dart';

/// Reconstructed from the packaged covers recorded in extended/specs.json.
/// The blurred copy is a background decoration only: the actual photo is
/// composited by FrameRenderer with its original aspect and complete bounds.
extension _ExtendedBrandPainting on FrameRenderer {
  void _drawExtendedBrandSurface(
    Canvas c,
    ui.Image image,
    FrameGeometry g,
    PhotoData data,
    FrameStyle style,
    BrandWatermarkTemplate t,
    Color surface,
  ) {
    if (!style.border) return;
    final glass = switch (t.layout) {
      BrandWatermarkLayout.glassRight ||
      BrandWatermarkLayout.glassBottom ||
      BrandWatermarkLayout.glassPortrait ||
      BrandWatermarkLayout.glassArticle => true,
      _ => false,
    };
    if (!glass) return;
    final p = g.photo, bounds = Offset.zero & g.size;
    final s = p.shortestSide;
    if (s < 2) return;
    c.save();
    // The ring clip prevents a blurred copy from leaking into an alpha photo.
    c.clipPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(bounds),
        Path()..addRRect(
          RRect.fromRectAndRadius(p, Radius.circular(s * t.cornerRadius)),
        ),
      ),
      doAntiAlias: false,
    );
    final src = _coverRect(image, bounds.size);
    c.drawImageRect(
      image,
      src,
      bounds.inflate(s * .12),
      photoPaint(style)
        ..filterQuality = FilterQuality.low
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: s * .036,
          sigmaY: s * .036,
          tileMode: ui.TileMode.clamp,
        ),
    );
    c.drawRect(bounds, Paint()..color = const Color(0x24182424));
    // The narrow translucent rim is visible on the original glass boards.
    final rim = math.max(.6, s * .0025);
    c.drawRect(
      bounds.deflate(rim / 2),
      Paint()
        ..color = const Color(0x66ffffff)
        ..style = PaintingStyle.stroke
        ..strokeWidth = rim,
    );
    c.restore();
    if (t.layout == BrandWatermarkLayout.glassArticle) {
      final m = s * style.borderScale;
      final card = Rect.fromLTRB(
        p.left - m * (20 / 249),
        p.top - m * (63 / 249),
        p.right + m * (19 / 249),
        p.bottom + m * (39 / 249),
      );
      if (style.paperShadow) {
        c.drawShadow(
          Path()..addRect(card),
          const Color(0x55000000),
          s * .019,
          false,
        );
      }
      c.drawRect(card, Paint()..color = const Color(0xffffffff));
    }
  }

  void _drawExtendedBrandCaption(
    Canvas c,
    FrameGeometry g,
    PhotoData data,
    FrameStyle style,
    BrandWatermarkTemplate t,
    ui.Image? logo,
    Color normalInk,
    List<Color> palette,
  ) {
    if (!style.watermark) return;
    final p = g.photo, bounds = Offset.zero & g.size;
    final s = p.shortestSide;
    if (s < 2) return;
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
    final signature = style.signature.trim(), subtitle = style.subtitle.trim();
    final textScale = style.recipeOptions.textScale.clamp(.65, 1.5);
    final glass = switch (t.layout) {
      BrandWatermarkLayout.glassRight ||
      BrandWatermarkLayout.glassBottom ||
      BrandWatermarkLayout.glassPortrait => true,
      _ => false,
    };
    final color = (glass ? const Color(0xffffffff) : normalInk).withValues(
      alpha: style.opacity,
    );
    void pair(
      Rect area,
      String main,
      String sub,
      double size, [
      TextAlign align = TextAlign.left,
    ]) {
      _pair(
        c,
        area,
        main,
        sub,
        color,
        size * textScale,
        align,
        tabular: true,
        shadow: glass,
      );
    }

    void mark(Rect box, {Alignment align = Alignment.center}) {
      _brandLogo(c, data, style, logo, box, color, align: align);
    }

    if (!style.border) {
      _overlay(
        c,
        p,
        s,
        signature.isEmpty ? model : signature,
        _join([subtitle, exposure]),
        style.corner,
        style.opacity,
        logo,
        finePrint: true,
      );
      return;
    }
    final footer = Rect.fromLTRB(p.left, p.bottom, p.right, bounds.bottom);
    final header = Rect.fromLTRB(p.left, 0, p.right, p.top);
    switch (t.layout) {
      case BrandWatermarkLayout.sonyArchive:
        mark(
          Rect.fromLTWH(
            p.left,
            header.height * .26,
            s * .18,
            math.min(s * .045, header.height * .36),
          ),
          align: Alignment.centerLeft,
        );
        pair(
          Rect.fromLTWH(
            p.left,
            header.height * .64,
            p.width * .55,
            header.height * .22,
          ),
          model,
          '',
          s * .0135,
        );
        final left = Rect.fromLTRB(
          p.left,
          footer.top + s * .028,
          p.left + p.width * .57,
          footer.bottom - s * .016,
        );
        _extendedArchiveLines(
          c,
          left,
          signature,
          date,
          exposure,
          subtitle,
          color,
          s,
          textScale,
        );
        _extendedColorBand(
          c,
          Rect.fromLTWH(
            p.right - p.width * .354,
            footer.top + footer.height * .268,
            p.width * .354,
            s * .037,
          ),
          palette,
        );
      case BrandWatermarkLayout.sonyColorPage:
        pair(
          Rect.fromLTRB(
            p.left,
            header.top + header.height * .20,
            p.right,
            header.bottom - header.height * .14,
          ),
          signature,
          _join([subtitle, date]),
          s * .036,
        );
        _extendedColorBand(
          c,
          Rect.fromLTWH(
            p.left,
            footer.top + footer.height * .268,
            p.width * .354,
            s * .037,
          ),
          palette,
        );
        final right = Rect.fromLTRB(
          p.left + p.width * .46,
          footer.top + s * .025,
          p.right,
          footer.bottom - s * .015,
        );
        pair(right, model, _join([lens, exposure]), s * .024, TextAlign.right);
      case BrandWatermarkLayout.glassRight:
        final rail = Rect.fromLTRB(p.right, p.top, bounds.right, p.bottom);
        mark(
          Rect.fromCenter(
            center: Offset(
              rail.left + rail.width * .52,
              p.top + p.height * .171,
            ),
            width: rail.width * .50,
            height: p.height * .05,
          ),
        );
        _extendedGlassRail(c, rail, data, style, color, textScale);
      case BrandWatermarkLayout.glassBottom:
      case BrandWatermarkLayout.glassPortrait:
        final row = Rect.fromLTWH(
          p.left,
          footer.top + footer.height * .17,
          p.width,
          footer.height * .40,
        );
        _extendedInlineDevice(
          c,
          row,
          data,
          style,
          t,
          logo,
          model,
          color,
          s,
          textScale,
        );
        final second = t.referenceCover == '194-1' ? date : exposure;
        pair(
          Rect.fromLTRB(
            p.left,
            row.bottom,
            p.right,
            footer.bottom - footer.height * .16,
          ),
          second,
          subtitle,
          s * .0155,
          TextAlign.center,
        );
      case BrandWatermarkLayout.glassArticle:
        final m = s * style.borderScale;
        final headerHeight = math.max(0.0, p.top - (p.top - m * (63 / 249)));
        if (signature.isNotEmpty || subtitle.isNotEmpty) {
          // No stock person/author/avatar is fabricated for an empty profile.
          pair(
            Rect.fromLTWH(
              p.left,
              p.top - headerHeight * .78,
              p.width,
              headerHeight * .55,
            ),
            signature,
            subtitle,
            s * .037,
          );
        }
        final bottom = Rect.fromLTWH(
          p.left,
          p.bottom + m * .028,
          p.width,
          m * .105,
        );
        mark(
          Rect.fromLTWH(bottom.left, bottom.top, s * .17, bottom.height * .70),
          align: Alignment.centerLeft,
        );
        pair(
          Rect.fromLTRB(
            bottom.left + s * .22,
            bottom.top,
            bottom.right,
            bottom.bottom,
          ),
          model,
          exposure,
          s * .019,
          TextAlign.right,
        );
      case BrandWatermarkLayout.leicaXiaomi:
        mark(
          Rect.fromCenter(
            center: Offset(header.center.dx, header.top + header.height * .43),
            width: s * .115,
            height: math.min(s * .043, header.height * .35),
          ),
        );
        // The source's "Xiaomi 15 Ultra" is a captured-model line, not the
        // unrelated gold "ultra" resource found in the package.
        pair(
          Rect.fromLTRB(
            p.left,
            footer.top + footer.height * .21,
            p.right,
            footer.top + footer.height * .55,
          ),
          model,
          '',
          s * .0265,
          TextAlign.center,
        );
        pair(
          Rect.fromLTRB(
            p.left,
            footer.top + footer.height * .55,
            p.right,
            footer.bottom - footer.height * .10,
          ),
          exposure,
          _join([signature, subtitle]),
          s * .015,
          TextAlign.center,
        );
      default:
        break;
    }
  }

  void _extendedArchiveLines(
    Canvas c,
    Rect area,
    String title,
    String date,
    String exposure,
    String note,
    Color ink,
    double s,
    double textScale,
  ) {
    if (area.isEmpty) return;
    final rows = <(String, double)>[
      if (title.isNotEmpty) (title, .035),
      if (date.isNotEmpty) (date, .012),
      if (exposure.isNotEmpty) (exposure, .014),
      if (note.isNotEmpty) (note, .012),
    ];
    if (rows.isEmpty) return;
    // Keep the baseline cadence rather than inventing coordinates/GPS text.
    var top = area.top;
    for (final (line, scale) in rows) {
      final size = s * scale * textScale;
      final height = math.min(area.bottom - top, size * 1.5);
      if (height <= 0) break;
      _pair(
        c,
        Rect.fromLTWH(area.left, top, area.width, height),
        line,
        '',
        ink,
        size,
        TextAlign.left,
        tabular: true,
      );
      top += height + s * .008;
    }
  }

  void _extendedColorBand(Canvas c, Rect box, List<Color> palette) {
    if (box.isEmpty) return;
    final colors = palette.isEmpty ? FrameRenderer.fallbackPalette : palette;
    for (var i = 0; i < 5; i++) {
      final index = (i / 4) * (colors.length - 1);
      final low = index.floor(), high = index.ceil();
      final color = Color.lerp(colors[low], colors[high], index - low)!;
      c.drawRect(
        Rect.fromLTRB(
          box.left + box.width * i / 5,
          box.top,
          box.left + box.width * (i + 1) / 5,
          box.bottom,
        ),
        Paint()..color = color,
      );
    }
  }

  void _extendedGlassRail(
    Canvas c,
    Rect rail,
    PhotoData data,
    FrameStyle style,
    Color ink,
    double textScale,
  ) {
    const fields = [
      PhotoField.aperture,
      PhotoField.focal,
      PhotoField.shutter,
      PhotoField.iso,
    ];
    const labels = ['F', 'mm', 'S', 'ISO'];
    for (var i = 0; i < fields.length; i++) {
      final field = fields[i];
      if (!style.fields.contains(field)) continue;
      var value = (data.fields[field] ?? '').trim();
      if (value.isEmpty) continue;
      if (field == PhotoField.aperture) {
        value = value.replaceFirst(
          RegExp(r'^f\s*[/ ]?', caseSensitive: false),
          '',
        );
      } else if (field == PhotoField.focal) {
        value = value.replaceFirst(RegExp(r'\s*mm$', caseSensitive: false), '');
      } else if (field == PhotoField.shutter) {
        // Source's S cell uses the reciprocal denominator (S 100 for 1/100).
        value = value
            .replaceFirst(RegExp(r'^1\s*/\s*'), '')
            .replaceFirst(RegExp(r'\s*s$', caseSensitive: false), '');
      } else if (field == PhotoField.iso) {
        value = value.replaceFirst(
          RegExp(r'^iso\s*', caseSensitive: false),
          '',
        );
      }
      final cy = rail.top + rail.height * (.331 + .168 * i);
      final badge = Rect.fromCenter(
        center: Offset(rail.left + rail.width * .625, cy),
        width: rail.width * .32,
        height: rail.height * .07,
      );
      c.drawRRect(
        RRect.fromRectAndRadius(badge, Radius.circular(badge.height * .06)),
        Paint()
          ..color = ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(.5, rail.shortestSide * .006),
      );
      _pair(
        c,
        badge.deflate(badge.height * .06),
        value,
        '',
        ink,
        badge.height * .43 * textScale,
        TextAlign.center,
        tabular: true,
        // PhotoBy draws this rail with its Helvetica-class UI face at regular
        // weight; leaving the family unset fell back to the platform default
        // (SF in production, Ahem in headless audits) and the shell drew the
        // cells semibold, which read much heavier than the original.
        family: 'Helvetica Neue',
        weight: FontWeight.w400,
      );
      _pair(
        c,
        Rect.fromLTRB(
          rail.left + rail.width * .14,
          badge.top,
          badge.left - rail.width * .06,
          badge.bottom,
        ),
        labels[i],
        '',
        ink,
        badge.height * .46 * textScale,
        TextAlign.center,
        tabular: true,
        family: 'Helvetica Neue',
        weight: FontWeight.w400,
      );
    }
  }

  void _extendedInlineDevice(
    Canvas c,
    Rect row,
    PhotoData data,
    FrameStyle style,
    BrandWatermarkTemplate template,
    ui.Image? logo,
    String model,
    Color ink,
    double s,
    double textScale,
  ) {
    final family = BrandCatalog.brandById(template.brandId)?.englishName ?? '';
    final device = family.isEmpty
        ? model
        : model.replaceFirst(
            RegExp(
              '^${RegExp.escape(family)}'
              r'\s*',
              caseSensitive: false,
            ),
            '',
          );
    final textSize = s * .0185 * textScale;
    final text = TextPainter(
      text: TextSpan(
        text: device,
        style: TextStyle(
          fontSize: textSize,
          color: ink,
          fontFamily: 'Helvetica Neue',
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: row.width * .55);
    try {
      final markH = math.min(row.height * .59, s * .033);
      final asset = BrandAssets.logoFor(data, style);
      final bitmap = asset == null
          ? null
          : BrandAssets.instance.bitmap(asset.assetPath);
      final image = logo ?? bitmap?.image;
      final ratio = image == null
          ? 0.0
          : (bitmap != null && identical(image, bitmap.image)
                ? bitmap.inkBounds.width / bitmap.inkBounds.height
                : image.width / image.height);
      final markW = math.min(row.width * .26, markH * ratio);
      final gap = device.isEmpty || markW == 0 ? 0.0 : s * .009;
      final total = markW + gap + (device.isEmpty ? 0 : text.width);
      final start = row.center.dx - total / 2;
      if (markW > 0) {
        _brandLogo(
          c,
          data,
          style,
          logo,
          Rect.fromCenter(
            center: Offset(start + markW / 2, row.center.dy),
            width: markW,
            height: markH,
          ),
          ink,
        );
      }
      if (device.isNotEmpty) {
        c.save();
        c.clipRect(row);
        text.paint(
          c,
          Offset(start + markW + gap, row.center.dy - text.height / 2),
        );
        c.restore();
      }
    } finally {
      text.dispose();
    }
  }
}
