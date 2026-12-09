part of 'models.dart';

/// Mat's own layout primitives. Reference-family names only track coverage of
/// the observed catalogue categories; they are not reproduced recipe IDs.
enum RecipePlacement { below, above, side, overPhoto, leftSide, both }

enum RecipeLayout { centered, split, spec, signature, editorial, badge, cells }

enum RecipeArt {
  none,
  doubleRule,
  rail,
  sprockets,
  halfGauge,
  ticks,
  regMarks,
  dots,
  diagonal,
  palette,
  lanterns,
  firework,
  calendar,
  laurels,
  yearTabs,
  medal,
  paletteDots,
  paletteSquares,
  paletteRibbon,
  paletteDiamonds,
  stampEdge,
  calendarGrid,
  calendarGridTop,
  paperGrain,
}

enum RecipeAnchor { left, center, right }

enum RecipeSurface { plain, glass, softPaper, insetCard, glassCard, cameraPage }

enum RecipeContent { standard, year, month, narrative, poster, longNote }

enum SwatchShape {
  circle('圆形'),
  square('方形'),
  diamond('菱形'),
  ribbon('横条');

  const SwatchShape(this.label);
  final String label;

  static SwatchShape? parse(Object? value) {
    for (final shape in values) {
      if (shape.name == value) return shape;
    }
    return null;
  }
}

enum RecipeBadge {
  template('跟随模板'),
  none('无徽签'),
  laurels('几何桂冠'),
  medal('几何奖章');

  const RecipeBadge(this.label);
  final String label;
}

enum ParameterGridMode {
  template('跟随模板'),
  tiles('2×2 参数格'),
  rows('纵向参数表');

  const ParameterGridMode(this.label);
  final String label;
}

class RecipeOptions {
  const RecipeOptions({
    this.align,
    this.textScale = 1,
    this.outline = false,
    this.reverseColumns = false,
    this.mirror = false,
    this.badge = RecipeBadge.template,
    this.gridMode = ParameterGridMode.template,
    this.parameterFields = defaultParameterFields,
    this.parameterLabels = true,
    this.finishing = const RecipeFinishing(),
  });
  static const defaultParameterFields = [
    PhotoField.focal,
    PhotoField.aperture,
    PhotoField.shutter,
    PhotoField.iso,
  ];
  final RecipeFinishing finishing;
  final ParameterGridMode gridMode;
  final List<PhotoField> parameterFields;
  final bool parameterLabels;
  bool get needsSchema9 =>
      gridMode != ParameterGridMode.template ||
      !parameterLabels ||
      parameterFields.length != 4 ||
      parameterFields.indexed.any(
        (item) => item.$2 != defaultParameterFields[item.$1],
      );
  final RecipeAnchor? align;
  final double textScale;
  final bool outline, reverseColumns, mirror;
  final RecipeBadge badge;
  bool get needsSchema8 => mirror || badge != RecipeBadge.template;
  bool get isDefault =>
      align == null &&
      textScale == 1 &&
      !outline &&
      !reverseColumns &&
      !needsSchema8 &&
      !needsSchema9 &&
      finishing.isDefault;

  RecipeOptions copyWith({
    RecipeAnchor? align,
    bool clearAlign = false,
    double? textScale,
    bool? outline,
    bool? reverseColumns,
    bool? mirror,
    RecipeBadge? badge,
    ParameterGridMode? gridMode,
    List<PhotoField>? parameterFields,
    bool? parameterLabels,
    RecipeFinishing? finishing,
  }) => RecipeOptions(
    align: clearAlign ? null : align ?? this.align,
    textScale: textScale ?? this.textScale,
    outline: outline ?? this.outline,
    reverseColumns: reverseColumns ?? this.reverseColumns,
    mirror: mirror ?? this.mirror,
    badge: badge ?? this.badge,
    gridMode: gridMode ?? this.gridMode,
    parameterFields: parameterFields == null
        ? this.parameterFields
        : List.unmodifiable(parameterFields.take(4)),
    parameterLabels: parameterLabels ?? this.parameterLabels,
    finishing: finishing ?? this.finishing,
  );

