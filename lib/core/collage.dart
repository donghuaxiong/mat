import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show TextPainter, TextSpan, TextStyle;

import '../platform/photo_platform.dart';
import 'frame_renderer.dart';
import 'models.dart';
import 'brand_assets.dart';
import 'watermark_tokens.dart';

enum CollageLayout {
  horizontal('横排'),
  vertical('竖排'),
  grid('网格'),
  diptych('双联'),
  contactSheet('接触印样'),
  stacked('上下半页'),
  twelve('十二格 · 3×4'),
  heroLeft('左大右双'),
  heroBottom('上双下整'),
  splitGrid('非等分格网'),
  filmPair('胶片双联');

  const CollageLayout(this.label);
  final String label;

  bool get twoOnly => this == diptych || this == stacked || this == filmPair;
  int? get exactCount => twoOnly
      ? 2
      : (this == twelve
            ? 12
            : (this == heroLeft || this == heroBottom ? 3 : null));
  bool accepts(int count) =>
      count >= 2 && count <= 12 && (exactCount == null || count == exactCount);
  bool get sheet => this == contactSheet || this == twelve;
}

enum CollageSplitAxis {
  columns('左右分栏'),
  rows('上下分区');

  const CollageSplitAxis(this.label);
  final String label;
}

enum CollageSplitAspect {
  portrait('3:4', 3, 4),
  landscape('4:3', 4, 3),
  square('1:1', 1, 1),
  tall('2:3', 2, 3);

  const CollageSplitAspect(this.label, this.width, this.height);
  final String label;
  final int width, height;
}

class CollageSplit {
  const CollageSplit({
    this.axis = CollageSplitAxis.columns,
    this.aspect = CollageSplitAspect.portrait,
    this.leadingShare = .62,
    this.leadingCount = 1,
    this.bandCount = 2,
    this.extraCounts = const [],
    this.bandWeights = const [],
    this.weights = const [],
  });

  final CollageSplitAxis axis;
  final CollageSplitAspect aspect;
  final double leadingShare;
  final int leadingCount, bandCount;
  final List<int> extraCounts;
  final List<double> bandWeights, weights;

  double bandWeight(int index) {
    if (index < 0 ||
        index >= bandWeights.length ||
        !bandWeights[index].isFinite) {
      return 1;
    }
    return bandWeights[index].clamp(.5, 2.5).toDouble();
  }

  List<int> allocations(int count) {
    if (count < 2) return [count];
    final bands = bandCount.clamp(2, math.min(count, 4)).toInt();
    var remaining = count;
    final result = <int>[];
    for (var i = 0; i < bands - 1; i++) {
      final requested = i == 0
          ? leadingCount
          : (i <= extraCounts.length
                ? extraCounts[i - 1]
                : (remaining / (bands - i)).ceil());
      final n = requested.clamp(1, remaining - (bands - i - 1)).toInt();
      result.add(n);
      remaining -= n;
    }
    return List.unmodifiable([...result, remaining]);
  }

  CollageSplit copyWith({
    CollageSplitAxis? axis,
    CollageSplitAspect? aspect,
    double? leadingShare,
    int? leadingCount,
    int? bandCount,
    List<int>? extraCounts,
    List<double>? bandWeights,
    List<double>? weights,
  }) => CollageSplit(
    axis: axis ?? this.axis,
    aspect: aspect ?? this.aspect,
    leadingShare: leadingShare ?? this.leadingShare,
    leadingCount: leadingCount ?? this.leadingCount,
    bandCount: bandCount ?? this.bandCount,
    extraCounts: extraCounts ?? this.extraCounts,
    bandWeights: bandWeights ?? this.bandWeights,
    weights: weights ?? this.weights,
  );
}

class CollageOverlay {
  const CollageOverlay({
    this.text = '',
    this.x = .5,
    this.y = .90,
    this.scale = 1,
    this.light = true,
    this.backing = false,
  });

  final String text;
  final double x, y, scale;
  final bool light, backing;

  CollageOverlay copyWith({
    String? text,
    double? x,
    double? y,
    double? scale,
    bool? light,
    bool? backing,
  }) => CollageOverlay(
    text: text ?? this.text,
    x: x ?? this.x,
    y: y ?? this.y,
    scale: scale ?? this.scale,
    light: light ?? this.light,
    backing: backing ?? this.backing,
  );
}

enum CollageLabel {
  ordinal('序号'),
  filename('文件名'),
  captureMonth('拍摄年月'),
  monthShort('月份短名');

  const CollageLabel(this.label);
  final String label;
}

enum CollagePage {
  plain('普通拼图'),
  title('标题纸页'),
  annual('年度纸页'),
  album('画册纸页');

  const CollagePage(this.label);
  final String label;
}

