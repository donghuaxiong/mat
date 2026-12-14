import 'dart:convert';
import 'dart:typed_data';

import 'brand_catalog.dart';
import 'photo_look.dart';
export 'photo_look.dart';
export 'device_overlay_profiles.dart';
export 'brand_catalog.dart';

part 'parity_catalog.dart';
part 'recipe_finishing.dart';
part 'camera_shells.dart';
part 'thumbnail_recipes.dart';
part 'thumbnail_recipes_phase4.dart';
part 'thumbnail_recipes_phase5.dart';
part 'priority_recipes.dart';
part 'remaining_recipes.dart';
part 'brand_templates.dart';
part 'brand_templates_phase2.dart';
part 'personal_brand_options.dart';

enum WorkspaceView { list, gallery, templates }

enum Appearance { system, light, dark }

enum OutputFormat {
  jpeg('JPEG', true),
  png('PNG', false),
  heic('HEIC', true),
  tiff('TIFF', false);

  const OutputFormat(this.label, this.lossy);
  final String label;
  final bool lossy;
  bool get flatten => lossy;
}

enum CanvasAspect {
  natural('原比例', 0, 0),
  square('1:1', 1, 1),
  social('4:5', 4, 5),
  editorial('3:4', 3, 4),
  printPortrait('2:3', 2, 3),
  printLandscape('3:2', 3, 2),
  widescreen('16:9', 16, 9),
  story('9:16', 9, 16);

  const CanvasAspect(this.label, this.unitsX, this.unitsY);
  final String label;
  final int unitsX, unitsY;
}

class MarkPoint {
  const MarkPoint(this.x, this.y);
  final double x, y;
}

class FrameInsets {
  const FrameInsets({
    this.left = 0,
    this.top = 0,
    this.right = 0,
    this.bottom = 0,
  });
  final double left, top, right, bottom;

  FrameInsets copyWith({
    double? left,
    double? top,
    double? right,
    double? bottom,
  }) => FrameInsets(
    left: left ?? this.left,
    top: top ?? this.top,
    right: right ?? this.right,
    bottom: bottom ?? this.bottom,
  );
  Map<String, double> toJson() => {
    'left': left,
    'top': top,
    'right': right,
    'bottom': bottom,
  };
  factory FrameInsets.fromJson(Map<String, dynamic> json) {
    double read(String k) {
      final v = json[k];
      return v is num && v.isFinite ? v.toDouble().clamp(-.30, .30) : 0;
    }

    return FrameInsets(
      left: read('left'),
      top: read('top'),
      right: read('right'),
      bottom: read('bottom'),
    );
  }
}

class MarkLayout {
  const MarkLayout({
    this.point = const MarkPoint(1, 1),
    this.textScale = 1,
    this.logoScale = 1,
    this.inset = .045,
    this.darkInk = false,
    this.fontFamily,
    this.italic = false,
    this.inkArgb,
  });
  final MarkPoint point;
  final double textScale, logoScale, inset;
  final bool darkInk;
  final String? fontFamily;
  final bool italic;
  final int? inkArgb;

  factory MarkLayout.fromAnchor(String anchor) => MarkLayout(
    point: MarkPoint(
      anchor.endsWith('Left') ? 0 : (anchor.endsWith('Center') ? .5 : 1),
      anchor.startsWith('top') ? 0 : 1,
    ),
  );

  MarkLayout copyWith({
    MarkPoint? point,
    double? textScale,
    double? logoScale,
    double? inset,
    bool? darkInk,
    String? fontFamily,
    bool clearFont = false,
    bool? italic,
    int? inkArgb,
    bool clearInk = false,
  }) => MarkLayout(
    point: point ?? this.point,
    textScale: textScale ?? this.textScale,
    logoScale: logoScale ?? this.logoScale,
    inset: inset ?? this.inset,
    darkInk: darkInk ?? this.darkInk,
    fontFamily: clearFont ? null : fontFamily ?? this.fontFamily,
    italic: italic ?? this.italic,
    inkArgb: clearInk ? null : inkArgb ?? this.inkArgb,
  );

  Map<String, Object?> toJson() => {
    'x': point.x,
    'y': point.y,
    'textScale': textScale,
    'logoScale': logoScale,
    'inset': inset,
    'darkInk': darkInk,
    if (fontFamily != null) 'fontFamily': fontFamily,
    if (italic) 'italic': true,
    if (inkArgb != null) 'inkArgb': inkArgb,
  };