  Map<String, Object?> toJson() => {
    if (align != null) 'align': align!.name,
    'textScale': textScale,
    'outline': outline,
    'reverseColumns': reverseColumns,
    if (mirror) 'mirror': true,
    if (badge != RecipeBadge.template) 'badge': badge.name,
    if (needsSchema9) 'gridMode': gridMode.name,
    if (needsSchema9)
      'parameterFields': parameterFields.map((f) => f.name).toList(),
    if (!parameterLabels) 'parameterLabels': false,
    if (!finishing.isDefault) 'finishing': finishing.toJson(),
  };

  factory RecipeOptions.fromJson(Map<String, dynamic> json) {
    RecipeAnchor? align;
    for (final value in RecipeAnchor.values) {
      if (value.name == json['align']) align = value;
    }
    final scale = json['textScale'];
    final fields = <PhotoField>[];
    if (json['parameterFields'] case final List raw) {
      for (final name in raw.take(32)) {
        for (final field in PhotoField.values) {
          if (field.name == name &&
              !fields.contains(field) &&
              fields.length < 4) {
            fields.add(field);
          }
        }
      }
    }
    for (final fallback in defaultParameterFields) {
      if (fields.length < 4 && !fields.contains(fallback)) fields.add(fallback);
    }
    return RecipeOptions(
      align: align,
      finishing: json['finishing'] is Map
          ? RecipeFinishing.fromJson((json['finishing'] as Map).cast())
          : const RecipeFinishing(),
      textScale: scale is num && scale.isFinite
          ? scale.toDouble().clamp(.65, 1.5)
          : 1,
      gridMode: ParameterGridMode.values.firstWhere(
        (m) => m.name == json['gridMode'],
        orElse: () => ParameterGridMode.template,
      ),
      parameterFields: List.unmodifiable(fields),
      parameterLabels: json['parameterLabels'] != false,
      outline: json['outline'] == true,
      reverseColumns: json['reverseColumns'] == true,
      mirror: json['mirror'] == true,
      badge: RecipeBadge.values.firstWhere(
        (v) => v.name == json['badge'],
        orElse: () => RecipeBadge.template,
      ),
    );
  }
}

class FrameRecipe {
  const FrameRecipe({
    this.paper = 0xfffcfaf5,
    this.accent = 0xff425950,
    this.side = .05,
    this.top = .05,
    this.bottom = .16,
    this.rail = 0,
    this.leftRail = 0,
    this.size = .038,
    this.placement = RecipePlacement.below,
    this.layout = RecipeLayout.centered,
    this.art = RecipeArt.none,
    this.anchor = RecipeAnchor.center,
    this.eyebrow = '',
    this.serif = false,
    this.includeDate = false,
    this.overlayStrength = 0,
    this.autoFields = true,
    this.surface = RecipeSurface.plain,
    this.parameterRail = false,
    this.verticalSignature = false,
    this.content = RecipeContent.standard,
  });

  /// Margins, side rail, and text size are fractions of the photo short edge.
  final double side, top, bottom, rail, leftRail, size;
  final int paper, accent;
  final RecipePlacement placement;
  final RecipeLayout layout;
  final RecipeArt art;
  final RecipeAnchor anchor;
  final String eyebrow;
  final bool serif, includeDate;
  final double overlayStrength;
  final bool autoFields;
  final RecipeSurface surface;
  final RecipeContent content;
  final bool parameterRail, verticalSignature;

  SwatchShape? get swatchShape => switch (art) {
    RecipeArt.paletteDots => SwatchShape.circle,
    RecipeArt.paletteSquares => SwatchShape.square,
    RecipeArt.paletteRibbon => SwatchShape.ribbon,
    RecipeArt.paletteDiamonds => SwatchShape.diamond,
    _ => null,
  };

  bool get supportsTypography =>
      content == RecipeContent.standard &&
      !verticalSignature &&
      !parameterRail &&
      layout != RecipeLayout.cells;
  bool get supportsColumnSwap =>
      supportsTypography &&
      layout == RecipeLayout.split &&
      placement != RecipePlacement.both;