/// Strict date parsing shared by headings and cell captions.
DateTime? collageCaptureDate(PhotoData source) {
  final raw = (source.fields[PhotoField.captureDate] ?? source.date ?? '')
      .trim();
  final m = RegExp(
    r'^(\d{4})[-:.](\d{1,2})[-:.](\d{1,2})(?:[ T]|$)',
  ).firstMatch(raw);
  if (m == null) return null;
  final y = int.parse(m[1]!), mth = int.parse(m[2]!), d = int.parse(m[3]!);
  if (y < 1 || mth < 1 || mth > 12 || d < 1 || d > 31) return null;
  final date = DateTime.utc(y, mth, d);
  return date.month == mth && date.day == d ? date : null;
}

String collageYearHeading(Iterable<PhotoData> photos) {
  final years = {
    for (final photo in photos)
      if (collageCaptureDate(photo) case final date?) date.year,
  }.toList()..sort();
  if (years.isEmpty) return '';
  return years.first == years.last
      ? '${years.first}'
      : '${years.first}–${years.last}';
}

enum CollageScope {
  canvas('整张拼图'),
  perPhoto('每张照片');

  const CollageScope(this.label);
  final String label;
}

enum CollagePaper {
  white('米白', ui.Color(0xfff6f3ed)),
  grey('浅灰', ui.Color(0xffe1e3e5)),
  tea('茶褐', ui.Color(0xff765448)),
  black('墨黑', ui.Color(0xff222426));

  const CollagePaper(this.label, this.color);
  final String label;
  final ui.Color color;
}

/// An already-resolved, immutable snapshot. Its metadata is only used for
/// drawing a cell, never copied into the resulting collage file.
class CollagePhoto {
  CollagePhoto({
    required PhotoData photo,
    required this.style,
    required List<ui.Color> palette,
  }) : photo = PhotoData(
         path: photo.path,
         width: photo.width,
         height: photo.height,
         fields: Map<PhotoField, String>.unmodifiable(photo.fields),
         hdr: photo.hdr,
         date: photo.date,
       ),
       palette = List.unmodifiable(palette);

  final PhotoData photo;
  final FrameStyle style;
  final List<ui.Color> palette;
}

class CollagePlan {
  const CollagePlan._(
    this.size,
    this.cells,
    this.labels,
    this.labelSize,
    this.labelMode,
    this.film, {
    this.page = CollagePage.plain,
    this.heading = '',
    this.caption = '',
    this.pageHeader,
    this.pageFooter,
    this.innerBoard,
    this.cellOverlays = const [],
    this.boardTitle,
  });
  final ui.Size size;
  final List<ui.Rect> cells;
  final List<ui.Offset> labels;
  final double labelSize;
  final CollageLabel labelMode;
  final bool film;
  final CollagePage page;
  final String heading, caption;
  final ui.Rect? pageHeader, pageFooter, innerBoard;
  final List<CollageOverlay> cellOverlays;
  final CollageOverlay? boardTitle;

  static CollagePlan resolve({
    required int count,
    required CollageLayout layout,
    required double gap,
    required int maxEdge,
    CollageLabel label = CollageLabel.ordinal,
    CollagePage page = CollagePage.plain,
    String heading = '',
    String caption = '',
    CollageSplit split = const CollageSplit(),
    List<CollageOverlay> cellOverlays = const [],
    CollageOverlay? boardTitle,
  }) {
    if (count < 2 || count > 12) {
      throw const FormatException('请选择 2–12 张照片');
    }
    if (!layout.accepts(count)) {
      throw FormatException('${layout.label}需要恰好 ${layout.exactCount} 张照片');
    }
    if (maxEdge < 1 || !gap.isFinite) {
      throw const FormatException('拼图尺寸或留白无效');
    }
    final spacing = gap.clamp(0.0, 0.12).toDouble() * 960;
    if (layout == CollageLayout.splitGrid) {
      return _withPage(
        _splitGrid(count, split, spacing, maxEdge, label),
        page,
        heading,
        caption,
        maxEdge,
        cellOverlays: cellOverlays,
        boardTitle: boardTitle,
      );
    }
    if (layout == CollageLayout.heroLeft ||
        layout == CollageLayout.heroBottom ||
        layout == CollageLayout.filmPair) {
      return _withPage(
        _special(layout, spacing, maxEdge, label),
        page,
        heading,
        caption,
        maxEdge,
        cellOverlays: cellOverlays,
        boardTitle: boardTitle,
      );
    }
    final contactSheet = layout.sheet;
    final cellWidth = contactSheet ? 720.0 : 960.0;
    final cellHeight = contactSheet ? 540.0 : 720.0;
    final labelHeight = contactSheet ? 68.0 : 0.0;
    final columns = switch (layout) {
      CollageLayout.horizontal => count,
      CollageLayout.vertical || CollageLayout.stacked => 1,
      CollageLayout.grid => count <= 4 ? 2 : 3,
      CollageLayout.diptych => 2,
      CollageLayout.contactSheet || CollageLayout.twelve => math.min(count, 3),
      CollageLayout.heroLeft ||
      CollageLayout.heroBottom ||
      CollageLayout.splitGrid ||
      CollageLayout.filmPair => throw StateError('特殊布局应由独立几何处理'),
    };
    final rows = (count + columns - 1) ~/ columns;
    final width = columns * cellWidth + (columns + 1) * spacing;
    final height = rows * (cellHeight + labelHeight) + (rows + 1) * spacing;
    final scale = math.min(1.0, maxEdge / math.max(width, height));
    final cells = <ui.Rect>[];
    final labels = <ui.Offset>[];
    for (var i = 0; i < count; i++) {
      final row = i ~/ columns, col = i % columns;
      if (layout == CollageLayout.diptych) {
        final usable = width - 3 * spacing;
        final leading = usable * .62;
        cells.add(
          ui.Rect.fromLTWH(
            (i == 0 ? spacing : 2 * spacing + leading) * scale,
            spacing * scale,
            (i == 0 ? leading : usable - leading) * scale,
            cellHeight * scale,
          ),
        );
      } else if (layout == CollageLayout.stacked) {
        final usable = height - 3 * spacing;
        final leading = usable * .60;
        cells.add(
          ui.Rect.fromLTWH(
            spacing * scale,
            (i == 0 ? spacing : 2 * spacing + leading) * scale,
            cellWidth * scale,
            (i == 0 ? leading : usable - leading) * scale,
          ),
        );
      } else {
        final inRow = math.min(columns, count - row * columns);
        final lineup = inRow * cellWidth + (inRow - 1) * spacing;
        final left =
            (contactSheet ? spacing : (width - lineup) / 2) +
            col * (cellWidth + spacing);
        final top = spacing + row * (cellHeight + labelHeight + spacing);
        cells.add(
          ui.Rect.fromLTWH(
            left * scale,
            top * scale,
            cellWidth * scale,
            cellHeight * scale,
          ),
        );
        if (contactSheet) {
          labels.add(
            ui.Offset(
              (left + cellWidth * .022) * scale,
              (top + cellHeight + labelHeight * .16) * scale,
            ),
          );
        }
      }
    }
    return _withPage(
      CollagePlan._(
        ui.Size(
          (width * scale).ceilToDouble(),
          (height * scale).ceilToDouble(),
        ),
        List.unmodifiable(cells),
        List.unmodifiable(labels),
        labelHeight * .47 * scale,
        label,
        false,
      ),
      page,
      heading,
      caption,
      maxEdge,
      cellOverlays: cellOverlays,
      boardTitle: boardTitle,
    );
  }