  factory MarkLayout.fromJson(Map<String, dynamic> json) {
    double value(String key, double fallback, double lo, double hi) {
      final v = json[key];
      return v is num && v.isFinite ? v.toDouble().clamp(lo, hi) : fallback;
    }

    return MarkLayout(
      point: MarkPoint(value('x', 1, 0, 1), value('y', 1, 0, 1)),
      textScale: value('textScale', 1, .5, 2),
      logoScale: value('logoScale', 1, .5, 2),
      inset: value('inset', .045, .01, .12),
      darkInk: json['darkInk'] == true,
      fontFamily: json['fontFamily'] is String
          ? json['fontFamily'] as String
          : null,
      italic: json['italic'] == true,
      inkArgb: json['inkArgb'] is int ? json['inkArgb'] as int : null,
    );
  }
}

enum TextLayerPattern {
  single('单枚'),
  grid('整齐铺排'),
  staggered('交错铺排');

  const TextLayerPattern(this.label);
  final String label;
}

enum TextLayerDensity {
  loose('疏'),
  regular('中'),
  dense('密');

  const TextLayerDensity(this.label);
  final String label;
}

class TextWatermarkLayer {
  const TextWatermarkLayer({
    required this.text,
    this.x = .5,
    this.y = .5,
    this.scale = 1,
    this.opacity = .8,
    this.color = 0xfffcfaf5,
    this.italic = false,
    this.degrees = 0,
    this.pattern = TextLayerPattern.single,
    this.density = TextLayerDensity.regular,
  });

  final String text;
  final double x, y, scale, opacity;
  final int color;
  final bool italic;
  final double degrees;
  final TextLayerPattern pattern;
  final TextLayerDensity density;

  bool get usesTransform =>
      degrees != 0 ||
      pattern != TextLayerPattern.single ||
      density != TextLayerDensity.regular;

  TextWatermarkLayer copyWith({
    String? text,
    double? x,
    double? y,
    double? scale,
    double? opacity,
    int? color,
    bool? italic,
    double? degrees,
    TextLayerPattern? pattern,
    TextLayerDensity? density,
  }) => TextWatermarkLayer(
    text: text ?? this.text,
    x: x ?? this.x,
    y: y ?? this.y,
    scale: scale ?? this.scale,
    opacity: opacity ?? this.opacity,
    color: color ?? this.color,
    italic: italic ?? this.italic,
    degrees: degrees ?? this.degrees,
    pattern: pattern ?? this.pattern,
    density: density ?? this.density,
  );

  Map<String, Object?> toJson() => {
    'text': text,
    'x': x,
    'y': y,
    'scale': scale,
    'opacity': opacity,
    'color': color,
    if (italic) 'italic': true,
    if (degrees != 0) 'degrees': degrees,
    if (pattern != TextLayerPattern.single) 'pattern': pattern.name,
    if (density != TextLayerDensity.regular) 'density': density.name,
  };

  factory TextWatermarkLayer.fromJson(Map<String, dynamic> json) {
    double read(String key, double fallback, double min, double max) {
      final v = json[key];
      return v is num && v.isFinite ? v.toDouble().clamp(min, max) : fallback;
    }

    final s = json['text'] is String ? (json['text'] as String).trim() : '';
    return TextWatermarkLayer(
      text: s.length <= 260 ? s : s.substring(0, 260),
      x: read('x', .5, 0, 1),
      y: read('y', .5, 0, 1),
      scale: read('scale', 1, .35, 3),
      opacity: read('opacity', .8, .08, 1),
      color: json['color'] is int
          ? (json['color'] as int) & 0xffffffff
          : 0xfffcfaf5,
      italic: json['italic'] == true,
      degrees: read('degrees', 0, -180, 180),
      pattern: TextLayerPattern.values.firstWhere(
        (item) => item.name == json['pattern'],
        orElse: () => TextLayerPattern.single,
      ),
      density: TextLayerDensity.values.firstWhere(
        (item) => item.name == json['density'],
        orElse: () => TextLayerDensity.regular,
      ),
    );
  }
}

