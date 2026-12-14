part of 'frame_renderer.dart';

/// Installed reference 59-1; independently measured photo apertures.
/// Letterboxing rather than crop is intentional until original runtime can
/// establish its behavior with non-wide originals.
class _BrandXpanTriptych {
  static const canvas = Size(684, 915);
  static const slotSize = Size(562, 209);
  static const tops = [144.0, 394.0, 644.0];

  static FrameGeometry geometry(
    PhotoData primary,
    PhotoData? middle,
    PhotoData? bottom,
  ) {
    Size size(PhotoData data) => Size(
      math.max(1, data.width).toDouble(),
      math.max(1, data.height).toDouble(),
    );
    var scale = 1 / 209.0;
    for (final item in [primary, ?middle, ?bottom]) {
      final p = size(item);
      scale = math.max(
        scale,
        math.max(p.width / slotSize.width, p.height / slotSize.height),
      );
    }
    scale = math.min(
      scale,
      math.min(
        8191 / canvas.height,
        math.sqrt(35990000 / (canvas.width * canvas.height)),
      ),
    );
    Rect place(PhotoData data, int index) {
      final slot = Rect.fromLTWH(
        62 * scale,
        tops[index] * scale,
        562 * scale,
        209 * scale,
      );
      final input = size(data);
      final ratio = math.min(
        1.0,
        math.min(slot.width / input.width, slot.height / input.height),
      );
      return Alignment.center.inscribe(
        Size(input.width * ratio, input.height * ratio),
        slot,
      );
    }

    return FrameGeometry(
      Size(
        (canvas.width * scale).ceilToDouble(),
        (canvas.height * scale).ceilToDouble(),
      ),
      place(primary, 0),
      secondaryPhoto: middle == null ? null : place(middle, 1),
      thirdPhoto: bottom == null ? null : place(bottom, 2),
    );
  }
}

extension _BrandXpanTriptychDrawing on FrameRenderer {
  void _drawBrandXpanTriptych(
    Canvas c,
    ui.Image image,
    PhotoData data,
    FrameStyle style,
    FrameGeometry g,
    ui.Image? logo,
    Color ink,
    ui.Image? second,
    ui.Image? third,
  ) {
    final s = math.min(
      g.size.width / _BrandXpanTriptych.canvas.width,
      g.size.height / _BrandXpanTriptych.canvas.height,
    );
    void panel(ui.Image source, Rect slot) {
      if (style.paperShadow) {
        c.drawRect(
          slot.shift(Offset(0, 13 * s)),
          Paint()
            ..color = const Color(0x70000000)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 11 * s),
        );
      }
      c.drawImageRect(
        source,
        Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
        slot,
        photoPaint(style)..filterQuality = FilterQuality.medium,
      );
    }

    panel(image, g.photo);
    if (second != null && g.secondaryPhoto != null) {
      panel(second, g.secondaryPhoto!);
    }
    if (third != null && g.thirdPhoto != null) panel(third, g.thirdPhoto!);
    if (!style.watermark || style.markLayout != null) return;
    final name = style.fields.contains(PhotoField.camera)
        ? data.fields[PhotoField.camera]?.trim() ?? ''
        : '';
    final title = style.signature.trim().isNotEmpty
        ? style.signature.trim()
        : name.isNotEmpty
        ? 'Shot on $name'
        : 'Shot on Sony';
    final opacity = style.opacity;
    Rect r(double x, double y, double w, double h) =>
        Rect.fromLTWH(x * s, y * s, w * s, h * s);
    void line(
      String value,
      Rect rect,
      double size,
      Color color, {
      FontWeight weight = FontWeight.w400,
    }) {
      final painter = TextPainter(
        text: TextSpan(
          text: value.replaceAll(RegExp(r'[\r\n]+'), ' '),
          style: TextStyle(
            fontSize: size * s,
            color: color.withValues(alpha: opacity),
            fontWeight: weight,
          ),
        ),
        maxLines: 1,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: rect.width);
      c.save();
      c.clipRect(rect);
      painter.paint(c, Offset(rect.left, rect.center.dy - painter.height / 2));
      c.restore();
      painter.dispose();
    }

    line(
      title,
      r(62, 31, 476, 46),
      20.5,
      const Color(0xffad1f25),
      weight: FontWeight.w500,
    );
    c.drawRect(
      r(63, 69, 38, 14),
      Paint()
        ..color = ink.withValues(alpha: opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7 * s,
    );
    line(
      style.subtitle.trim().isEmpty ? 'Xpan 65:24' : style.subtitle.trim(),
      r(115, 65, 420, 22),
      13,
      ink,
    );
    // The reference's headline is text, not a second Sony logo. Only an
    // explicit custom/built-in mark (or opt-in EXIF brand) gets this slot.
    _brandLogo(c, data, style, logo, r(541, 45, 81, 36), ink);
  }
}