  static CollagePlan _withPage(
    CollagePlan board,
    CollagePage page,
    String title,
    String caption,
    int maxEdge, {
    required List<CollageOverlay> cellOverlays,
    required CollageOverlay? boardTitle,
  }) {
    final overlays = List<CollageOverlay>.unmodifiable(
      cellOverlays.take(board.cells.length),
    );
    if (page == CollagePage.plain) {
      return CollagePlan._(
        board.size,
        board.cells,
        board.labels,
        board.labelSize,
        board.labelMode,
        board.film,
        cellOverlays: overlays,
        boardTitle: boardTitle,
      );
    }
    String bounded(String value, int n) {
      final text = value.trim();
      return text.length <= n ? text : text.substring(0, n);
    }

    // Add page furniture as logical geometry, then scale the complete page.
    // Source pixels and each image's contain-only fit are unchanged.
    final unit = board.size.shortestSide;
    final side = unit * (page == CollagePage.album ? .095 : .065);
    final top = unit * (page == CollagePage.annual ? .24 : .16);
    final foot = unit * .095;
    final w = board.size.width + side * 2, h = board.size.height + top + foot;
    final scale = math.min(1.0, maxEdge / math.max(w, h));
    ui.Rect place(ui.Rect r) => ui.Rect.fromLTWH(
      (r.left + side) * scale,
      (r.top + top) * scale,
      r.width * scale,
      r.height * scale,
    );
    final size = ui.Size(
      (w * scale).ceilToDouble(),
      (h * scale).ceilToDouble(),
    );
    return CollagePlan._(
      size,
      List.unmodifiable(board.cells.map(place)),
      List.unmodifiable(
        board.labels.map(
          (p) => ui.Offset((p.dx + side) * scale, (p.dy + top) * scale),
        ),
      ),
      board.labelSize * scale,
      board.labelMode,
      board.film,
      page: page,
      heading: bounded(title, 80),
      caption: bounded(caption, 160),
      pageHeader: ui.Rect.fromLTWH(
        side * scale,
        top * .16 * scale,
        board.size.width * scale,
        top * .68 * scale,
      ),
      pageFooter: ui.Rect.fromLTWH(
        side * scale,
        (top + board.size.height + foot * .20) * scale,
        board.size.width * scale,
        foot * .58 * scale,
      ),
      innerBoard: ui.Rect.fromLTWH(
        side * scale,
        top * scale,
        board.size.width * scale,
        board.size.height * scale,
      ),
      cellOverlays: overlays,
      boardTitle: boardTitle,
    );
  }