enum PhotoField {
  camera('机型'),
  lens('镜头'),
  focal('焦距'),
  aperture('光圈'),
  shutter('快门'),
  iso('感光度'),
  make('设备品牌'),
  captureDate('拍摄日期'),
  exposureBias('曝光补偿'),
  whiteBalance('白平衡'),
  flash('闪光灯'),
  orientation('原始方向'),
  pixelSize('照片尺寸');

  const PhotoField(this.label);
  final String label;
}

enum FrameKind {
  white,
  black,
  plate,
  centered,
  thin,
  gallery,
  corner,
  stamp,
  blur,
  film,
  instant,
  cinema,
  magazine,
  color,
  folio,
  roundedCard,
  recipe,
  cameraShell,
}

class FrameTemplate {
  const FrameTemplate(this.id, this.name, this.category, this.kind);
  final String id;
  final String name;
  final String category;
  final FrameKind kind;
  String? get brandId {
    final value = BrandCatalog.bodyByTemplate(id)?.brandId;
    return value == null || value.isEmpty ? null : value;
  }

  Set<String> get associatedBrandIds => {?brandId};

  String get searchText {
    final brand = BrandCatalog.brandById(brandId);
    return '$id $name $category ${brand?.name ?? ''} '
            '${brand?.englishName ?? ''} ${brand?.aliases.join(' ') ?? ''}'
        .toLowerCase();
  }

  String get label => '$id · $name';

  static const all = [
    FrameTemplate('01', '白底双列', '参数', FrameKind.white),
    FrameTemplate('02', '黑底双列', '参数', FrameKind.black),
    FrameTemplate('03', '四格铭牌', '参数', FrameKind.plate),
    FrameTemplate('04', '居中极简信息栏', '参数', FrameKind.centered),
    FrameTemplate('05', '细白框＋图内小字', '简约', FrameKind.thin),
    FrameTemplate('06', '画廊留白', '简约', FrameKind.gallery),
    FrameTemplate('07', '图内角标签名', '签名', FrameKind.corner),
    FrameTemplate('08', '图内居中印记', '签名', FrameKind.stamp),
    FrameTemplate('09', '虚化悬浮', '简约', FrameKind.blur),
    FrameTemplate('10', '胶卷齿孔', '创意', FrameKind.film),
    FrameTemplate('11', '即时相纸', '创意', FrameKind.instant),
    FrameTemplate('12', '电影宽幅', '创意', FrameKind.cinema),
    FrameTemplate('13', '杂志封面', '创意', FrameKind.magazine),
    FrameTemplate('14', '色卡漫步', '创意', FrameKind.color),
    FrameTemplate('15', '摄影画册侧签', '创意', FrameKind.folio),
    FrameTemplate('16', '圆角卡纸', '简约', FrameKind.roundedCard),
    ...parityTemplates,
    ...cameraShellTemplates,
    ...thumbnailRecipes,
    ...thumbnailRecipesPhase4,
    ...thumbnailRecipesPhase5,
    ...priorityRecipes,
    ...remainingRecipes,
    ...brandWatermarkTemplates,
  ];
  static FrameTemplate byId(String id) =>
      all.firstWhere((t) => t.id == id, orElse: () => all.first);
}

class PhotoData {
  const PhotoData({
    required this.path,
    required this.width,
    required this.height,
    this.name,
    this.fields = const {},
    this.hdr = false,
    this.date,
  });
  final String path;

  /// Display name when [path] is not a real file path (Android content URIs).
  final String? name;
  final int width;
  final int height;
  final Map<PhotoField, String> fields;
  final bool hdr;
  final String? date;
  String get filename => name ?? path.split(RegExp(r'[/\\]')).last;
  double get aspectRatio => width / height;
  PhotoData withEdits(Map<PhotoField, String> edits) => PhotoData(
    path: path,
    name: name,
    width: width,
    height: height,
    fields: {...fields, ...edits},
    hdr: hdr,
    date: date,
  );
}

enum LogoAnchorArea {
  photo('照片内'),
  canvas('整张成片');

  const LogoAnchorArea(this.label);
  final String label;
}

/// Independent layout for the current user PNG. Null means follow the frame.
class LogoLayout {
  const LogoLayout({
    this.point = const MarkPoint(.88, .88),
    this.scale = .18,
    this.opacity = 1,
    this.degrees = 0,
    this.area = LogoAnchorArea.photo,
  });
  static const minScale = .03;
  static const maxScale = .65;

