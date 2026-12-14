part of 'frame_renderer.dart';

extension _BrandThemePainting on FrameRenderer {
  void _drawBrandTheme(
    Canvas c,
    ui.Image image,
    PhotoData photo,
    FrameStyle style,
    BrandWatermarkTemplate t,
    FrameGeometry g,
    ui.Image? logo,
    Color normalInk,
  ) {
    final p = g.photo;
    final leaf = t.layout == BrandWatermarkLayout.hasselbladLeafPaper;
    final textured = leaf && style.solid == null;
    if (BrandAssets.instance.bitmap(BrandAssets.leafPaper) case final paper?
        when textured) {
      c.drawImageRect(
        paper.image,
        paper.inkBounds,
        Offset.zero & g.size,
        Paint()..filterQuality = FilterQuality.medium,
      );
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
    final footer = Rect.fromLTRB(p.left, p.bottom, p.right, g.size.height);
    if (footer.isEmpty) return;
    final ink = (textured ? const Color(0xffffdbbf) : normalInk).withValues(
      alpha: style.opacity,
    );
    final s = math.min(
      footer.width / (leaf ? 596 : 684),
      footer.height / (leaf ? 72 : 84),
    );
    final y = footer.center.dy + (leaf ? 2 : 0) * s;
    Rect box(double left, double right, double height, [double? centerY]) =>
        Rect.fromCenter(
          center: Offset(
            footer.left + footer.width * (left + right) / 2,
            centerY ?? y,
          ),
          width: footer.width * (right - left),
          height: height * s,
        );
    String field(PhotoField key) =>
        style.fields.contains(key) ? photo.fields[key]?.trim() ?? '' : '';
    void text(
      String value,
      Rect rect,
      double size, {
      FontWeight weight = FontWeight.w400,
      TextAlign align = TextAlign.left,
      bool fitText = false,
    }) {
      if (value.trim().isEmpty || rect.isEmpty) return;
      final painter = TextPainter(
        text: TextSpan(
          text: value.trim().replaceAll(RegExp(r'[\r\n]+'), ' '),
          style: TextStyle(
            color: ink,
            fontSize: size * s * style.recipeOptions.textScale,
            fontWeight: weight,
          ),
        ),
        maxLines: 1,
        ellipsis: fitText ? null : '…',
        textAlign: align,
        textDirection: TextDirection.ltr,
      );
      if (fitText) {
        painter.layout();
      } else {
        painter.layout(minWidth: rect.width, maxWidth: rect.width);
      }
      final fit = fitText
          ? math.min(
              1.0,
              math.min(
                rect.width / math.max(1, painter.width),
                rect.height / math.max(1, painter.height),
              ),
            )
          : 1.0;
      c.save();
      c.clipRect(rect);
      c.translate(rect.left, rect.center.dy - painter.height * fit / 2);
      c.scale(fit);
      painter.paint(c, Offset.zero);
      c.restore();
      painter.dispose();
    }

    void decoration(String path, Rect dest) {
      final art = BrandAssets.instance.bitmap(path);
      if (art == null) return;
      final fitted = applyBoxFit(
        BoxFit.contain,
        art.inkBounds.size,
        dest.size,
      ).destination;
      c.drawImageRect(
        art.image,
        art.inkBounds,
        Alignment.center.inscribe(fitted, dest),
        Paint()
          ..filterQuality = FilterQuality.high
          ..color = const Color(0xffffffff).withValues(alpha: style.opacity),
      );
    }

    void divider(double x, double height, Color color, double width) {
      final xx = footer.left + footer.width * x;
      c.drawLine(
        Offset(xx, y - height * s / 2),
        Offset(xx, y + height * s / 2),
        Paint()
          ..color = color.withValues(alpha: style.opacity)
          ..strokeWidth = width * s,
      );
    }

    final model = field(PhotoField.camera);
    text(
      model,
      leaf ? box(0, .40, 45) : box(35 / 684, .42, 45),
      leaf ? 16 : 15,
      weight: leaf ? FontWeight.w400 : FontWeight.w800,
    );
    final hasBrandArtwork =
        logo != null || BrandAssets.logoFor(photo, style) != null;
    if (hasBrandArtwork) {
      _brandLogo(
        c,
        photo,
        style,
        logo,
        box(leaf ? .40 : .39, leaf ? .51 : .515, 26),
        ink,
        preserveInk: true,
      );
    }
    if (leaf) {
      decoration(
        BrandAssets.dragonBoat,
        box((355 - 44) / 596, (482 - 44) / 596, 37, y - .5 * s),
      );
      divider((489 - 44) / 596, 38, const Color(0xffffd6ac), 1.2);
      final label = style.signature.trim().isNotEmpty
          ? style.signature
          : style.subtitle.trim().isNotEmpty
          ? style.subtitle
          : '半盏雄黄　一生安康';
      text(label, box((501 - 44) / 596, 1, 46), 15);
    } else {
      final path = BrandAssets.festivePathFor(style);
      if (path != null) {
        final isMoon = path == BrandAssets.fullMoon;
        decoration(
          path,
          isMoon
              ? box(372 / 684, 412 / 684, 40)
              : box(388 / 684, 416 / 684, 24),
        );
        divider(
          (isMoon ? 428 : 430) / 684,
          32,
          isMoon ? const Color(0xffb6b6b6) : const Color(0xffe4c491),
          1.1,
        );
      }
      final exposure = [
        field(PhotoField.focal).replaceAll(RegExp(r'\s+mm'), 'mm'),
        field(PhotoField.aperture).replaceFirst('ƒ/', 'f/'),
        field(PhotoField.shutter).replaceFirst(RegExp(r'\s+s$'), ''),
        field(
          PhotoField.iso,
        ).replaceFirst(RegExp(r'^ISO\s+', caseSensitive: false), 'ISO'),
      ].where((v) => v.isNotEmpty).join(' ');
      text(
        style.subtitle.trim().isNotEmpty ? style.subtitle : exposure,
        box(443 / 684, 653 / 684, 46),
        17.5,
        weight: FontWeight.w500,
        fitText: style.subtitle.trim().isEmpty,
      );
    }
  }
}