  static CollagePlan _splitGrid(
    int count,
    CollageSplit split,
    double spacing,
    int maxEdge,
    CollageLabel label,
  ) {
    final aspectUnit = 1920 / math.max(split.aspect.width, split.aspect.height);
    final width = split.aspect.width * aspectUnit;
    final height = split.aspect.height * aspectUnit;
    final board = ui.Rect.fromLTWH(
      spacing,
      spacing,
      width - 2 * spacing,
      height - 2 * spacing,
    );
    final columns = split.axis == CollageSplitAxis.columns;
    final allocation = split.allocations(count);
    final share = split.leadingShare.isFinite
        ? split.leadingShare.clamp(.22, .78).toDouble()
        : .62;
    final mainExtent = columns ? board.width : board.height;
    final majorGap = math.min(spacing, mainExtent / (2 * allocation.length));
    final across = mainExtent - majorGap * (allocation.length - 1);
    final firstSize = across * share;
    final remainingSize = across - firstSize;
    final totalWeight = [
      for (var i = 0; i < allocation.length - 1; i++) split.bandWeight(i),
    ].fold<double>(0, (sum, weight) => sum + weight);
    final slots = <ui.Rect>[];
    var start = 0;
    var mainCursor = 0.0;
    for (final (index, length) in allocation.indexed) {
      final bandSize = index == 0
          ? firstSize
          : remainingSize * split.bandWeight(index - 1) / totalWeight;
      final group = columns
          ? ui.Rect.fromLTWH(
              board.left + mainCursor,
              board.top,
              bandSize,
              board.height,
            )
          : ui.Rect.fromLTWH(
              board.left,
              board.top + mainCursor,
              board.width,
              bandSize,
            );
      mainCursor += bandSize + majorGap;
      final extent = columns ? group.height : group.width;
      // Preserve a positive photo slot even in an unusually crowded group.
      final gap = length <= 1 ? 0.0 : math.min(spacing, extent / (length * 2));
      final usable = extent - gap * (length - 1);
      final weights = [
        for (var i = start; i < start + length; i++)
          i < split.weights.length && split.weights[i].isFinite
              ? split.weights[i].clamp(.5, 3).toDouble()
              : 1.0,
      ];
      final sum = weights.fold<double>(0, (total, value) => total + value);
      var cursor = 0.0;
      for (final value in weights) {
        final size = usable * value / sum;
        slots.add(
          columns
              ? ui.Rect.fromLTWH(
                  group.left,
                  group.top + cursor,
                  group.width,
                  size,
                )
              : ui.Rect.fromLTWH(
                  group.left + cursor,
                  group.top,
                  size,
                  group.height,
                ),
        );
        cursor += size + gap;
      }
      start += length;
    }
    final scale = math.min(1.0, maxEdge / math.max(width, height));
    return CollagePlan._(
      ui.Size((width * scale).ceilToDouble(), (height * scale).ceilToDouble()),
      List<ui.Rect>.unmodifiable(
        slots.map(
          (rect) => ui.Rect.fromLTWH(
            rect.left * scale,
            rect.top * scale,
            rect.width * scale,
            rect.height * scale,
          ),
        ),
      ),
      const [],
      0,
      label,
      false,
    );
  }

  static CollagePlan _special(
    CollageLayout layout,
    double spacing,
    int maxEdge,
    CollageLabel label,
  ) {
    final film = layout == CollageLayout.filmPair;
    final w = film ? 2040.0 : 1800.0;
    final h = film ? 920.0 : 1500.0;
    final sx = math.max(film ? 65.0 : 16.0, spacing);
    final sy = math.max(film ? 140.0 : 16.0, spacing);
    final inner = ui.Rect.fromLTWH(sx, sy, w - 2 * sx, h - 2 * sy);
    final gap = spacing;
    final slots = <ui.Rect>[];
    if (film) {
      final width = (inner.width - gap) / 2;
      slots.add(ui.Rect.fromLTWH(inner.left, inner.top, width, inner.height));
      slots.add(
        ui.Rect.fromLTWH(
          inner.left + width + gap,
          inner.top,
          width,
          inner.height,
        ),
      );
    } else if (layout == CollageLayout.heroLeft) {
      final leading = (inner.width - gap) * .62;
      final smallH = (inner.height - gap) / 2;
      slots.add(ui.Rect.fromLTWH(inner.left, inner.top, leading, inner.height));
      slots.add(
        ui.Rect.fromLTWH(
          inner.left + leading + gap,
          inner.top,
          inner.width - leading - gap,
          smallH,
        ),
      );
      slots.add(
        ui.Rect.fromLTWH(
          inner.left + leading + gap,
          inner.top + smallH + gap,
          inner.width - leading - gap,
          smallH,
        ),
      );
    } else {
      final topH = (inner.height - gap) * .40;
      final half = (inner.width - gap) / 2;
      slots.add(ui.Rect.fromLTWH(inner.left, inner.top, half, topH));
      slots.add(
        ui.Rect.fromLTWH(inner.left + half + gap, inner.top, half, topH),
      );
      slots.add(
        ui.Rect.fromLTWH(
          inner.left,
          inner.top + topH + gap,
          inner.width,
          inner.height - topH - gap,
        ),
      );
    }
    final factor = math.min(1.0, maxEdge / math.max(w, h));
    return CollagePlan._(
      ui.Size((w * factor).ceilToDouble(), (h * factor).ceilToDouble()),
      List.unmodifiable(
        slots.map(
          (r) => ui.Rect.fromLTWH(
            r.left * factor,
            r.top * factor,
            r.width * factor,
            r.height * factor,
          ),
        ),
      ),
      const [],
      0,
      label,
      film,
    );
  }

