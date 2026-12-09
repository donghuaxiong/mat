part of 'frame_renderer.dart';

/// 100-1 and 102-1 share the same photographed area and two-line wordmark.
extension _HasselbladInsetPainting on FrameRenderer {
  void _drawHasselbladInset(
    Canvas c,
    PhotoData data,
    FrameStyle style,
    Rect p,
    ui.Image? logo,
  ) {
    final s = p.shortestSide / 888;
    final exposed = style.insetExposure;
    final opacity = style.opacity;
    final useTemplateInk =
        style.logo == null &&
        BrandAssets.logoFor(data, style)?.id == 'hasselblad';
    c.save();
    c.clipRect(p);
    try {
      _brandLogo(
        c,
        data,
        style,
        logo,
        Rect.fromCenter(
          center: Offset(
            p.center.dx + 2 * s,
            p.bottom - (exposed ? 128 : 52) * s,
          ),
          width: 228 * s,
          height: 38 * s,
        ),
        const Color(0xffeee7d9).withValues(alpha: opacity),
        forceInk: useTemplateInk,
        preserveInk: !useTemplateInk,
      );
      String field(PhotoField f) =>
          style.fields.contains(f) ? data.fields[f]?.trim() ?? '' : '';
      if (exposed) {
        final rawF = field(PhotoField.aperture);
        final rawIso = field(PhotoField.iso);
        final values = [
          field(
            PhotoField.focal,
          ).replaceFirst(RegExp(r'\s+mm$', caseSensitive: false), 'mm'),
          if (rawF.isNotEmpty)
            'F${rawF.replaceFirst(RegExp(r'^[fƒ]\s*\/?\s*', caseSensitive: false), '')}',
          field(
            PhotoField.shutter,
          ).replaceFirst(RegExp(r'\s+s$', caseSensitive: false), ''),
          if (rawIso.isNotEmpty)
            'ISO ${rawIso.replaceFirst(RegExp(r'^ISO\s*', caseSensitive: false), '')}',
        ].where((s) => s.isNotEmpty).join('  ');
        if (values.isNotEmpty) {
          final text = TextPainter(
            text: TextSpan(
              text: values.replaceAll(RegExp(r'[\r\n]+'), ' '),
              style: TextStyle(
                // Prefer an already installed font; don't redistribute the
                // original app's font. System geometry is an approximation.
                fontFamily: 'YouSheBiaoTiHei',
                fontFamilyFallback: const ['Menlo'],
                color: const Color(0xffffffff).withValues(alpha: opacity),
                fontStyle: FontStyle.italic,
                fontWeight: FontWeight.w900,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
                fontSize: 29 * s * style.recipeOptions.textScale,
                letterSpacing: .55 * s,
              ),
            ),
            textDirection: TextDirection.ltr,
            maxLines: 1,
          )..layout();
          final fit = math.min(
            1.0,
            math.min(
              p.width * .90 / math.max(1, text.width),
              50 * s / math.max(1, text.height),
            ),
          );
          c.save();
          try {
            c.translate(p.center.dx, p.bottom - 56.5 * s);
            c.scale(fit);
            text.paint(c, Offset(-text.width / 2, -text.height / 2));
          } finally {
            c.restore();
            text.dispose();
          }
        }
      }
      if (style.signature.trim().isNotEmpty ||
          style.subtitle.trim().isNotEmpty) {
        _pair(
          c,
          Rect.fromCenter(
            center: Offset(p.center.dx, p.bottom - 16 * s),
            width: p.width * .92,
            height: 31 * s,
          ),
          style.signature.trim(),
          style.subtitle.trim(),
          const Color(0xffffffff).withValues(alpha: opacity),
          14 * s,
          TextAlign.center,
        );
      }
    } finally {
      c.restore();
    }
  }
}