  final MarkPoint point;
  final double scale, opacity, degrees;
  final LogoAnchorArea area;

  LogoLayout copyWith({
    MarkPoint? point,
    double? scale,
    double? opacity,
    double? degrees,
    LogoAnchorArea? area,
  }) => LogoLayout(
    point: point ?? this.point,
    scale: scale ?? this.scale,
    opacity: opacity ?? this.opacity,
    degrees: degrees ?? this.degrees,
    area: area ?? this.area,
  );

  Map<String, Object?> toJson() => {
    'x': point.x,
    'y': point.y,
    'scale': scale,
    'opacity': opacity,
    'degrees': degrees,
    'area': area.name,
  };

  factory LogoLayout.fromJson(Map<String, dynamic> json) {
    double read(String key, double fallback, double min, double max) {
      final value = json[key];
      return value is num && value.isFinite
          ? value.toDouble().clamp(min, max)
          : fallback;
    }

    return LogoLayout(
      point: MarkPoint(read('x', .88, 0, 1), read('y', .88, 0, 1)),
      scale: read('scale', .18, minScale, maxScale),
      opacity: read('opacity', 1, .05, 1),
      degrees: read('degrees', 0, -180, 180),
      area: LogoAnchorArea.values.firstWhere(
        (entry) => entry.name == json['area'],
        orElse: () => LogoAnchorArea.photo,
      ),
    );
  }
}

enum CalendarWeekStart {
  monday('周一'),
  sunday('周日');

  const CalendarWeekStart(this.label);
  final String label;

  List<String> get weekdayLabels => this == sunday
      ? const ['S', 'M', 'T', 'W', 'T', 'F', 'S']
      : const ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  int column(int isoWeekday) =>
      this == sunday ? isoWeekday % 7 : isoWeekday - 1;
}

enum FestiveIcon {
  template('跟随模板'),
  moonCake('月饼'),
  fullMoon('月亮'),
  none('隐藏装饰');

  const FestiveIcon(this.label);
  final String label;
}

class FrameStyle {
  static const currentSchema = 16;

  const FrameStyle({
    this.templateId = '01',
    this.border = true,
    this.watermark = true,
    this.look = PhotoLook.none,
    this.lookStrength = 1,
    this.signature = '',
    this.subtitle = '',
    this.borderScale = 1,
    this.opacity = 1,
    this.fields = const {
      PhotoField.camera,
      PhotoField.focal,
      PhotoField.aperture,
      PhotoField.shutter,
      PhotoField.iso,
    },
    this.logo,
    this.logoLayout,
    this.corner = 'bottomRight',
    this.solid,
    this.canvasAspect = CanvasAspect.natural,
    this.canvasTop = .5,
    this.markLayout,
    this.edgeAdjust,
    this.textLayers = const [],
    this.calendarWeekStart = CalendarWeekStart.monday,
    this.paperShadow = true,
    this.swatchShape,
    this.recipeOptions = const RecipeOptions(),
    this.brandLogoId,
    this.autoBrandLogo = false,
    this.secondaryBrandLogoId,
    this.personalBrand = const PersonalBrandOptions(),
    this.festiveIcon = FestiveIcon.template,
    this.insetExposure = false,
  });
  final String templateId;
  final bool border;
  final bool watermark;
  final PhotoLook look;
  final double lookStrength;
  final String signature;
  final String subtitle;
  final double borderScale;
  final double opacity;
  final Set<PhotoField> fields;
  final Uint8List? logo;
  final LogoLayout? logoLayout;
  bool get templateUsesLogo => logo != null && logoLayout == null;
  final String corner;
  final int? solid;
  final CanvasAspect canvasAspect;
  final double canvasTop;
  final MarkLayout? markLayout;
  final FrameInsets? edgeAdjust;
  final List<TextWatermarkLayer> textLayers;
  final CalendarWeekStart calendarWeekStart;
  final bool paperShadow;
  final SwatchShape? swatchShape;
  final RecipeOptions recipeOptions;

  /// null: automatic/template; 'none': hide; otherwise a bundled logo ID.
  final String? brandLogoId;
  final bool autoBrandLogo;

  /// Independent second mark on dual-brand layouts; null follows the template.
  final String? secondaryBrandLogoId;
  final PersonalBrandOptions personalBrand;
  final FestiveIcon festiveIcon;
  final bool insetExposure;
  FrameTemplate get template => FrameTemplate.byId(templateId);
  bool get active =>
      border ||
      watermark ||
      canvasAspect != CanvasAspect.natural ||
      (look != PhotoLook.none && lookStrength > 0);