  bool get supportsMirror =>
      surface == RecipeSurface.plain &&
      content == RecipeContent.standard &&
      !verticalSignature &&
      !parameterRail &&
      layout != RecipeLayout.cells &&
      const {
        RecipeArt.none,
        RecipeArt.doubleRule,
        RecipeArt.dots,
        RecipeArt.laurels,
        RecipeArt.medal,
        RecipeArt.paletteDots,
        RecipeArt.paletteSquares,
        RecipeArt.paletteRibbon,
        RecipeArt.paletteDiamonds,
        RecipeArt.paperGrain,
      }.contains(art) &&
      !calendar;
  bool get supportsBadge =>
      surface == RecipeSurface.plain &&
      content == RecipeContent.standard &&
      !verticalSignature &&
      !parameterRail &&
      top >= .04 &&
      const {RecipeArt.none, RecipeArt.laurels, RecipeArt.medal}.contains(art);

  static FrameRecipe? forStyle(FrameStyle style) {
    final original = byId(style.templateId);
    if (original == null) return null;
    final opts = style.recipeOptions;
    final flip = original.supportsMirror && opts.mirror;
    final changeBadge =
        original.supportsBadge && opts.badge != RecipeBadge.template;
    final relocateBadge =
        original.supportsBadge &&
        (opts.finishing.badgeRegion != BadgeRegion.template ||
            opts.finishing.badgeCount != 1 ||
            opts.finishing.badgeAnchor != RecipeAnchor.center ||
            opts.finishing.badgePosition != .85);
    if (!flip && !changeBadge && !relocateBadge) return original;
    RecipeAnchor anchor = original.anchor;
    RecipePlacement placement = original.placement;
    if (flip) {
      anchor = switch (anchor) {
        RecipeAnchor.left => RecipeAnchor.right,
        RecipeAnchor.right => RecipeAnchor.left,
        RecipeAnchor.center => RecipeAnchor.center,
      };
      placement = switch (placement) {
        RecipePlacement.side => RecipePlacement.leftSide,
        RecipePlacement.leftSide => RecipePlacement.side,
        _ => placement,
      };
    }
    final badge = !style.watermark
        ? RecipeArt.none
        : switch (opts.badge) {
            RecipeBadge.template => original.art,
            RecipeBadge.none => RecipeArt.none,
            RecipeBadge.laurels => RecipeArt.laurels,
            RecipeBadge.medal => RecipeArt.medal,
          };
    return FrameRecipe(
      paper: original.paper,
      accent: original.accent,
      side: original.side,
      top: original.top,
      bottom: original.bottom,
      rail: flip ? original.leftRail : original.rail,
      leftRail: flip ? original.rail : original.leftRail,
      size: original.size,
      placement: placement,
      layout: original.layout,
      art: relocateBadge
          ? RecipeArt.none
          : (changeBadge ? badge : original.art),
      anchor: anchor,
      eyebrow: original.eyebrow,
      serif: original.serif,
      includeDate: original.includeDate,
      overlayStrength: original.overlayStrength,
      autoFields: original.autoFields,
      surface: original.surface,
      parameterRail: original.parameterRail,
      verticalSignature: original.verticalSignature,
      content: original.content,
    );
  }

  bool get calendar =>
      art == RecipeArt.calendarGrid || art == RecipeArt.calendarGridTop;

  static FrameRecipe? byId(String id) {
    final template = FrameTemplate.byId(id);
    return template is RecipeTemplate ? template.recipe : null;
  }
}

class RecipeTemplate extends FrameTemplate {
  const RecipeTemplate(
    String id,
    String name,
    String category,
    this.referenceFamily,
    this.recipe,
  ) : super(id, name, category, FrameKind.recipe);

  final String referenceFamily;
  final FrameRecipe recipe;
}