  PhotoData asSource(String path) => PhotoData(
    path: path,
    width: size.width.toInt(),
    height: size.height.toInt(),
  );

  FrameStyle styleForCanvas(FrameStyle style) =>
      resolveWatermarkTokens(style, asSource('mat-collage'), 0);
}

class _CollageCell {
  _CollageCell(this.source, this.bounds, {required this.decorate})
    : frame = decorate
          ? FrameGeometry.resolve(source.photo, source.style)
          : null,
      undecorated = ui.Size(
        source.photo.width.toDouble(),
        source.photo.height.toDouble(),
      ) {
    if (natural.isEmpty || !natural.isFinite) {
      throw const FormatException('无法确定照片边框的尺寸');
    }
  }

  final CollagePhoto source;
  final ui.Rect bounds;
  final bool decorate;
  final FrameGeometry? frame;
  final ui.Size undecorated;
  ui.Size get natural => frame?.size ?? undecorated;
  double get scale =>
      math.min(bounds.width / natural.width, bounds.height / natural.height);
  ui.Rect get fitted => ui.Rect.fromCenter(
    center: bounds.center,
    width: natural.width * scale,
    height: natural.height * scale,
  );
  ui.Rect photoInside(ui.Rect target) {
    final photo = frame?.photo;
    if (photo == null) return target;
    return ui.Rect.fromLTWH(
      target.left + photo.left * scale,
      target.top + photo.top * scale,
      photo.width * scale,
      photo.height * scale,
    );
  }
}

/// Produces a new image. The first path supplies save provenance, never EXIF.
/// Each cell is painted directly into one board; no full-size framed photo
/// bitmaps are generated or retained.
class CollageRenderer {
  const CollageRenderer();

  static const previewEdge = 940;
  static const exportEdge = 4608;
  static const exportPixels = 12000000;

  ui.Size outputSize(
    CollagePlan plan,
    FrameStyle style,
    CollageScope scope, {
    int? maxLongEdge,
  }) {
    final resolved = plan.styleForCanvas(style);
    final natural = scope == CollageScope.canvas && resolved.active
        ? FrameGeometry.resolve(plan.asSource('mat-collage'), resolved).size
        : plan.size;
    return _boundedSize(natural, maxLongEdge);
  }

  Future<ui.Image> preview({
    required List<ui.Image> thumbnails,
    required List<CollagePhoto> photos,
    required CollagePlan plan,
    required CollagePaper paper,
    required FrameStyle style,
    required CollageScope scope,
    ui.Image? logo,
    bool flatten = false,
  }) async {
    final cells = _cells(photos, plan, scope);
    if (thumbnails.length != cells.length) {
      throw const FormatException('照片列表与拼图画布不一致');
    }
    await _prepareBrands(photos, plan, style, scope);
    final finalSize = outputSize(plan, style, scope, maxLongEdge: previewEdge);
    final boardSize = _boardRaster(plan, style, scope, finalSize);
    final assembled = await _paintBoard(
      thumbnails,
      plan,
      cells,
      paper,
      boardSize,
      logo,
    );
    return _finishBoard(
      assembled,
      plan,
      style,
      scope,
      finalSize,
      logo,
      flatten,
    );
  }

  Future<String> export({
    required PhotoPlatform platform,
    required List<CollagePhoto> photos,
    required CollagePlan plan,
    required CollagePaper paper,
    required FrameStyle style,
    required CollageScope scope,
    required ExportOptions options,
    ui.Image? logo,
  }) async {
    if (options.preserve) {
      throw const FormatException('拼图成片不能继承单张照片的元数据');
    }
    final cells = _cells(photos, plan, scope);
    await _prepareBrands(photos, plan, style, scope);
    final cover = plan.asSource(photos.first.photo.path);
    final finalSize = outputSize(
      plan,
      style,
      scope,
      maxLongEdge: options.maxLongEdge,
    );
    final boardSize = _boardRaster(plan, style, scope, finalSize);
    final rasterScale = math.min(
      boardSize.width / plan.size.width,
      boardSize.height / plan.size.height,
    );
    final inputs = <ui.Image>[];
    final ui.Image assembled;
    try {
      for (final cell in cells) {
        final photo = cell.source.photo;
        // Size the decode to the displayed photo footprint, never to the
        // original resolution. All live decodes fit in the bounded board.
        final edge =
            (math.max(photo.width, photo.height) * cell.scale * rasterScale)
                .ceil()
                .clamp(1, exportEdge)
                .toInt();
        inputs.add(await platform.decode(photo.path, maxEdge: edge));
      }
      assembled = await _paintBoard(
        inputs,
        plan,
        cells,
        paper,
        boardSize,
        logo,
      );
    } finally {
      for (final input in inputs) {
        input.dispose();
      }
    }
    final framed = await _finishBoard(
      assembled,
      plan,
      style,
      scope,
      finalSize,
      logo,
      options.format.flatten,
    );
    try {
      return await platform.write(
        image: framed,
        photo: cover,
        options: options,
      );
    } finally {
      framed.dispose();
    }
  }