  FrameStyle copyWith({
    String? templateId,
    bool? border,
    bool? watermark,
    PhotoLook? look,
    double? lookStrength,
    String? signature,
    String? subtitle,
    double? borderScale,
    double? opacity,
    Set<PhotoField>? fields,
    Uint8List? logo,
    bool removeLogo = false,
    LogoLayout? logoLayout,
    bool clearLogoLayout = false,
    String? corner,
    int? solid,
    bool clearSolid = false,
    CanvasAspect? canvasAspect,
    double? canvasTop,
    MarkLayout? markLayout,
    bool clearMarkLayout = false,
    FrameInsets? edgeAdjust,
    bool clearEdgeAdjust = false,
    List<TextWatermarkLayer>? textLayers,
    CalendarWeekStart? calendarWeekStart,
    bool? paperShadow,
    SwatchShape? swatchShape,
    bool clearSwatchShape = false,
    RecipeOptions? recipeOptions,
    String? brandLogoId,
    bool clearBrandLogo = false,
    bool? autoBrandLogo,
    String? secondaryBrandLogoId,
    bool clearSecondaryBrandLogo = false,
    PersonalBrandOptions? personalBrand,
    FestiveIcon? festiveIcon,
    bool? insetExposure,
  }) => FrameStyle(
    templateId: templateId ?? this.templateId,
    border: border ?? this.border,
    watermark: watermark ?? this.watermark,
    look: look ?? this.look,
    lookStrength: lookStrength ?? this.lookStrength,
    signature: signature ?? this.signature,
    subtitle: subtitle ?? this.subtitle,
    borderScale: borderScale ?? this.borderScale,
    opacity: opacity ?? this.opacity,
    fields: fields ?? this.fields,
    logo: removeLogo ? null : logo ?? this.logo,
    logoLayout: removeLogo || clearLogoLayout
        ? null
        : logoLayout ?? this.logoLayout,
    corner: corner ?? this.corner,
    solid: clearSolid ? null : solid ?? this.solid,
    canvasAspect: canvasAspect ?? this.canvasAspect,
    canvasTop: canvasTop ?? this.canvasTop,
    markLayout: clearMarkLayout ? null : markLayout ?? this.markLayout,
    edgeAdjust: clearEdgeAdjust ? null : edgeAdjust ?? this.edgeAdjust,
    textLayers: textLayers == null
        ? this.textLayers
        : List.unmodifiable(textLayers.take(6)),
    calendarWeekStart: calendarWeekStart ?? this.calendarWeekStart,
    paperShadow: paperShadow ?? this.paperShadow,
    swatchShape: clearSwatchShape ? null : swatchShape ?? this.swatchShape,
    recipeOptions: recipeOptions ?? this.recipeOptions,
    brandLogoId: clearBrandLogo ? null : brandLogoId ?? this.brandLogoId,
    autoBrandLogo: autoBrandLogo ?? this.autoBrandLogo,
    secondaryBrandLogoId: clearSecondaryBrandLogo
        ? null
        : secondaryBrandLogoId ?? this.secondaryBrandLogoId,
    personalBrand: personalBrand ?? this.personalBrand,
    festiveIcon: festiveIcon ?? this.festiveIcon,
    insetExposure: insetExposure ?? this.insetExposure,
  );

