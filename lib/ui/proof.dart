import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import '../core/frame_renderer.dart';
import '../core/brand_assets.dart';
import '../core/models.dart';
import '../core/workspace.dart';
import 'desk_theme.dart';

class Proof extends StatelessWidget {
  const Proof({
    super.key,
    required this.entry,
    required this.style,
    this.logo,
    this.original = false,
    this.thumb = false,
    this.onStage = false,
    this.onMoveWatermark,
    this.secondaryEntry,
    this.thirdEntry,
  });
  final PhotoEntry entry;
  final FrameStyle style;
  final ui.Image? logo;
  final bool original;
  final bool thumb;
  final bool onStage;
  final ValueChanged<MarkPoint>? onMoveWatermark;
  final PhotoEntry? secondaryEntry, thirdEntry;

  @override
  Widget build(BuildContext context) {
    final effective = original
        ? style.copyWith(
            border: false,
            look: PhotoLook.none,
            watermark: false,
            canvasAspect: CanvasAspect.natural,
          )
        : style;
    final p = entry.displayed;
    final template = effective.template;
    if (template is BrandWatermarkTemplate &&
        template.requiresSecondPhoto &&
        effective.border &&
        (secondaryEntry == null ||
            (template.requiresThirdPhoto && thirdEntry == null))) {
      return Center(
        child: Text(
          template.requiresThirdPhoto
              ? (thumb
                    ? '需三张不同照片'
                    : '此款需要三张不同照片\n请在${MediaQuery.sizeOf(context).width < 720 ? '「细节」' : '右侧面板'}中选择中段和底段')
              : (thumb
                    ? '需要第二张照片'
                    : '此款需要两张不同照片\n请在${MediaQuery.sizeOf(context).width < 720 ? '「细节」' : '右侧面板'}中选择第二张照片'),
          textAlign: TextAlign.center,
          style: DeskColors.of(context).meta(thumb ? 10 : 13),
        ),
      );
    }
    final second = secondaryEntry?.displayed;
    final geometry = FrameGeometry.resolve(
      p,
      effective,
      secondaryPhoto: second,
      thirdPhoto: thirdEntry?.displayed,
    );
    final image = thumb ? entry.thumb : entry.preview ?? entry.thumb;
    final mark = onMoveWatermark == null
        ? null
        : ManualMark.resolve(
            geometry.photo,
            p,
            effective,
            hasLogo:
                (logo != null || BrandAssets.logoFor(p, effective) != null) &&
                effective.logoLayout == null,
          );
    return _BrandResourceGate(
      photo: p,
      style: effective,
      child: LayoutBuilder(
        builder: (context, box) {
          final fit = applyBoxFit(
            BoxFit.contain,
            geometry.size,
            Size(box.maxWidth, box.maxHeight),
          ).destination;
          final scale = fit.width / geometry.size.width;
          Rect scaled(Rect r) => Rect.fromLTWH(
            r.left * scale,
            r.top * scale,
            r.width * scale,
            r.height * scale,
          );
          return Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                boxShadow: onStage
                    ? [
                        const BoxShadow(
                          color: Color(0x28000000),
                          blurRadius: 24,
                          offset: Offset(0, 9),
                        ),
                        const BoxShadow(
                          color: Color(0x16000000),
                          blurRadius: 3,
                          offset: Offset(0, 1),
                        ),
                      ]
                    : [],
              ),
              child: SizedBox.fromSize(
                size: fit,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RepaintBoundary(
                      child: CustomPaint(
                        painter: _ProofPainter(
                          image: image,
                          p: p,
                          style: effective,
                          palette: entry.palette,
                          logo: logo,
                          geometry: geometry,
                          secondaryPhoto: second,
                          thirdPhoto: thirdEntry?.displayed,
                          thirdImage: thumb
                              ? thirdEntry?.thumb
                              : thirdEntry?.preview ?? thirdEntry?.thumb,
                          secondaryImage: thumb
                              ? secondaryEntry?.thumb
                              : secondaryEntry?.preview ??
                                    secondaryEntry?.thumb,
                        ),
                      ),
                    ),
                    if (mark != null && scale > 0)
                      Positioned.fromRect(
                        rect: scaled(mark.box).inflate(4),
                        child: _MarkHandle(
                          photo: scaled(geometry.photo),
                          mark: scaled(mark.box),
                          margin:
                              geometry.photo.shortestSide *
                              effective.markLayout!.inset *
                              scale,
                          onMoved: onMoveWatermark!,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Never show the legacy placeholder shell while an original asset is loading.
class _BrandResourceGate extends StatelessWidget {
  const _BrandResourceGate({
    required this.photo,
    required this.style,
    required this.child,
  });
  final PhotoData photo;
  final FrameStyle style;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final cache = BrandAssets.instance;
    return ListenableBuilder(
      listenable: cache,
      builder: (context, _) {
        if (cache.readyFor(photo, style)) return child;
        if (cache.errorFor(photo, style) != null) {
          return const Tooltip(
            message: '品牌资源加载失败；导出时会报告具体文件',
            child: Center(child: Icon(Icons.broken_image_outlined)),
          );
        }
        unawaited(cache.prepare(photo, style).catchError((Object _) {}));
        return const Tooltip(
          message: '正在加载品牌资源',
          child: Center(child: Icon(Icons.hourglass_empty_rounded, size: 16)),
        );
      },
    );
  }
}

class _MarkHandle extends StatefulWidget {
  const _MarkHandle({
    required this.photo,
    required this.mark,
    required this.margin,
    required this.onMoved,
  });
  final Rect photo, mark;
  final double margin;
  final ValueChanged<MarkPoint> onMoved;

  @override
  State<_MarkHandle> createState() => _MarkHandleState();
}

class _MarkHandleState extends State<_MarkHandle> {
  final _focus = FocusNode(debugLabel: '水印位置');
  Offset? _drag;
  bool _hover = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _apply(Offset position, {required bool snap}) {
    final p = widget.photo, r = widget.mark;
    final dx = (p.width / 2 - widget.margin - r.width / 2).clamp(0.0, p.width);
    final dy = (p.height / 2 - widget.margin - r.height / 2).clamp(
      0.0,
      p.height,
    );
    double place(double value, double center, double radius) {
      if (snap && (value - center).abs() <= 5) return center;
      return value.clamp(center - radius, center + radius);
    }

    final x = place(position.dx, p.center.dx, dx);
    final y = place(position.dy, p.center.dy, dy);
    widget.onMoved(MarkPoint((x - p.left) / p.width, (y - p.top) / p.height));
  }

  void _keyMove(double x, double y) =>
      _apply(widget.mark.center + Offset(x, y), snap: false);

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final active = _focus.hasFocus || _hover || _drag != null;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _keyMove(-2, 0),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _keyMove(2, 0),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _keyMove(0, -2),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _keyMove(0, 2),
      },
      child: Focus(
        focusNode: _focus,
        onFocusChange: (_) => setState(() {}),
        child: Semantics(
          label: '水印定位；使用方向键移动',
          customSemanticsActions: {
            const CustomSemanticsAction(label: '左移'): () => _keyMove(-2, 0),
            const CustomSemanticsAction(label: '右移'): () => _keyMove(2, 0),
            const CustomSemanticsAction(label: '上移'): () => _keyMove(0, -2),
            const CustomSemanticsAction(label: '下移'): () => _keyMove(0, 2),
          },
          child: MouseRegion(
            cursor: _drag == null
                ? SystemMouseCursors.grab
                : SystemMouseCursors.grabbing,
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: GestureDetector(
              key: const Key('watermark-drag'),
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTap: _focus.requestFocus,
              onPanStart: (_) {
                _focus.requestFocus();
                setState(() => _drag = widget.mark.center);
              },
              onPanUpdate: (details) {
                final p = widget.photo;
                final next = (_drag ?? widget.mark.center) + details.delta;
                final dx = (p.width / 2 - widget.margin - widget.mark.width / 2)
                    .clamp(0.0, p.width);
                final dy =
                    (p.height / 2 - widget.margin - widget.mark.height / 2)
                        .clamp(0.0, p.height);
                _drag = Offset(
                  next.dx.clamp(p.center.dx - dx, p.center.dx + dx),
                  next.dy.clamp(p.center.dy - dy, p.center.dy + dy),
                );
                _apply(_drag!, snap: true);
              },
              onPanEnd: (_) => setState(() => _drag = null),
              onPanCancel: () => setState(() => _drag = null),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(
                    color: active ? c.accent : const Color(0xa0ffffff),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProofPainter extends CustomPainter {
  const _ProofPainter({
    required this.image,
    required this.p,
    required this.style,
    required this.palette,
    required this.logo,
    required this.geometry,
    this.secondaryImage,
    this.thirdImage,
    this.secondaryPhoto,
    this.thirdPhoto,
  });
  final ui.Image image;
  final PhotoData p;
  final FrameStyle style;
  final List<Color> palette;
  final ui.Image? logo;
  final FrameGeometry geometry;
  final ui.Image? secondaryImage, thirdImage;
  final PhotoData? secondaryPhoto, thirdPhoto;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(
      size.width / geometry.size.width,
      size.height / geometry.size.height,
    );
    const FrameRenderer().draw(
      canvas,
      image: image,
      photo: p,
      style: style,
      palette: palette,
      logo: logo,
      secondaryImage: secondaryImage,
      secondaryPhoto: secondaryPhoto,
      thirdPhoto: thirdPhoto,
      thirdImage: thirdImage,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ProofPainter old) =>
      old.image != image ||
      old.style != style ||
      old.p != p ||
      old.logo != logo ||
      old.palette != palette ||
      old.secondaryImage != secondaryImage ||
      old.secondaryPhoto != secondaryPhoto ||
      old.thirdImage != thirdImage ||
      old.thirdPhoto != thirdPhoto;
}

/// Only mounted by lazy editing grids/strips. Before import the gallery uses
/// bundled examples; after import we can compare the same un-cropped image.
class TemplateProof extends StatelessWidget {
  const TemplateProof({super.key, required this.work, required this.template});
  final Workspace work;
  final FrameTemplate template;

  @override
  Widget build(BuildContext context) {
    final entry = work.current;
    if (entry == null) return TemplateIllustration(template: template);
    final current = work.styleFor(entry);
    final style = current.templateId == template.id
        ? current
        : current.copyWith(
            templateId: template.id,
            clearSolid: entry.templateOverride == null,
          );
    final needsPair =
        template is BrandWatermarkTemplate &&
        (template as BrandWatermarkTemplate).requiresSecondPhoto;
    final secondary = work.brandSecondaryFor(entry);
    final third = work.brandThirdFor(entry);
    if (style.border &&
        needsPair &&
        (secondary == null ||
            ((template as BrandWatermarkTemplate).requiresThirdPhoto &&
                third == null))) {
      return TemplateIllustration(template: template);
    }
    return Semantics(
      label: template.name,
      child: ClipRect(
        child: Proof(
          entry: entry,
          style: style,
          thumb: true,
          logo: work.logo,
          secondaryEntry: secondary,
          thirdEntry: third,
        ),
      ),
    );
  }
}

class TemplateIllustration extends StatelessWidget {
  const TemplateIllustration({super.key, required this.template});
  final FrameTemplate template;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final body = BrandCatalog.bodyByTemplate(template.id);
    // Pre-baked render of the template with the sample photo: the shelf shows
    // what Mat actually outputs, like the reference app's own previews. Camera
    // bodies used to fall back to a flat product shot, which read as a
    // different species next to the rendered tiles.
    final preview = Image.asset(
      'assets/previews/${template.id}.webp',
      fit: BoxFit.contain,
      semanticLabel: body?.name,
      filterQuality: FilterQuality.medium,
      errorBuilder: (context, error, stack) => body != null
          ? Image.asset(
              body.thumbnailPath,
              fit: BoxFit.contain,
              semanticLabel: body.name,
              filterQuality: FilterQuality.medium,
            )
          : _drawn(context, c),
    );
    if (template is BrandWatermarkTemplate) {
      return Tooltip(message: '示例照片下的 Mat 实际成片；导入照片后按你的照片重绘', child: preview);
    }
    return preview;
  }

  Widget _drawn(BuildContext context, DeskColors c) {
    return Center(
      child: SizedBox(
        width: 50,
        height: 37,
        child: CustomPaint(
          painter: _IconPainter(
            template.kind,
            c.dark,
            FrameRecipe.byId(template.id),
            CameraShellProfile.byId(template.id),
          ),
        ),
      ),
    );
  }
}

class _IconPainter extends CustomPainter {
  const _IconPainter(this.kind, this.dark, this.recipe, this.camera);
  final FrameKind kind;
  final bool dark;
  final FrameRecipe? recipe;
  final CameraShellProfile? camera;
  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    if (camera case final shell?) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(2)),
        Paint()..color = Color(shell.paper),
      );
      final available = box.deflate(4);
      final fitted = applyBoxFit(
        BoxFit.contain,
        Size(shell.aspect, 1),
        available.size,
      ).destination;
      final body = Alignment.center.inscribe(fitted, available);
      canvas.drawRRect(
        RRect.fromRectAndRadius(body, const Radius.circular(2)),
        Paint()..color = Color(shell.body),
      );
      final slot = Rect.fromLTWH(
        body.left + body.width * shell.slotLeft,
        body.top + body.height * shell.slotTop,
        body.width * shell.slotWidth,
        body.height * shell.slotHeight,
      );
      canvas.drawRect(slot, Paint()..color = const Color(0xffb1c2d2));
      canvas.drawPath(
        Path()
          ..moveTo(slot.left, slot.bottom)
          ..lineTo(slot.left + slot.width * .40, slot.top + slot.height * .36)
          ..lineTo(slot.left + slot.width * .59, slot.top + slot.height * .60)
          ..lineTo(slot.left + slot.width * .78, slot.top + slot.height * .22)
          ..lineTo(slot.right, slot.top + slot.height * .61)
          ..lineTo(slot.right, slot.bottom)
          ..close(),
        Paint()..color = const Color(0xff546e64),
      );
      return;
    }
    final night = {
      FrameKind.black,
      FrameKind.cinema,
      FrameKind.film,
    }.contains(kind);
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(2)),
      Paint()
        ..color = recipe != null
            ? Color(recipe!.paper)
            : (night ? const Color(0xff272925) : const Color(0xfff9f7ee)),
    );
    final placement = recipe?.placement;
    final img = Rect.fromLTWH(
      size.width * (placement == RecipePlacement.leftSide ? .32 : .08),
      size.height *
          ((placement == RecipePlacement.above ||
                  placement == RecipePlacement.both)
              ? .30
              : .10),
      size.width *
          ((placement == RecipePlacement.side ||
                  placement == RecipePlacement.leftSide)
              ? .59
              : .84),
      size.height *
          (placement == RecipePlacement.overPhoto
              ? .80
              : (placement == RecipePlacement.both
                    ? .46
                    : (recipe == null ? .63 : .60))),
    );
    final hill = Path()
      ..moveTo(img.left, img.bottom)
      ..lineTo(img.left, img.bottom - img.height * .36)
      ..lineTo(img.left + img.width * .34, img.top + img.height * .32)
      ..lineTo(img.left + img.width * .53, img.top + img.height * .67)
      ..lineTo(img.left + img.width * .72, img.top + img.height * .17)
      ..lineTo(img.right, img.top + img.height * .59)
      ..lineTo(img.right, img.bottom)
      ..close();
    if (recipe?.art == RecipeArt.stampEdge) {
      final edge = img.inflate(2);
      final cut = Paint()..color = Color(recipe!.paper);
      canvas.drawRect(edge, Paint()..color = const Color(0xfff2eee6));
      for (var i = 1; i < 8; i++) {
        final x = edge.left + edge.width * i / 8;
        canvas.drawCircle(Offset(x, edge.top), .72, cut);
        canvas.drawCircle(Offset(x, edge.bottom), .72, cut);
      }
      for (var i = 1; i < 6; i++) {
        final y = edge.top + edge.height * i / 6;
        canvas.drawCircle(Offset(edge.left, y), .72, cut);
        canvas.drawCircle(Offset(edge.right, y), .72, cut);
      }
    }
    if (recipe?.surface == RecipeSurface.glass ||
        recipe?.surface == RecipeSurface.glassCard ||
        recipe?.surface == RecipeSurface.softPaper) {
      final glass =
          recipe?.surface == RecipeSurface.glass ||
          recipe?.surface == RecipeSurface.glassCard;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          img.inflate(glass ? 2.5 : 2),
          const Radius.circular(2),
        ),
        Paint()
          ..color = glass ? const Color(0xffcad4c9) : const Color(0xffcecec6),
      );
    }
    if (recipe?.surface == RecipeSurface.cameraPage) {
      final body = Rect.fromCenter(
        center: Offset(size.width * .5, size.height * .17),
        width: size.width * .43,
        height: size.height * .23,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(body, const Radius.circular(1.5)),
        Paint()..color = const Color(0xff2b3032),
      );
      canvas.drawRect(
        body.deflate(1.3),
        Paint()..color = const Color(0xffb1c2d2),
      );
    }
    if (recipe?.surface == RecipeSurface.insetCard) {
      final face = Rect.fromLTRB(
        size.width * .09,
        img.top - 2,
        img.right + 1,
        img.bottom + 2,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(face, const Radius.circular(2)),
        Paint()..color = const Color(0xff794236),
      );
    }
    canvas.drawRect(img, Paint()..color = const Color(0xffb1c2d2));
    canvas.drawPath(hill, Paint()..color = const Color(0xff546e64));
    final pen = Paint()
      ..color = recipe != null
          ? Color(recipe!.accent)
          : (night ? const Color(0xffe9d8bd) : const Color(0xff798579))
      ..strokeWidth = 1;
    if (recipe case final design?) {
      if (design.content != RecipeContent.standard) {
        final mini = Paint()
          ..color = const Color(0xfffbfaf7)
          ..strokeWidth = 1.2;
        if (design.content == RecipeContent.year ||
            design.content == RecipeContent.month) {
          for (
            var i = 0;
            i < (design.content == RecipeContent.year ? 4 : 2);
            i++
          ) {
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(
                  img.center.dx - 8 + i * 4.5,
                  img.center.dy - 3,
                  3,
                  5,
                ),
                const Radius.circular(.5),
              ),
              mini,
            );
          }
        } else if (design.content == RecipeContent.poster) {
          canvas.drawRect(
            img.deflate(2),
            Paint()
              ..color = Color(design.accent)
              ..strokeWidth = 1.5
              ..style = PaintingStyle.stroke,
          );
          canvas.drawLine(
            img.topLeft.translate(5, 5),
            img.topRight.translate(-5, 5),
            mini,
          );
        } else if (design.content == RecipeContent.longNote) {
          final paper = Rect.fromLTRB(
            size.width * .07,
            img.top,
            img.left - 1,
            img.bottom,
          );
          canvas.drawRect(paper, Paint()..color = const Color(0xfffaf5eb));
          for (var i = 0; i < 5; i++) {
            canvas.drawLine(
              paper.topLeft.translate(1, 3 + i * 3),
              paper.topRight.translate(-1, 3 + i * 3),
              pen,
            );
          }
        } else {
          for (var i = 0; i < 4; i++) {
            canvas.drawLine(
              Offset(img.center.dx, img.center.dy + i * 2.4),
              Offset(img.right - 2, img.center.dy + i * 2.4),
              mini,
            );
          }
        }
        return;
      }

      if (design.art == RecipeArt.calendarGrid ||
          design.art == RecipeArt.calendarGridTop) {
        final w = img.width * .37, h = img.height * .45;
        final x = switch (design.anchor) {
          RecipeAnchor.left => img.left + 1,
          RecipeAnchor.center => img.center.dx - w / 2,
          RecipeAnchor.right => img.right - w - 1,
        };
        final y = design.art == RecipeArt.calendarGridTop
            ? img.top + 1
            : img.bottom - h - 1;
        final tile = Rect.fromLTWH(x, y, w, h);
        canvas.drawRect(tile, Paint()..color = const Color(0xfff5edda));
        for (var i = 0; i < 4; i++) {
          for (var j = 0; j < 3; j++) {
            final pt = Offset(
              tile.left + tile.width * (i + .5) / 4,
              tile.top + tile.height * (j + .5) / 3,
            );
            canvas.drawCircle(pt, .45, pen);
          }
        }
        return;
      }
      if (design.verticalSignature) {
        final p = Paint()..color = const Color(0xfffbfaf7);
        for (var i = 0; i < 3; i++) {
          canvas.drawRect(
            Rect.fromCenter(
              center: Offset(img.center.dx, img.top + 4 + i * 3.8),
              width: 2.6,
              height: 2.55,
            ),
            p,
          );
        }
        canvas.drawRect(
          Rect.fromLTWH(img.center.dx - 5, img.top + 5, 2, 3),
          Paint()..color = Color(design.accent),
        );
        return;
      }
      if (design.parameterRail) {
        final x = img.right + (size.width - img.right) * .5;
        for (var i = 0; i < 4; i++) {
          canvas.drawRect(
            Rect.fromCenter(
              center: Offset(x, img.top + img.height * (.22 + .17 * i)),
              width: 6,
              height: 2.8,
            ),
            pen,
          );
        }
        return;
      }
      if (design.swatchShape case final shape?) {
        final width = size.width * .56;
        final cell = width / FrameRenderer.fallbackPalette.length;
        final x = (size.width - width) / 2;
        final y = size.height * .81;
        for (final (i, color) in FrameRenderer.fallbackPalette.indexed) {
          final paint = Paint()..color = color;
          final center = Offset(x + (i + .5) * cell, y);
          switch (shape) {
            case SwatchShape.circle:
              canvas.drawCircle(center, cell * .34, paint);
            case SwatchShape.diamond:
              const r = 2.3;
              canvas.drawPath(
                Path()
                  ..moveTo(center.dx, center.dy - r)
                  ..lineTo(center.dx + r, center.dy)
                  ..lineTo(center.dx, center.dy + r)
                  ..lineTo(center.dx - r, center.dy)
                  ..close(),
                paint,
              );
            case SwatchShape.square || SwatchShape.ribbon:
              canvas.drawRect(
                Rect.fromLTWH(
                  x + i * cell,
                  y - 2,
                  cell * (shape == SwatchShape.ribbon ? 1 : .78),
                  4,
                ),
                paint,
              );
          }
        }
        return;
      }
      final spot = switch (placement) {
        RecipePlacement.above => Offset(size.width * .5, size.height * .17),
        RecipePlacement.side => Offset(size.width * .79, size.height * .41),
        RecipePlacement.leftSide => Offset(size.width * .18, size.height * .41),
        RecipePlacement.overPhoto => Offset(size.width * .5, size.height * .50),
        _ => Offset(size.width * .5, size.height * .79),
      };
      final width =
          size.width *
          ((placement == RecipePlacement.side ||
                  placement == RecipePlacement.leftSide)
              ? .19
              : .44);
      canvas.drawLine(
        spot.translate(-width / 2, 0),
        spot.translate(width / 2, 0),
        pen,
      );
      final next = spot.translate(0, 4);
      canvas.drawLine(
        next.translate(-width * .33, 0),
        next.translate(width * .33, 0),
        pen,
      );
      if (placement == RecipePlacement.both) {
        canvas.drawLine(
          Offset(size.width * .28, size.height * .17),
          Offset(size.width * .72, size.height * .17),
          pen,
        );
      }
    } else if (kind == FrameKind.color) {
      for (var i = 0; i < 4; i++) {
        canvas.drawRect(
          Rect.fromLTWH(size.width * .26 + 6 * i, size.height * .82, 6, 3),
          Paint()..color = FrameRenderer.fallbackPalette[i],
        );
      }
    } else if (kind == FrameKind.film) {
      for (var i = 1; i < 7; i++) {
        canvas.drawRect(
          Rect.fromLTWH(size.width * i / 7, size.height * .86, 3, 2),
          pen,
        );
      }
    } else if (kind == FrameKind.folio) {
      canvas.drawLine(
        Offset(img.left, size.height * .81),
        Offset(img.right, size.height * .81),
        pen,
      );
      canvas.drawLine(
        Offset(img.left, size.height * .90),
        Offset(img.left + size.width * .34, size.height * .90),
        pen,
      );
      canvas.drawLine(
        Offset(img.right - size.width * .17, size.height * .90),
        Offset(img.right, size.height * .90),
        pen,
      );
    } else if (kind != FrameKind.gallery) {
      canvas.drawLine(
        Offset(size.width * .1, size.height * .84),
        Offset(size.width * .47, size.height * .84),
        pen,
      );
      canvas.drawLine(
        Offset(size.width * .63, size.height * .84),
        Offset(size.width * .9, size.height * .84),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _IconPainter old) =>
      kind != old.kind ||
      dark != old.dark ||
      recipe != old.recipe ||
      camera != old.camera;
}