  static List<_CollageCell> _cells(
    List<CollagePhoto> photos,
    CollagePlan plan,
    CollageScope scope,
  ) {
    if (photos.length != plan.cells.length) {
      throw const FormatException('照片列表与拼图画布不一致');
    }
    return [
      for (var i = 0; i < photos.length; i++)
        _CollageCell(
          photos[i],
          plan.cells[i],
          decorate: scope == CollageScope.perPhoto && photos[i].style.active,
        ),
    ];
  }

  /// Collages draw synchronously into one board rather than calling render()
  /// per tile. Await the same resources here, including on a cold cache.
  static Future<void> _prepareBrands(
    List<CollagePhoto> photos,
    CollagePlan plan,
    FrameStyle style,
    CollageScope scope,
  ) async {
    bool needsPair(FrameStyle value) =>
        value.border &&
        value.template is BrandWatermarkTemplate &&
        (value.template as BrandWatermarkTemplate).requiresSecondPhoto;
    if ((scope == CollageScope.canvas && needsPair(style)) ||
        (scope == CollageScope.perPhoto &&
            photos.any((p) => needsPair(p.style)))) {
      throw const FormatException('多照片品牌模板请在主工作台选择对应照片；普通拼图请选用其他装裱样式');
    }
    if (scope == CollageScope.perPhoto) {
      await Future.wait([
        for (final entry in photos)
          if (entry.style.active)
            BrandAssets.instance.prepare(entry.photo, entry.style),
      ]);
    } else {
      final resolved = plan.styleForCanvas(style);
      if (resolved.active) {
        await BrandAssets.instance.prepare(
          plan.asSource('mat-collage'),
          resolved,
        );
      }
    }
  }

  static ui.Size _boundedSize(ui.Size natural, int? requested) {
    if (natural.isEmpty || !natural.isFinite) {
      throw const FormatException('拼图尺寸无效');
    }
    final edge = requested == null || requested <= 0
        ? exportEdge
        : math.min(exportEdge, requested);
    final scale = math.min(
      1.0,
      math.min(
        edge / natural.longestSide,
        math.sqrt(exportPixels / (natural.width * natural.height)),
      ),
    );
    return ui.Size(
      math.max(1.0, (natural.width * scale).floorToDouble()),
      math.max(1.0, (natural.height * scale).floorToDouble()),
    );
  }

  static ui.Size _boardRaster(
    CollagePlan plan,
    FrameStyle style,
    CollageScope scope,
    ui.Size output,
  ) {
    final resolved = plan.styleForCanvas(style);
    if (scope == CollageScope.perPhoto || !resolved.active) return output;
    final framed = FrameGeometry.resolve(
      plan.asSource('mat-collage'),
      resolved,
    ).size;
    // Rasterize only the area the unframed board actually occupies at the
    // final output scale; decorative margins do not need decoded pixels.
    return ui.Size(
      math.max(
        1.0,
        (plan.size.width * output.width / framed.width).ceilToDouble(),
      ),
      math.max(
        1.0,
        (plan.size.height * output.height / framed.height).ceilToDouble(),
      ),
    );
  }

  Future<ui.Image> _paintBoard(
    List<ui.Image> images,
    CollagePlan plan,
    List<_CollageCell> cells,
    CollagePaper paper,
    ui.Size raster,
    ui.Image? logo,
  ) => _rasterize(plan.size, raster, (canvas) {
    canvas.drawColor(
      plan.film && plan.page == CollagePage.plain
          ? const ui.Color(0xff1d2020)
          : paper.color,
      ui.BlendMode.src,
    );
    if (plan.film) {
      final inner = plan.innerBoard ?? ui.Offset.zero & plan.size;
      canvas.drawRect(inner, ui.Paint()..color = const ui.Color(0xff1d2020));
      _drawFilmRails(canvas, plan);
    }
    _drawPage(canvas, plan, paper);
    final paint = ui.Paint()..filterQuality = ui.FilterQuality.medium;
    for (var i = 0; i < cells.length; i++) {
      final item = cells[i], image = images[i];
      final target = item.fitted;
      final ui.Rect photoBounds;
      if (!item.decorate) {
        final decoded = ui.Size(
          image.width.toDouble(),
          image.height.toDouble(),
        );
        final fit = math.min(
          target.width / decoded.width,
          target.height / decoded.height,
        );
        photoBounds = ui.Rect.fromCenter(
          center: target.center,
          width: decoded.width * fit,
          height: decoded.height * fit,
        );
        canvas.drawImageRect(
          image,
          ui.Offset.zero & decoded,
          photoBounds,
          paint,
        );
      } else {
        photoBounds = item.photoInside(target);
        canvas.save();
        try {
          canvas.clipRect(item.bounds);
          canvas.translate(target.left, target.top);
          canvas.scale(item.scale, item.scale);
          const FrameRenderer().draw(
            canvas,
            image: image,
            photo: item.source.photo,
            style: item.source.style,
            palette: item.source.palette,
            logo: logo,
            // The board is already opaque. Keep transparent frame corners so
            // the chosen sheet color is identical in every output format.
            flatten: false,
            smoothPhoto: true,
          );
        } finally {
          canvas.restore();
        }
      }
      if (i < plan.cellOverlays.length) {
        final overlay = plan.cellOverlays[i];
        _drawOverlay(
          canvas,
          photoBounds,
          overlay.copyWith(
            text: expandWatermarkText(overlay.text, item.source.photo, i + 1),
          ),
          title: false,
        );
      }
    }
    if (plan.labels.isNotEmpty) _drawSheetLabels(canvas, plan, paper, cells);
    final title = plan.boardTitle;
    if (title != null) {
      _drawOverlay(
        canvas,
        plan.innerBoard ?? (ui.Offset.zero & plan.size),
        title,
        title: true,
      );
    }
  });