  Map<String, Object?> toJson() => {
    'version': look != PhotoLook.none
        ? 16
        : insetExposure
        ? 15
        : festiveIcon != FestiveIcon.template
        ? 14
        : !personalBrand.isDefault
        ? 13
        : secondaryBrandLogoId != null
        ? 12
        : brandLogoId != null ||
              autoBrandLogo ||
              template is BrandWatermarkTemplate
        ? 11
        : !recipeOptions.finishing.isDefault
        ? 10
        : recipeOptions.needsSchema9
        ? 9
        : recipeOptions.needsSchema8
        ? 8
        : !recipeOptions.isDefault
        ? 7
        : calendarWeekStart != CalendarWeekStart.monday ||
              !paperShadow ||
              swatchShape != null
        ? 6
        : (logo != null && logoLayout != null
              ? 5
              : (textLayers.any((layer) => layer.usesTransform) ? 4 : 3)),
    'template': templateId,
    'border': border,
    'watermark': watermark,
    if (look != PhotoLook.none) ...{
      'look': look.id,
      'lookStrength': lookStrength,
    },
    'signature': signature,
    'subtitle': subtitle,
    'borderScale': borderScale,
    'opacity': opacity,
    'fields': fields.map((f) => f.name).toList(),
    'corner': corner,
    'solid': solid,
    'canvasAspect': canvasAspect.name,
    'canvasTop': canvasTop,
    if (markLayout != null) 'markLayout': markLayout!.toJson(),
    if (edgeAdjust != null) 'edgeAdjust': edgeAdjust!.toJson(),
    if (textLayers.isNotEmpty)
      'textLayers': textLayers.map((l) => l.toJson()).toList(),
    if (logo != null) 'logo': base64Encode(logo!),
    if (logo != null && logoLayout != null) 'logoLayout': logoLayout!.toJson(),
    if (calendarWeekStart != CalendarWeekStart.monday)
      'calendarWeekStart': calendarWeekStart.name,
    if (!paperShadow) 'paperShadow': false,
    if (swatchShape != null) 'swatchShape': swatchShape!.name,
    if (!recipeOptions.isDefault) 'recipeOptions': recipeOptions.toJson(),
    if (brandLogoId != null) 'brandLogoId': brandLogoId,
    if (autoBrandLogo) 'autoBrandLogo': true,
    if (secondaryBrandLogoId != null)
      'secondaryBrandLogoId': secondaryBrandLogoId,
    if (!personalBrand.isDefault) 'personalBrand': personalBrand.toJson(),
    if (festiveIcon != FestiveIcon.template) 'festiveIcon': festiveIcon.name,
    if (insetExposure) 'insetExposure': true,
  };

  factory FrameStyle.fromJson(Map<String, dynamic> json) {
    final strength = json['lookStrength'];
    final txt = json['logo'];
    final logo = txt is String && txt.length <= 1400000
        ? base64Decode(txt)
        : null;
    final rawBrand = json['brandLogoId'];
    final safeBrand =
        rawBrand is String &&
            (rawBrand == 'none' || BrandCatalog.logoById(rawBrand) != null)
        ? rawBrand
        : null;
    return FrameStyle(
      templateId: FrameTemplate.byId(json['template'] as String? ?? '01').id,
      brandLogoId: safeBrand,
      insetExposure: json['insetExposure'] == true,
      festiveIcon: FestiveIcon.values.firstWhere(
        (it) => it.name == json['festiveIcon'],
        orElse: () => FestiveIcon.template,
      ),
      personalBrand: json['personalBrand'] is Map
          ? PersonalBrandOptions.fromJson((json['personalBrand'] as Map).cast())
          : const PersonalBrandOptions(),
      secondaryBrandLogoId:
          json['secondaryBrandLogoId'] is String &&
              (json['secondaryBrandLogoId'] == 'none' ||
                  BrandCatalog.logoById(json['secondaryBrandLogoId']) != null)
          ? json['secondaryBrandLogoId'] as String
          : null,
      autoBrandLogo: json['autoBrandLogo'] == true,
      calendarWeekStart: json['calendarWeekStart'] == 'sunday'
          ? CalendarWeekStart.sunday
          : CalendarWeekStart.monday,
      paperShadow: json['paperShadow'] != false,
      swatchShape: SwatchShape.parse(json['swatchShape']),
      recipeOptions: json['recipeOptions'] is Map
          ? RecipeOptions.fromJson((json['recipeOptions'] as Map).cast())
          : const RecipeOptions(),
      border: json['border'] as bool? ?? true,
      watermark: json['watermark'] as bool? ?? true,
      look: PhotoLook.read(json['look']),
      lookStrength: strength is num && strength.isFinite
          ? strength.toDouble().clamp(0.0, 1.0)
          : 1,
      signature: json['signature'] as String? ?? '',
      subtitle: json['subtitle'] as String? ?? '',
      borderScale: (json['borderScale'] as num? ?? 1).toDouble().clamp(.5, 2),
      opacity: (json['opacity'] as num? ?? 1).toDouble().clamp(.2, 1),
      fields: json['fields'] is List
          ? PhotoField.values
                .where((f) => (json['fields'] as List).contains(f.name))
                .toSet()
          : const FrameStyle().fields,
      logo: logo,
      logoLayout: logo != null && json['logoLayout'] is Map
          ? LogoLayout.fromJson((json['logoLayout'] as Map).cast())
          : null,
      corner: json['corner'] as String? ?? 'bottomRight',
      solid: json['solid'] as int?,
      canvasAspect: CanvasAspect.values.firstWhere(
        (a) => a.name == json['canvasAspect'],
        orElse: () => CanvasAspect.natural,
      ),
      canvasTop: json['canvasTop'] is num
          ? (json['canvasTop'] as num).toDouble().clamp(0, 1)
          : .5,
      markLayout: json['markLayout'] is Map
          ? MarkLayout.fromJson((json['markLayout'] as Map).cast())
          : null,
      edgeAdjust: json['edgeAdjust'] is Map
          ? FrameInsets.fromJson((json['edgeAdjust'] as Map).cast())
          : null,
      textLayers: json['textLayers'] is List
          ? List.unmodifiable([
              for (final layer
                  in (json['textLayers'] as List).whereType<Map>().take(6))
                TextWatermarkLayer.fromJson(layer.cast<String, dynamic>()),
            ])
          : const [],
    );
  }
}