const parityTemplates = <RecipeTemplate>[
  RecipeTemplate(
    '17',
    '留白双线相框',
    '相框',
    '相框',
    FrameRecipe(
      paper: 0xfff5f0e6,
      accent: 0xff7b6249,
      side: .093,
      top: .093,
      bottom: .19,
      art: RecipeArt.doubleRule,
      layout: RecipeLayout.signature,
      serif: true,
    ),
  ),
  RecipeTemplate(
    '18',
    '胶片相机暗轨',
    '胶片相机边框',
    '胶片相机边框',
    FrameRecipe(
      paper: 0xff25201c,
      accent: 0xffe6b465,
      side: .068,
      top: .10,
      bottom: .20,
      art: RecipeArt.rail,
      layout: RecipeLayout.spec,
      eyebrow: 'FILM CAMERA',
    ),
  ),
  RecipeTemplate(
    '19',
    '琥珀片孔',
    '胶片边框',
    '胶片边框',
    FrameRecipe(
      paper: 0xff151b1b,
      accent: 0xffd79156,
      side: .036,
      top: .116,
      bottom: .22,
      art: RecipeArt.sprockets,
      layout: RecipeLayout.split,
      eyebrow: 'FILM STRIP',
    ),
  ),
  RecipeTemplate(
    '20',
    '半幅侧轨',
    '半幅风格',
    'X Half',
    FrameRecipe(
      paper: 0xffe7e1d4,
      accent: 0xffa45c45,
      side: .044,
      top: .055,
      bottom: .056,
      rail: .32,
      placement: RecipePlacement.side,
      art: RecipeArt.halfGauge,
      layout: RecipeLayout.editorial,
      eyebrow: 'HALF FRAME',
      serif: true,
    ),
  ),
  RecipeTemplate(
    '21',
    '经典参数条',
    '经典水印',
    '经典水印',
    FrameRecipe(
      paper: 0xfffaf9f6,
      accent: 0xff6d7173,
      side: .018,
      top: .018,
      bottom: .16,
      art: RecipeArt.ticks,
      layout: RecipeLayout.split,
    ),
  ),
  RecipeTemplate(
    '22',
    '纯白窄款',
    '白色边框',
    '白色边框',
    FrameRecipe(
      paper: 0xffffffff,
      accent: 0xff96938e,
      side: .034,
      top: .034,
      bottom: .098,
      size: .028,
      layout: RecipeLayout.centered,
    ),
  ),
  RecipeTemplate(
    '23',
    '雾面参数签',
    '透明水印',
    '透明水印',
    FrameRecipe(
      side: 0,
      top: 0,
      bottom: 0,
      accent: 0xffefebe0,
      placement: RecipePlacement.overPhoto,
      layout: RecipeLayout.spec,
      anchor: RecipeAnchor.right,
      overlayStrength: .26,
      size: .029,
    ),
  ),
  RecipeTemplate(
    '24',
    '作者侧签',
    '个人水印',
    '个人水印',
    FrameRecipe(
      paper: 0xfff4eadf,
      accent: 0xff75564e,
      side: .056,
      top: .056,
      bottom: .056,
      rail: .40,
      placement: RecipePlacement.side,
      art: RecipeArt.regMarks,
      layout: RecipeLayout.signature,
      eyebrow: 'BY THE PHOTOGRAPHER',
      serif: true,
    ),
  ),
  RecipeTemplate(
    '25',
    '画报卷首',
    '杂志风格',
    '杂志风格',
    FrameRecipe(
      paper: 0xfff7f5ee,
      accent: 0xff9c3631,
      side: .054,
      top: .23,
      bottom: .077,
      placement: RecipePlacement.above,
      art: RecipeArt.ticks,
      layout: RecipeLayout.editorial,
      eyebrow: 'PHOTO EDITION',
      serif: true,
    ),
  ),
  RecipeTemplate(
    '26',
    '素纸四点',
    '简约边框',
    '简约边框',
    FrameRecipe(
      paper: 0xfff2f1eb,
      accent: 0xff677068,
      side: .070,
      top: .070,
      bottom: .122,
      size: .026,
      art: RecipeArt.dots,
      layout: RecipeLayout.centered,
    ),
  ),
  RecipeTemplate(
    '27',
    '展签卡纸',
    '大师边框',
    '大师边框',
    FrameRecipe(
      paper: 0xffe3d7c0,
      accent: 0xff70533b,
      side: .115,
      top: .115,
      bottom: .224,
      art: RecipeArt.doubleRule,
      layout: RecipeLayout.editorial,
      serif: true,
      eyebrow: 'EXHIBITION PRINT',
    ),
  ),
  RecipeTemplate(
    '28',
    '无框短签',
    '无边框水印',
    '无边框水印',
    FrameRecipe(
      side: 0,
      top: 0,
      bottom: 0,
      accent: 0xffffffff,
      placement: RecipePlacement.overPhoto,
      layout: RecipeLayout.signature,
      anchor: RecipeAnchor.left,
      size: .034,
      serif: true,
    ),
  ),
  RecipeTemplate(
    '29',
    '方幅参数带',
    '方幅参数',
    '哈苏水印',
    FrameRecipe(
      paper: 0xff292c2e,
      accent: 0xfff6d7bc,
      side: .06,
      top: .06,
      bottom: .195,
      art: RecipeArt.halfGauge,
      layout: RecipeLayout.spec,
      eyebrow: 'SQUARE FORMAT',
    ),
  ),
  RecipeTemplate(
    '30',
    '多巴胺糖纸',
    '多巴胺水印',
    '多巴胺水印',
    FrameRecipe(
      paper: 0xffffda63,
      accent: 0xffd12c63,
      side: .068,
      top: .079,
      bottom: .199,
      art: RecipeArt.dots,
      layout: RecipeLayout.badge,
      eyebrow: 'BRIGHT DAY',
    ),
  ),
  RecipeTemplate(
    '31',
    '公路里程签',
    '机车水印',
    '机车水印',
    FrameRecipe(
      paper: 0xff2c3033,
      accent: 0xfff0a644,
      side: .078,
      top: .073,
      bottom: .205,
      art: RecipeArt.diagonal,
      layout: RecipeLayout.spec,
      eyebrow: 'ROAD RECORD',
    ),
  ),
  RecipeTemplate(
    '32',
    '取色留样',
    '颜色水印',
    '颜色水印',
    FrameRecipe(
      paper: 0xffebe7df,
      accent: 0xff47556c,
      side: .059,
      top: .064,
      bottom: .205,
      art: RecipeArt.palette,
      layout: RecipeLayout.split,
      eyebrow: 'COLOR STUDY',
    ),
  ),
  RecipeTemplate(
    '33',
    '灯影节笺',
    '节日水印',
    '节日水印',
    FrameRecipe(
      paper: 0xffa64337,
      accent: 0xffffdf99,
      side: .094,
      top: .11,
      bottom: .21,
      art: RecipeArt.lanterns,
      layout: RecipeLayout.centered,
      eyebrow: '佳节留影',
      serif: true,
    ),
  ),
  RecipeTemplate(
    '34',
    '新岁花火',
    '新年水印',
    '新年水印',
    FrameRecipe(
      paper: 0xff20283f,
      accent: 0xffefca7b,
      side: .089,
      top: .10,
      bottom: .225,
      art: RecipeArt.firework,
      layout: RecipeLayout.editorial,
      eyebrow: '新岁纪念',
      includeDate: true,
    ),
  ),
  RecipeTemplate(
    '35',
    '日历页签',
    '日历水印',
    '日历水印',
    FrameRecipe(
      paper: 0xffe9efec,
      accent: 0xff52766e,
      side: .072,
      top: .076,
      bottom: .206,
      art: RecipeArt.calendar,
      layout: RecipeLayout.spec,
      includeDate: true,
    ),
  ),
  RecipeTemplate(
    '36',
    '展映花冠',
    '大奖水印',
    '大奖水印',
    FrameRecipe(
      paper: 0xffe8e3d6,
      accent: 0xff8d6348,
      side: .078,
      top: .108,
      bottom: .218,
      art: RecipeArt.laurels,
      layout: RecipeLayout.badge,
      eyebrow: '作品展映',
      serif: true,
    ),
  ),
  RecipeTemplate(
    '37',
    '年轮纪念',
    '年度纪念',
    '2025年度水印',
    FrameRecipe(
      paper: 0xff27433e,
      accent: 0xffb9d2ae,
      side: .081,
      top: .194,
      bottom: .087,
      placement: RecipePlacement.above,
      art: RecipeArt.yearTabs,
      layout: RecipeLayout.editorial,
      includeDate: true,
      eyebrow: '年度影记',
    ),
  ),
  RecipeTemplate(
    '38',
    '金色章框',
    '金奖水印',
    '金奖水印',
    FrameRecipe(
      paper: 0xff312a24,
      accent: 0xffd6ad66,
      side: .098,
      top: .108,
      bottom: .217,
      art: RecipeArt.medal,
      layout: RecipeLayout.badge,
      eyebrow: '精选作品',
      serif: true,
    ),
  ),
];
