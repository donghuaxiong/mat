part of 'frame_renderer.dart';

extension _PersonalBrandPainting on FrameRenderer {
  void _drawPersonalBrand(
    Canvas c,
    FrameGeometry g,
    PhotoData data,
    FrameStyle style,
    BrandWatermarkTemplate t,
    ui.Image? custom,
    Color ink,
  ) {
    if (!style.watermark) return;
    final p = g.photo, s = g.photo.shortestSide;
    if (s <= 0) return;
    final color = ink.withValues(alpha: style.opacity);
    final title = style.signature.trim().isEmpty
        ? 'Mat'
        : style.signature.trim();
    String field(PhotoField f) =>
        style.fields.contains(f) ? (data.fields[f] ?? '').trim() : '';
    var model = field(PhotoField.camera);
    final make = (data.fields[PhotoField.make] ?? '').trim();
    if (make.isNotEmpty &&
        model.toLowerCase().startsWith('${make.toLowerCase()} ')) {
      model = model.substring(make.length).trim();
    }
    final composition = g.composition ?? (Offset.zero & g.size);
    final footer = Rect.fromLTRB(p.left, p.bottom, p.right, composition.bottom);
    if (!style.border) {
      _personalIdentity(
        c,
        Rect.fromLTWH(
          p.left + s * .04,
          p.bottom - s * .13,
          p.width - s * .08,
          s * .09,
        ),
        title,
        style,
        const Color(0xffffffff),
        s * .04,
      );
      return;
    }
    switch (t.layout) {
      case BrandWatermarkLayout.personalHeaderGrid:
        _personalIdentity(
          c,
          Rect.fromLTWH(
            p.left,
            composition.top,
            p.width,
            p.top - composition.top,
          ),
          title,
          style,
          color,
          s * .090,
        );
        _personalDevice(
          c,
          data,
          style,
          custom,
          Rect.fromLTWH(
            footer.left,
            footer.top,
            footer.width,
            footer.height * .32,
          ),
          model,
          color,
          s * .080,
        );
        _personalParameters(
          c,
          Rect.fromLTWH(
            footer.left + footer.width * .285,
            footer.top + footer.height * .468,
            footer.width * .43,
            footer.height * .46,
          ),
          data,
          style,
          color,
        );
      case BrandWatermarkLayout.personalFooterRail:
        _personalCoverFooterRail(
          c,
          data,
          style,
          custom,
          footer,
          title,
          // Unlike 30-1 and 33-1, the 32-1 cover has a complete camera name.
          field(PhotoField.camera),
          _personalCompactExposure(field),
          color,
          s,
        );
      case BrandWatermarkLayout.personalPhotoSignature:
        if (p.width >= p.height) {
          final u = s / 959;
          _personalIdentity(
            c,
            Rect.fromLTWH(
              p.left + 20 * u,
              p.bottom - 78 * u,
              p.width - 40 * u,
              74 * u,
            ),
            title,
            style,
            const Color(0xffffffff),
            38.2 * u,
            overlayPlacement: (
              avatarSide: 54 * u,
              gap: 32 * u,
              nameDrop: -.5 * u,
            ),
          );
          _personalDevice(
            c,
            data,
            style,
            custom,
            footer,
            model,
            color,
            33 * u,
            widePhotoUnit: u,
          );
          break;
        }
        _personalIdentity(
          c,
          Rect.fromLTWH(
            p.left + s * .05,
            p.bottom - s * .12,
            p.width - s * .10,
            s * .085,
          ),
          title,
          style,
          const Color(0xffffffff),
          s * .021,
        );
        _personalDevice(c, data, style, custom, footer, model, color, s * .023);
      default:
        break;
    }
  }