class SavedStyle {
  const SavedStyle(this.name, this.style);
  final String name;
  final FrameStyle style;
  Map<String, Object?> toJson() => {'name': name, 'style': style.toJson()};
  factory SavedStyle.fromJson(Map<String, dynamic> json) => SavedStyle(
    json['name'] as String,
    FrameStyle.fromJson((json['style'] as Map).cast<String, dynamic>()),
  );
}

class SavedLogo {
  const SavedLogo(this.name, this.bytes);
  final String name;
  final Uint8List bytes;

  Map<String, String> toJson() => {'name': name, 'png': base64Encode(bytes)};

  factory SavedLogo.fromJson(Map<String, dynamic> json) {
    final name = (json['name'] as String).trim();
    final png = json['png'] as String;
    if (name.isEmpty || name.length > 40 || png.length > 1400000) {
      throw const FormatException('无效的标识记录');
    }
    final data = base64Decode(png);
    validatePng(data);
    return SavedLogo(name, data);
  }

  static const maxBytes = 1024 * 1024;
  static const maxPixels = 4 * 1024 * 1024;

  static void validatePng(Uint8List data) {
    const header = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
    if (data.length < header.length ||
        data.length > maxBytes ||
        header.indexed.any((pair) => data[pair.$1] != pair.$2)) {
      throw const FormatException('请选择不超过 1 MB 的 PNG 标识');
    }
  }
}

class ExportOptions {
  const ExportOptions({
    required this.directory,
    this.format = OutputFormat.jpeg,
    this.preserve = true,
    this.jpegQuality = 95,
    this.maxLongEdge,
    this.filenameStem,
    this.filenameSuffix,
  });
  final String directory;
  final OutputFormat format;
  final bool preserve;
  final int jpegQuality;
  final int? maxLongEdge;
  final String? filenameStem;
  final String? filenameSuffix;

  ExportOptions withoutMetadata() => ExportOptions(
    directory: directory,
    format: format,
    preserve: false,
    jpegQuality: jpegQuality,
    maxLongEdge: maxLongEdge,
    filenameStem: filenameStem,
    filenameSuffix: filenameSuffix,
  );

  ExportOptions withName(String? name) => ExportOptions(
    directory: directory,
    format: format,
    preserve: preserve,
    jpegQuality: jpegQuality,
    maxLongEdge: maxLongEdge,
    filenameStem: name,
    filenameSuffix: filenameSuffix,
  );
}

class JobProgress {
  const JobProgress({
    required this.total,
    this.done = 0,
    this.current,
    this.cancelRequested = false,
  });
  final int total;
  final int done;
  final String? current;
  final bool cancelRequested;
}

class ExportVariantResult {
  ExportVariantResult(this.label, this.requested);
  final String label;
  final int requested;
  int succeeded = 0;
  int failed = 0;
  int get remaining => requested - succeeded - failed;
}

class ExportReport {
  ExportReport(this.directory, {this.variants = const []});
  final String directory;
  final List<String> files = [];
  final List<ExportVariantResult> variants;
  final Map<String, String> failures = {};
  bool cancelled = false;
}
