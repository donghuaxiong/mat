part of 'frame_renderer.dart';

/// Measured from the installed cover PNGs. Page slots are fixed, but a
/// differently shaped source is contained in its slot, never cropped.
class _BrandEditorialPage {
  const _BrandEditorialPage(this.canvas, this.slot);
  final Size canvas;
  final Rect slot;

  static _BrandEditorialPage forLayout(BrandWatermarkLayout layout) =>
      switch (layout) {
        BrandWatermarkLayout.hasselbladParameterRail =>
          const _BrandEditorialPage(
            Size(684, 710),
            Rect.fromLTWH(52, 52, 387, 607),
          ),
        BrandWatermarkLayout.leicaBlackVerticalEditorial =>
          const _BrandEditorialPage(
            Size(1368, 2052),
            Rect.fromLTWH(40, 596, 1288, 863),
          ),
        BrandWatermarkLayout.leicaBlackHorizontalEditorial =>
          const _BrandEditorialPage(
            Size(1368, 856),
            Rect.fromLTWH(684, 44, 536, 768),
          ),
        _ => throw ArgumentError.value(layout, 'layout'),
      };

  FrameGeometry geometry(PhotoData p) {
    final source = Size(
      math.max(1, p.width).toDouble(),
      math.max(1, p.height).toDouble(),
    );
    final requested = math.max(
      source.width / slot.width,
      source.height / slot.height,
    );
    final cap = math.min(
      8191 / canvas.longestSide,
      math.sqrt(35990000 / (canvas.width * canvas.height)),
    );
    final scale = math.min(cap, requested);
    final size = Size(
      (canvas.width * scale).ceilToDouble(),
      (canvas.height * scale).ceilToDouble(),
    );
    final opening = Rect.fromLTWH(
      slot.left * scale,
      slot.top * scale,
      slot.width * scale,
      slot.height * scale,
    );
    return FrameGeometry(
      size,
      Alignment.center.inscribe(
        applyBoxFit(BoxFit.contain, source, opening.size).destination,
        opening,
      ),
    );
  }
}