  String _personalCompactExposure(String Function(PhotoField) field) {
    final focal = field(
      PhotoField.focal,
    ).replaceFirst(RegExp(r'\s*mm$', caseSensitive: false), 'mm');
    final rawAperture = field(PhotoField.aperture);
    final f = RegExp(
      r'^(?:[fƒ]\s*/?\s*)?(\d+(?:\.\d+)?)$',
      caseSensitive: false,
    ).firstMatch(rawAperture);
    final aperture = f == null ? rawAperture : 'f/${f.group(1)}';
    final shutter = field(
      PhotoField.shutter,
    ).replaceFirstMapped(RegExp(r'^(\d+/\d+)\s*s$'), (m) => m.group(1)!);
    final rawIso = field(PhotoField.iso);
    final isoNumber = RegExp(
      r'^(?:ISO\s*)?(\d+)$',
      caseSensitive: false,
    ).firstMatch(rawIso);
    final iso = isoNumber == null ? rawIso : 'ISO${isoNumber.group(1)}';
    return [focal, aperture, shutter, iso].where((v) => v.isNotEmpty).join(' ');
  }

  void _personalCoverFooterRail(
    Canvas canvas,
    PhotoData photo,
    FrameStyle style,
    ui.Image? custom,
    Rect footer,
    String identity,
    String model,
    String exposure,
    Color ink,
    double shortestSide,
  ) {
    if (footer.isEmpty) return;
    // 32-1's packaged 684×900 cover: 644px image, 74px footer. The two
    // text blocks are independently anchored, with the divider after
    // the camera badge (not between the camera name and the badge).
    final u = math.min(shortestSide / 644, footer.height / 74);
    final dividerX = footer.right - 172 * u;
    final cameraLeft = footer.left + footer.width * .47;
    final cy = footer.center.dy;
    _personalIdentity(
      canvas,
      Rect.fromLTRB(
        footer.left + 6 * u,
        footer.top,
        cameraLeft - 12 * u,
        footer.bottom,
      ),
      identity,
      style,
      ink,
      14 * u,
      align: TextAlign.left,
      overlayPlacement: (avatarSide: 47 * u, gap: 18 * u, nameDrop: -u),
    );

    final mark = custom != null || BrandAssets.logoFor(photo, style) != null;
    final markBox = Rect.fromCenter(
      center: Offset(dividerX - 32.5 * u, cy + .5 * u),
      width: 36 * u,
      height: 36 * u,
    );
    if (mark) _brandLogo(canvas, photo, style, custom, markBox, ink);
    if ((mark || model.isNotEmpty) && exposure.isNotEmpty) {
      canvas.drawLine(
        Offset(dividerX, cy - 18.5 * u),
        Offset(dividerX, cy + 18.5 * u),
        Paint()
          ..color = ink.withValues(alpha: ink.a * .20)
          ..strokeWidth = 2 * u,
      );
    }

    void label(String value, double left, double right, bool end) {
      if (value.isEmpty || left >= right) return;
      final painter = TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(
            color: ink,
            fontFamily: 'Helvetica Neue',
            fontFamilyFallback: const ['PingFang SC'],
            fontSize: 14.1 * u * style.recipeOptions.textScale,
            fontWeight: FontWeight.w600,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final fit = math.min(
        1.0,
        math.min(
          (right - left) / painter.width,
          footer.height / painter.height,
        ),
      );
      canvas.save();
      try {
        canvas.translate(end ? right : left, cy + 1.8 * u);
        canvas.scale(fit);
        painter.paint(
          canvas,
          Offset(end ? -painter.width : 0, -painter.height / 2),
        );
      } finally {
        canvas.restore();
        painter.dispose();
      }
    }

    label(model, cameraLeft, markBox.left - 20 * u, true);
    label(exposure, dividerX + 20 * u, footer.right - 1.8 * u, false);
  }

  void _personalIdentity(
    Canvas c,
    Rect row,
    String name,
    FrameStyle style,
    Color color,
    double fontSize, {
    TextAlign align = TextAlign.center,
    ({double avatarSide, double gap, double nameDrop})? overlayPlacement,
  }) {
    if (row.isEmpty || style.personalBrand.identityOpacity <= 0) return;
    final avatar = BrandAssets.instance.avatarFor(style);
    final opacity = style.opacity * style.personalBrand.identityOpacity;
    final text = TextPainter(
      text: TextSpan(
        text: name,
        style: TextStyle(
          fontFamily: 'Helvetica Neue',
          fontFamilyFallback: const ['PingFang SC'],
          fontSize: overlayPlacement == null
              ? fontSize * style.recipeOptions.textScale
              : math.min(
                  fontSize * style.recipeOptions.textScale,
                  row.height * .78,
                ),
          fontWeight: FontWeight.w600,
          letterSpacing:
              (style.template as BrandWatermarkTemplate).layout ==
                  BrandWatermarkLayout.personalHeaderGrid
              ? fontSize * .00634
              : null,
          color: color.withValues(alpha: opacity),
        ),
      ),
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    );
    final avatarSide = avatar == null
        ? 0.0
        : overlayPlacement?.avatarSide ??
              row.height *
                  (switch ((style.template as BrandWatermarkTemplate).layout) {
                    BrandWatermarkLayout.personalHeaderGrid => .42,
                    BrandWatermarkLayout.personalPhotoSignature => .80,
                    _ => .64,
                  });
    final gap = avatar == null
        ? 0.0
        : overlayPlacement?.gap ??
              fontSize *
                  (switch ((style.template as BrandWatermarkTemplate).layout) {
                    BrandWatermarkLayout.personalHeaderGrid => .285,
                    BrandWatermarkLayout.personalPhotoSignature => 2.0,
                    _ => 1.2,
                  });
    text.layout(maxWidth: math.max(1, row.width - avatarSide - gap));
    final width = text.width + avatarSide + gap;
    final x = align == TextAlign.left ? row.left : row.center.dx - width / 2;
    // Keep identity inside its assigned strip. The original's overflowing long
    // parameter/name text is not reproduced by clipping away useful content.
    final centerY =
        (style.template as BrandWatermarkTemplate).layout ==
            BrandWatermarkLayout.personalHeaderGrid
        ? row.top + row.height * .776
        : row.center.dy;
    c.save();
    c.clipRect(row);
    if (avatar != null) {
      final rect = Rect.fromCenter(
        center: Offset(x + avatarSide / 2, centerY),
        width: avatarSide,
        height: avatarSide,
      );
      c.save();
      c.clipPath(Path()..addOval(rect));
      final source = applyBoxFit(
        BoxFit.cover,
        Size(avatar.width.toDouble(), avatar.height.toDouble()),
        rect.size,
      ).source;
      c.drawImageRect(
        avatar,
        Alignment.center.inscribe(
          source,
          Rect.fromLTWH(
            0,
            0,
            avatar.width.toDouble(),
            avatar.height.toDouble(),
          ),
        ),
        rect,
        Paint()
          ..filterQuality = FilterQuality.high
          ..color = const Color(0xffffffff).withValues(alpha: opacity),
      );
      c.restore();
    }
    text.paint(
      c,
      Offset(
        x + avatarSide + gap,
        centerY - text.height / 2 + (overlayPlacement?.nameDrop ?? 0),
      ),
    );
    c.restore();
    text.dispose();
  }

  void _personalDevice(
    Canvas c,
    PhotoData data,
    FrameStyle style,
    ui.Image? custom,
    Rect row,
    String model,
    Color ink,
    double fontSize, {
    double? widePhotoUnit,
  }) {
    if (row.isEmpty) return;
    final mark = custom != null || BrandAssets.logoFor(data, style) != null;
    final t = style.template as BrandWatermarkTemplate;
    final rail = t.layout == BrandWatermarkLayout.personalFooterRail;
    final logoWidth = mark
        ? math.min(
            row.width * .35,
            widePhotoUnit != null
                ? 47 * widePhotoUnit
                : fontSize *
                      (rail ||
                              t.layout ==
                                  BrandWatermarkLayout.personalPhotoSignature
                          ? 2.6
                          : 1.35),
          )
        : 0.0;
    final gap = mark
        ? widePhotoUnit == null
              ? fontSize * .40
              : 22 * widePhotoUnit
        : 0.0;
    final dividerHalf = widePhotoUnit == null
        ? fontSize * .2
        : 14 * widePhotoUnit;
    final text = TextPainter(
      text: TextSpan(
        text: model,
        style: TextStyle(
          fontFamily: 'Helvetica Neue',
          fontFamilyFallback: const ['PingFang SC'],
          fontSize: widePhotoUnit == null
              ? fontSize * style.recipeOptions.textScale
              : math.min(
                  fontSize * style.recipeOptions.textScale,
                  row.height * .80,
                ),
          fontWeight: widePhotoUnit == null ? FontWeight.w500 : FontWeight.w600,
          color: ink,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: math.max(1, row.width - logoWidth - gap * 2));
    final w = text.width + (model.isEmpty ? 0 : gap * 2) + logoWidth;
    final x = row.center.dx - w / 2 - (widePhotoUnit ?? 0) * 1.5;
    text.paint(
      c,
      Offset(
        x,
        row.center.dy -
            text.height / 2 -
            (t.layout == BrandWatermarkLayout.personalHeaderGrid
                ? fontSize * .0375
                : (widePhotoUnit ?? 0) * 1.5),
      ),
    );
    if (mark) {
      final xx = x + text.width;
      if (model.isNotEmpty && !rail) {
        c.drawLine(
          Offset(xx + gap, row.center.dy - dividerHalf),
          Offset(xx + gap, row.center.dy + dividerHalf),
          Paint()
            ..color = ink.withValues(alpha: ink.a * .5)
            ..strokeWidth = math.max(
              .5,
              widePhotoUnit == null ? fontSize * .02 : 2 * widePhotoUnit,
            ),
        );
      }
      _brandLogo(
        c,
        data,
        style,
        custom,
        Rect.fromCenter(
          center: Offset(
            xx +
                (model.isEmpty ? 0 : gap * 2) +
                logoWidth / 2 -
                (t.layout == BrandWatermarkLayout.personalHeaderGrid
                    ? fontSize * .1125
                    : 0),
            row.center.dy - (widePhotoUnit ?? 0),
          ),
          width: logoWidth,
          height: widePhotoUnit != null
              ? 16 * widePhotoUnit
              : fontSize *
                    (rail
                        ? 2.6
                        : t.layout ==
                              BrandWatermarkLayout.personalPhotoSignature
                        ? 1.3
                        : .66),
        ),
        ink,
      );
    }
    text.dispose();
  }

  void _personalParameters(
    Canvas c,
    Rect row,
    PhotoData data,
    FrameStyle style,
    Color ink,
  ) {
    const keys = [
      PhotoField.shutter,
      PhotoField.iso,
      PhotoField.focal,
      PhotoField.aperture,
    ];
    const labels = ['S', 'ISO', 'mm', 'F'];
    final gap = row.width * .045, w = (row.width - gap * 3) / 4;
    for (var i = 0; i < 4; i++) {
      final cell = Rect.fromLTWH(
        row.left + i * (w + gap),
        row.top,
        w,
        row.height,
      );
      final box = Rect.fromLTWH(
        cell.left,
        cell.top,
        cell.width,
        cell.height * .5,
      );
      c.drawRRect(
        RRect.fromRectAndRadius(box, Radius.circular(box.height * .12)),
        Paint()
          ..color = ink.withValues(alpha: .35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(.4, row.height * .006),
      );
      final raw = style.fields.contains(keys[i])
          ? (data.fields[keys[i]] ?? '')
          : '';
      final value = raw
          .replaceFirst(RegExp(r'^ISO\s*', caseSensitive: false), '')
          .replaceFirst(RegExp(r'^[/fƒ]+\s*', caseSensitive: false), '')
          .replaceFirst(RegExp(r'\s*(mm|s)$', caseSensitive: false), '')
          .trim();
      final text = TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(
            fontSize: box.height * .9,
            color: ink,
            fontFamily: 'Helvetica Neue',
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final fit = math.min(1.0, (box.width * .9) / math.max(1, text.width));
      c.save();
      c.translate(box.center.dx, box.center.dy);
      c.scale(fit);
      text.paint(c, Offset(-text.width / 2, -text.height / 2));
      c.restore();
      text.dispose();
      _pair(
        c,
        Rect.fromLTWH(
          cell.left,
          box.bottom,
          cell.width,
          cell.bottom - box.bottom,
        ),
        labels[i],
        '',
        ink,
        cell.height * .36,
        TextAlign.center,
      );
    }
  }
}
