part of 'frame_renderer.dart';

extension _SupplementBrandPainting on FrameRenderer {
  void _drawSupplementBrandCaption(
    Canvas c,
    FrameGeometry g,
    PhotoData data,
    FrameStyle style,
    BrandWatermarkTemplate t,
    ui.Image? logo,
    Color normalInk,
  ) {
    final p = g.photo, s = g.photo.shortestSide;
    if (s <= 0 || !style.watermark) return;
    String f(PhotoField key) =>
        style.fields.contains(key) ? (data.fields[key] ?? '').trim() : '';
    final device = f(PhotoField.camera);
    final exposure = _join([
      f(PhotoField.focal),
      f(PhotoField.aperture),
      f(PhotoField.shutter),
      f(PhotoField.iso),
    ]);
    final name = style.signature.trim(), note = style.subtitle.trim();
    final ink = t.layout == BrandWatermarkLayout.leftBrandRail && t.darkPaper
        ? const Color(0xff232323).withValues(alpha: style.opacity)
        : t.brandInk == null
        ? normalInk
        : Color(t.brandInk!);
    final fontScale = style.recipeOptions.textScale;
    final footer = Rect.fromLTRB(p.left, p.bottom, p.right, g.size.height);
    final hidden = style.brandLogoId == 'none' && style.logo == null;
    switch (t.layout) {
      case BrandWatermarkLayout.signatureOverlay:
        final fg = const Color(0xffffffff).withValues(alpha: style.opacity);
        if (name.isNotEmpty) {
          _pair(
            c,
            Rect.fromLTWH(
              p.left + s * .05,
              p.bottom - s * .15,
              p.width - s * .10,
              s * .07,
            ),
            name,
            note,
            fg,
            s * .040 * fontScale,
            TextAlign.center,
            family: 'Snell Roundhand',
            italic: true,
          );
        }
        final maker = hidden
            ? ''
            : (BrandCatalog.brandById(
                    BrandAssets.logoFor(data, style)?.brandId ?? t.brandId,
                  )?.englishName ??
                  '');
        _pair(
          c,
          Rect.fromLTWH(
            p.left + s * .04,
            p.bottom - s * .07,
            p.width - s * .08,
            s * .045,
          ),
          _join([maker, device, exposure]),
          '',
          fg,
          s * .020 * fontScale,
          TextAlign.center,
          tabular: true,
        );
      case BrandWatermarkLayout.leftBrandRail:
        if (t.darkPaper && style.border) {
          c.drawRect(footer, Paint()..color = const Color(0xffffffff));
        }
        final safe = footer.deflate(math.min(s * .025, footer.height * .12));
        if (safe.isEmpty) return;
        final left = Rect.fromLTRB(
          safe.left,
          safe.top,
          safe.left + safe.width * .43,
          safe.bottom,
        );
        final right = Rect.fromLTRB(
          safe.left + safe.width * .48,
          safe.top,
          safe.right,
          safe.bottom,
        );
        _brandLogo(
          c,
          data,
          style,
          logo,
          Rect.fromLTWH(left.left, left.top, s * .18, left.height * .43),
          ink,
          align: Alignment.centerLeft,
        );
        _pair(
          c,
          Rect.fromLTRB(
            left.left,
            left.top + left.height * .49,
            left.right,
            left.bottom,
          ),
          _join([name, device]),
          f(PhotoField.captureDate),
          ink,
          s * .011 * fontScale,
          TextAlign.left,
          tabular: true,
        );
        _pair(
          c,
          right,
          f(PhotoField.lens),
          _join([exposure, note]),
          ink,
          s * .014 * fontScale,
          TextAlign.right,
          tabular: true,
        );
      case BrandWatermarkLayout.deviceBadge:
        final safe = footer.deflate(math.min(s * .02, footer.height * .1));
        final center = Offset(safe.center.dx, safe.top + safe.height * .33);
        _pair(
          c,
          Rect.fromLTWH(
            center.dx - s * .31,
            safe.top,
            s * .37,
            safe.height * .55,
          ),
          name.isEmpty ? device : name,
          '',
          ink,
          s * .018 * fontScale,
          TextAlign.right,
          tabular: true,
        );
        _brandLogo(
          c,
          data,
          style,
          logo,
          Rect.fromCenter(
            center: Offset(center.dx + s * .10, center.dy),
            width: s * .034,
            height: s * .034,
          ),
          ink,
        );
        _pair(
          c,
          Rect.fromLTWH(
            safe.left,
            safe.top + safe.height * .56,
            safe.width,
            safe.height * .4,
          ),
          exposure,
          note,
          ink,
          s * .013 * fontScale,
          TextAlign.center,
          tabular: true,
        );
      case BrandWatermarkLayout.leicaCentenary:
        if (!style.border) {
          _overlay(c, p, s, name, note, style.corner, style.opacity, logo);
          return;
        }
        final heading = Rect.fromLTRB(p.left, 0, p.right, p.top);
        if (!hidden) {
          final h = math.min(s * .043, heading.height * .60);
          _brandLogo(
            c,
            data,
            style,
            logo,
            Rect.fromLTWH(heading.left, heading.center.dy - h / 2, h, h),
            const Color(0xffffffff),
            preserveInk: true,
          );
          if (style.logo == null &&
              style.brandLogoId == null &&
              !style.autoBrandLogo) {
            _pair(
              c,
              Rect.fromLTWH(
                heading.left + h + s * .008,
                heading.top,
                s * .10,
                heading.height,
              ),
              '100',
              '',
              const Color(0xffffffff),
              s * .045,
              TextAlign.left,
            );
          }
        }
        _pair(
          c,
          footer.deflate(s * .008),
          name,
          note,
          const Color(0xffffffff).withValues(alpha: style.opacity),
          s * .026 * fontScale,
          TextAlign.left,
        );
      case BrandWatermarkLayout.inlineBrandOverlay:
      case BrandWatermarkLayout.moonSignature:
        final fg = Color(
          t.brandInk ?? 0xffffffff,
        ).withValues(alpha: style.opacity);
        final cy = p.bottom - s * .065;
        final selected =
            style.logo != null ||
            style.brandLogoId != null ||
            style.autoBrandLogo;
        final h = s * .024;
        if (t.layout == BrandWatermarkLayout.moonSignature &&
            !selected &&
            !hidden) {
          final cx = p.center.dx - s * .065;
          c.drawCircle(
            Offset(cx, cy),
            h * .48,
            Paint()
              ..color = const Color(
                0xffdac08b,
              ).withValues(alpha: style.opacity),
          );
          c.drawCircle(
            Offset(cx - h * .14, cy - h * .08),
            h * .31,
            Paint()
              ..color = const Color(
                0xfff2dcaa,
              ).withValues(alpha: style.opacity),
          );
          _pair(
            c,
            Rect.fromLTWH(cx + h * .75, cy - h, p.width * .4, h * 2),
            'Shot on Nikon',
            '',
            fg,
            s * .013 * fontScale,
            TextAlign.left,
          );
        } else if (!hidden) {
          final box = Rect.fromCenter(
            center: Offset(p.center.dx - s * .07, cy),
            width: s * .16,
            height: h,
          );
          _brandLogo(
            c,
            data,
            style,
            logo,
            box,
            fg,
            forceInk: t.brandInk != null,
          );
          _pair(
            c,
            Rect.fromLTWH(box.right + s * .008, cy - h, s * .32, h * 2),
            name.isEmpty ? device : name,
            '',
            fg,
            s * .012 * fontScale,
            TextAlign.left,
            tabular: true,
          );
        }
        _pair(
          c,
          Rect.fromLTWH(
            p.left + s * .04,
            cy + h * .9,
            p.width - s * .08,
            s * .026,
          ),
          exposure,
          note,
          fg,
          s * .011 * fontScale,
          TextAlign.center,
          tabular: true,
        );
      default:
        break;
    }
  }
}