extension _BrandEditorialPainting on FrameRenderer {
  void _drawBrandEditorialPage(
    Canvas c,
    ui.Image image,
    PhotoData data,
    FrameStyle style,
    BrandWatermarkTemplate template,
    FrameGeometry g,
    ui.Image? logo,
    Color normalInk,
  ) {
    final page = _BrandEditorialPage.forLayout(template.layout);
    final scale = math.min(
      g.size.width / page.canvas.width,
      g.size.height / page.canvas.height,
    );
    final p = g.photo;
    final ink = normalInk.withValues(alpha: style.opacity);
    final hasselblad = !template.leicaEditorial;
    if (hasselblad) {
      final border = p.inflate(2 * scale);
      if (style.paperShadow) {
        c.drawRRect(
          RRect.fromRectAndRadius(border, Radius.zero),
          Paint()
            ..color = const Color(0xaa000000)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4.5 * scale),
        );
      }
      c.drawRect(border, Paint()..color = const Color(0xff111111));
    }
    c.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      p,
      photoPaint(style)
        ..filterQuality = image.width == p.width && image.height == p.height
            ? FilterQuality.none
            : FilterQuality.medium,
    );
    if (!style.watermark || style.markLayout != null) return;
    String field(PhotoField k) =>
        style.fields.contains(k) ? data.fields[k]?.trim() ?? '' : '';
    void line(
      String value,
      Rect rect,
      double size, {
      double spacing = 0,
      FontWeight weight = FontWeight.w400,
      Color? color,
    }) {
      if (value.trim().isEmpty || rect.isEmpty) return;
      final painter = TextPainter(
        text: TextSpan(
          text: value.trim().replaceAll(RegExp(r'[\r\n]+'), ' '),
          style: TextStyle(
            fontSize: size,
            color: color ?? ink,
            fontWeight: weight,
            letterSpacing: spacing,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: rect.width);
      final shrink = math.min(1.0, rect.height / math.max(1, painter.height));
      c.save();
      c.clipRect(rect);
      c.translate(rect.center.dx, rect.center.dy);
      c.scale(shrink);
      painter.paint(c, Offset(-painter.width / 2, -painter.height / 2));
      c.restore();
      painter.dispose();
    }

    if (hasselblad) {
      const roles = [
        PhotoField.shutter,
        PhotoField.iso,
        PhotoField.focal,
        PhotoField.aperture,
      ];
      const labels = ['S', 'ISO', 'mm', 'F'];
      const boxYs = [96.0, 208.0, 322.0, 436.0];
      const labelYs = [145.0, 258.0, 373.0, 486.0];
      for (var i = 0; i < roles.length; i++) {
        final value = field(roles[i])
            .replaceFirst(RegExp(r'^ISO\s*|^[ƒf]/?', caseSensitive: false), '')
            .replaceFirst(RegExp(r'\s*(mm|s)$', caseSensitive: false), '')
            .trim();
        if (value.isEmpty) continue;
        final box = Rect.fromLTWH(
          539 * scale,
          boxYs[i] * scale,
          48 * scale,
          31 * scale,
        );
        c.drawRRect(
          RRect.fromRectAndRadius(box, Radius.circular(4.5 * scale)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = .9 * scale
            ..color = ink.withValues(alpha: ink.a * .42),
        );
        line(
          value,
          box.deflate(2 * scale),
          11.5 * scale,
          weight: FontWeight.w500,
        );
        line(
          labels[i],
          Rect.fromCenter(
            center: Offset(563 * scale, labelYs[i] * scale),
            width: 55 * scale,
            height: 17 * scale,
          ),
          11 * scale,
        );
      }
      line(
        field(PhotoField.camera),
        Rect.fromCenter(
          center: Offset(563.5 * scale, 558 * scale),
          width: 210 * scale,
          height: 32 * scale,
        ),
        16 * scale,
        weight: FontWeight.w700,
      );
      _brandLogo(
        c,
        data,
        style,
        logo,
        Rect.fromLTWH(552 * scale, 582 * scale, 20 * scale, 20 * scale),
        ink,
        preserveInk: true,
      );
      line(
        style.signature,
        Rect.fromCenter(
          center: Offset(p.center.dx, p.bottom - p.shortestSide * .068),
          width: p.width * .9,
          height: p.shortestSide * .075,
        ),
        p.shortestSide * .042,
        spacing: p.shortestSide * .010,
        color: const Color(0xffffffff).withValues(alpha: ink.a),
      );
      return;
    }
    final horizontal =
        template.layout == BrandWatermarkLayout.leicaBlackHorizontalEditorial;
    final x = horizontal ? 340.0 : 684.0;
    Rect row(double center, double height) => Rect.fromCenter(
      center: Offset(x * scale, center * scale),
      width: (horizontal ? 566 : 1170) * scale,
      height: height * scale,
    );
    final sizeFactor = scale * style.recipeOptions.textScale;
    line(
      style.signature.trim().isEmpty ? '《致敬照片背后的你》' : style.signature,
      row(horizontal ? 364.5 : 311, horizontal ? 64 : 104),
      (horizontal ? 33 : 49) * sizeFactor,
      spacing: (horizontal ? 6 : 8) * scale,
    );
    line(
      _join([style.subtitle, field(PhotoField.camera)]),
      row(horizontal ? 412 : 379.5, horizontal ? 30 : 48),
      (horizontal ? 12 : 24) * sizeFactor,
      spacing: (horizontal ? 2.4 : 4.8) * scale,
    );
    _brandLogo(
      c,
      data,
      style,
      logo,
      horizontal
          ? Rect.fromLTWH(320 * scale, 464 * scale, 39 * scale, 39 * scale)
          : Rect.fromLTWH(644 * scale, 1664 * scale, 78 * scale, 78 * scale),
      ink,
      preserveInk: true,
    );
    line(
      _join([
        field(PhotoField.focal),
        field(PhotoField.aperture),
        field(PhotoField.shutter),
        field(PhotoField.iso),
      ]),
      row(horizontal ? 536 : 1795.5, horizontal ? 25 : 50),
      (horizontal ? 12 : 24) * sizeFactor,
    );
  }
}