  static void _drawOverlay(
    ui.Canvas canvas,
    ui.Rect bounds,
    CollageOverlay overlay, {
    required bool title,
  }) {
    final text = String.fromCharCodes(
      overlay.text.trim().runes.take(title ? 100 : 80),
    );
    final short = bounds.shortestSide;
    if (text.isEmpty || short < 12 || !short.isFinite) return;
    final scale = overlay.scale.isFinite
        ? overlay.scale.clamp(.55, 2.2).toDouble()
        : 1.0;
    final padding = short * (title ? .028 : .04);
    final safe = bounds.deflate(padding);
    final size = short * (title ? .104 : .075) * scale;
    final ink = overlay.light
        ? const ui.Color(0xfffffcf5)
        : const ui.Color(0xff202120);
    final contrast = overlay.light
        ? const ui.Color(0xff1e1d1a)
        : const ui.Color(0xfffcf8ee);
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: ink,
          fontSize: size,
          fontWeight: title ? ui.FontWeight.w800 : ui.FontWeight.w700,
          letterSpacing: size * (title ? .036 : .014),
          shadows: [
            ui.Shadow(
              color: contrast.withValues(alpha: .80),
              offset: ui.Offset(0, size * .065),
              blurRadius: size * .16,
            ),
          ],
        ),
      ),
      textDirection: ui.TextDirection.ltr,
      textAlign: ui.TextAlign.center,
      maxLines: 2,
      ellipsis: '…',
    );
    double coordinate(double value, double fallback) =>
        value.isFinite ? value.clamp(0.0, 1.0).toDouble() : fallback;
    try {
      painter.layout(maxWidth: safe.width * .91);
      final left =
          (bounds.left +
                  coordinate(overlay.x, .5) * bounds.width -
                  painter.width / 2)
              .clamp(safe.left, math.max(safe.left, safe.right - painter.width))
              .toDouble();
      final top =
          (bounds.top +
                  coordinate(overlay.y, .5) * bounds.height -
                  painter.height / 2)
              .clamp(safe.top, math.max(safe.top, safe.bottom - painter.height))
              .toDouble();
      canvas.save();
      try {
        canvas.clipRect(bounds);
        final origin = ui.Offset(left, top);
        if (overlay.backing) {
          canvas.drawRRect(
            ui.RRect.fromRectAndRadius(
              (origin & painter.size).inflate(size * .20),
              ui.Radius.circular(size * .17),
            ),
            ui.Paint()..color = contrast.withValues(alpha: .55),
          );
        }
        painter.paint(canvas, origin);
      } finally {
        canvas.restore();
      }
    } finally {
      painter.dispose();
    }
  }

  static void _drawSheetLabels(
    ui.Canvas canvas,
    CollagePlan plan,
    CollagePaper paper,
    List<_CollageCell> cells,
  ) {
    final ink = paper.color.computeLuminance() < .32
        ? const ui.Color(0xffebe6da)
        : const ui.Color(0xff51504c);
    for (var i = 0; i < plan.labels.length; i++) {
      final painter = TextPainter(
        text: TextSpan(
          text: _sheetLabel(plan.labelMode, i, cells[i].source.photo),
          style: TextStyle(
            color: ink,
            fontSize: plan.labelSize,
            fontFeatures: const [ui.FontFeature.tabularFigures()],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      );
      try {
        painter.layout(maxWidth: plan.cells[i].width * .94);
        painter.paint(canvas, plan.labels[i]);
      } finally {
        painter.dispose();
      }
    }
  }

  static String _sheetLabel(CollageLabel mode, int index, PhotoData source) {
    if (mode == CollageLabel.ordinal) {
      return (index + 1).toString().padLeft(2, '0');
    }
    if (mode == CollageLabel.filename) return source.filename;
    final date = collageCaptureDate(source);
    if (date == null) return '无拍摄日期';
    if (mode == CollageLabel.monthShort) {
      const names = [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];
      return '${names[date.month - 1]} ${date.year}';
    }
    return '${date.year}-${date.month.toString().padLeft(2, '0')}';
  }

  static void _drawFilmRails(ui.Canvas c, CollagePlan plan) {
    final area = plan.innerBoard ?? ui.Offset.zero & plan.size;
    c.save();
    c.translate(area.left, area.top);
    final w = area.width, h = area.height;
    final holeW = w * .018, holeH = h * .046;
    final paper = ui.Paint()..color = const ui.Color(0xfff4eee0);
    for (var i = 0; i < 27; i++) {
      final x = w * (.025 + i * .036);
      for (final y in [h * .042, h * .910]) {
        c.drawRRect(
          ui.RRect.fromRectAndRadius(
            ui.Rect.fromLTWH(x, y, holeW, holeH),
            ui.Radius.circular(holeH * .12),
          ),
          paper,
        );
      }
    }
    final pen = ui.Paint()
      ..color = const ui.Color(0xffd4ae73)
      ..strokeWidth = h * .0017;
    c.drawLine(
      ui.Offset(w * .024, h * .108),
      ui.Offset(w * .976, h * .108),
      pen,
    );
    c.drawLine(
      ui.Offset(w * .024, h * .887),
      ui.Offset(w * .976, h * .887),
      pen,
    );
    c.restore();
  }

  static void _drawPage(ui.Canvas c, CollagePlan plan, CollagePaper paper) {
    final header = plan.pageHeader, footer = plan.pageFooter;
    if (header == null || footer == null) return;
    final ink = paper.color.computeLuminance() < .32
        ? const ui.Color(0xffeee8de)
        : const ui.Color(0xff383f3b);
    void line(String text, ui.Rect rect, double size, bool bold) {
      if (text.isEmpty) return;
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: ink,
            fontSize: size,
            fontWeight: bold ? ui.FontWeight.w700 : ui.FontWeight.w400,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
        maxLines: 2,
        ellipsis: '…',
        textAlign: plan.page == CollagePage.album
            ? ui.TextAlign.left
            : ui.TextAlign.center,
      );
      try {
        painter.layout(maxWidth: rect.width);
        c.save();
        try {
          c.clipRect(rect);
          painter.paint(
            c,
            ui.Offset(
              plan.page == CollagePage.album
                  ? rect.left
                  : rect.center.dx - painter.width / 2,
              rect.center.dy - painter.height / 2,
            ),
          );
        } finally {
          c.restore();
        }
      } finally {
        painter.dispose();
      }
    }

    line(
      plan.heading,
      header,
      math.min(header.height * .61, plan.size.shortestSide * .078),
      true,
    );
    line(
      plan.caption,
      footer,
      math.min(footer.height * .47, plan.size.shortestSide * .023),
      false,
    );
    if (plan.page == CollagePage.album) {
      final board = plan.innerBoard;
      if (board != null) {
        final margin = plan.size.shortestSide * .013;
        final pen = ui.Paint()
          ..color = ink.withValues(alpha: .22)
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = math.max(.7, plan.size.shortestSide * .00075);
        c.drawRect(board.inflate(margin), pen);
        c.drawRect(board.inflate(margin * 1.38), pen);
      }
      final y = header.bottom + plan.size.shortestSide * .008;
      c.drawLine(
        ui.Offset(header.left, y),
        ui.Offset(header.right, y),
        ui.Paint()
          ..color = ink.withValues(alpha: .30)
          ..strokeWidth = math.max(.8, plan.size.shortestSide * .0008),
      );
    }
  }

  Future<ui.Image> _finishBoard(
    ui.Image assembled,
    CollagePlan plan,
    FrameStyle style,
    CollageScope scope,
    ui.Size finalSize,
    ui.Image? logo,
    bool flatten,
  ) async {
    final resolved = plan.styleForCanvas(style);
    if (scope == CollageScope.perPhoto || !resolved.active) return assembled;
    try {
      final cover = plan.asSource('mat-collage');
      final geometry = FrameGeometry.resolve(cover, resolved);
      return await _rasterize(geometry.size, finalSize, (canvas) {
        const FrameRenderer().draw(
          canvas,
          image: assembled,
          photo: cover,
          style: resolved,
          logo: logo,
          flatten: flatten,
          smoothPhoto: true,
        );
      });
    } finally {
      assembled.dispose();
    }
  }

  static Future<ui.Image> _rasterize(
    ui.Size logical,
    ui.Size raster,
    void Function(ui.Canvas) draw,
  ) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    try {
      canvas.scale(
        raster.width / logical.width,
        raster.height / logical.height,
      );
      draw(canvas);
    } catch (_) {
      recorder.endRecording().dispose();
      rethrow;
    }
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(raster.width.toInt(), raster.height.toInt());
    } finally {
      picture.dispose();
    }
  }
}
