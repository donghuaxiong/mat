part of 'models.dart';

enum CaptionRegion {
  template('跟随模板'),
  top('上方'),
  bottom('下方'),
  left('左栏'),
  right('右栏');

  const CaptionRegion(this.label);
  final String label;
}

enum BadgeRegion {
  template('模板默认'),
  top('上方'),
  bottom('下方'),
  left('左栏'),
  right('右栏');

  const BadgeRegion(this.label);
  final String label;
}

enum AnnualDisplay {
  template('模板默认'),
  numberOnly('仅年份数字'),
  titleFirst('标题主导');

  const AnnualDisplay(this.label);
  final String label;
}

enum DateLanguage {
  template('模板默认'),
  chinese('中文'),
  english('English');

  const DateLanguage(this.label);
  final String label;
}

enum CalendarInk {
  template('跟随模板'),
  light('白字'),
  dark('黑字');

  const CalendarInk(this.label);
  final String label;
}

/// Common source-level controls for previously merged variants. They never
/// change metadata or the main photo rectangle.
class RecipeFinishing {
  const RecipeFinishing({
    this.caption = CaptionRegion.template,
    this.badgeRegion = BadgeRegion.template,
    this.badgeCount = 1,
    this.annualY = .43,
    this.dateLanguage = DateLanguage.template,
    this.verticalCard = false,
    this.footerStrip = false,
    this.footerAlign,
    this.footerPosition,
    this.verticalAnchor,
    this.calendarBackdrop = true,
    this.calendarMonthName = false,
    this.roundedSwatches = false,
    this.annualDisplay = AnnualDisplay.template,
    this.badgeAnchor = RecipeAnchor.center,
    this.badgePosition = .85,
    this.secondaryFields = const [],
    this.customSplit = false,
    this.leftText = '',
    this.rightText = '',
    this.stripText = '',
    this.stripAtPhoto = false,
    this.stripPaper = 0xfff5f5f3,
    this.stripInk = 0xff17181b,
    this.stripAlign = RecipeAnchor.center,
    this.calendarPlateOpacity = .82,
    this.calendarInk = CalendarInk.template,
  });
  final CalendarInk calendarInk;
  final int stripPaper, stripInk;
  final RecipeAnchor stripAlign;
  final double calendarPlateOpacity;
  final AnnualDisplay annualDisplay;
  final RecipeAnchor badgeAnchor;
  final double badgePosition;
  final List<PhotoField> secondaryFields;
  final bool customSplit, stripAtPhoto;
  final String leftText, rightText, stripText;
  final CaptionRegion caption;
  final BadgeRegion badgeRegion;
  final int badgeCount;
  final double annualY;
  final DateLanguage dateLanguage;
  final bool verticalCard, footerStrip;
  final RecipeAnchor? footerAlign, verticalAnchor;
  final double? footerPosition;
  final bool calendarBackdrop, calendarMonthName, roundedSwatches;
  bool get isDefault =>
      caption == CaptionRegion.template &&
      badgeRegion == BadgeRegion.template &&
      badgeCount == 1 &&
      annualY == .43 &&
      dateLanguage == DateLanguage.template &&
      !verticalCard &&
      !footerStrip &&
      footerAlign == null &&
      footerPosition == null &&
      verticalAnchor == null &&
      calendarBackdrop &&
      !calendarMonthName &&
      !roundedSwatches &&
      annualDisplay == AnnualDisplay.template &&
      badgeAnchor == RecipeAnchor.center &&
      badgePosition == .85 &&
      secondaryFields.isEmpty &&
      !customSplit &&
      leftText.isEmpty &&
      rightText.isEmpty &&
      stripText.isEmpty &&
      !stripAtPhoto &&
      stripPaper == 0xfff5f5f3 &&
      stripInk == 0xff17181b &&
      stripAlign == RecipeAnchor.center &&
      calendarPlateOpacity == .82 &&
      calendarInk == CalendarInk.template;

  RecipeFinishing copyWith({
    CaptionRegion? caption,
    BadgeRegion? badgeRegion,
    int? badgeCount,
    double? annualY,
    DateLanguage? dateLanguage,
    bool? verticalCard,
    bool? footerStrip,
    RecipeAnchor? footerAlign,
    bool clearFooterAlign = false,
    double? footerPosition,
    bool clearFooterPosition = false,
    RecipeAnchor? verticalAnchor,
    bool clearVerticalAnchor = false,
    bool? calendarBackdrop,
    bool? calendarMonthName,
    bool? roundedSwatches,
    AnnualDisplay? annualDisplay,
    RecipeAnchor? badgeAnchor,
    double? badgePosition,
    List<PhotoField>? secondaryFields,
    bool? customSplit,
    String? leftText,
    String? rightText,
    String? stripText,
    bool? stripAtPhoto,
    int? stripPaper,
    int? stripInk,
    RecipeAnchor? stripAlign,
    double? calendarPlateOpacity,
    CalendarInk? calendarInk,
  }) => RecipeFinishing(
    caption: caption ?? this.caption,
    badgeRegion: badgeRegion ?? this.badgeRegion,
    badgeCount: badgeCount ?? this.badgeCount,
    annualY: annualY ?? this.annualY,
    dateLanguage: dateLanguage ?? this.dateLanguage,
    verticalCard: verticalCard ?? this.verticalCard,
    footerStrip: footerStrip ?? this.footerStrip,
    footerAlign: clearFooterAlign ? null : footerAlign ?? this.footerAlign,
    footerPosition: clearFooterPosition
        ? null
        : footerPosition ?? this.footerPosition,
    verticalAnchor: clearVerticalAnchor
        ? null
        : verticalAnchor ?? this.verticalAnchor,
    calendarBackdrop: calendarBackdrop ?? this.calendarBackdrop,
    calendarMonthName: calendarMonthName ?? this.calendarMonthName,
    roundedSwatches: roundedSwatches ?? this.roundedSwatches,
    annualDisplay: annualDisplay ?? this.annualDisplay,
    badgeAnchor: badgeAnchor ?? this.badgeAnchor,
    badgePosition: badgePosition ?? this.badgePosition,
    secondaryFields: secondaryFields == null
        ? this.secondaryFields
        : List.unmodifiable(secondaryFields.take(4)),
    customSplit: customSplit ?? this.customSplit,
    leftText: leftText ?? this.leftText,
    rightText: rightText ?? this.rightText,
    stripText: stripText ?? this.stripText,
    stripAtPhoto: stripAtPhoto ?? this.stripAtPhoto,
    stripPaper: stripPaper ?? this.stripPaper,
    stripInk: stripInk ?? this.stripInk,
    stripAlign: stripAlign ?? this.stripAlign,
    calendarPlateOpacity: calendarPlateOpacity ?? this.calendarPlateOpacity,
    calendarInk: calendarInk ?? this.calendarInk,
  );
  Map<String, Object?> toJson() => {
    'caption': caption.name,
    'badgeRegion': badgeRegion.name,
    'badgeCount': badgeCount,
    'annualY': annualY,
    'dateLanguage': dateLanguage.name,
    'verticalCard': verticalCard,
    'footerStrip': footerStrip,
    if (footerAlign != null) 'footerAlign': footerAlign!.name,
    if (footerPosition != null) 'footerPosition': footerPosition,
    if (verticalAnchor != null) 'verticalAnchor': verticalAnchor!.name,
    'calendarBackdrop': calendarBackdrop,
    'calendarMonthName': calendarMonthName,
    'roundedSwatches': roundedSwatches,
    'annualDisplay': annualDisplay.name,
    'badgeAnchor': badgeAnchor.name,
    'badgePosition': badgePosition,
    'secondaryFields': secondaryFields.map((f) => f.name).toList(),
    'customSplit': customSplit,
    'leftText': leftText,
    'rightText': rightText,
    'stripText': stripText,
    'stripAtPhoto': stripAtPhoto,
    'stripPaper': stripPaper,
    'stripInk': stripInk,
    'stripAlign': stripAlign.name,
    'calendarPlateOpacity': calendarPlateOpacity,
    'calendarInk': calendarInk.name,
  };
  factory RecipeFinishing.fromJson(Map<String, dynamic> json) {
    final y = json['annualY'];
    final badgeY = json['badgePosition'];
    final plateAlpha = json['calendarPlateOpacity'];
    final footerY = json['footerPosition'];
    int color(String key, int fallback) {
      final value = json[key];
      return value is int && value >= 0 && value <= 0xffffffff
          ? value
          : fallback;
    }

    String text(String key) {
      final s = json[key] is String ? json[key] as String : '';
      return s.length > 260 ? s.substring(0, 260) : s;
    }

    final secondary = <PhotoField>[];
    if (json['secondaryFields'] case final List fields) {
      for (final name in fields.take(16)) {
        for (final f in PhotoField.values) {
          if (f.name == name &&
              !secondary.contains(f) &&
              secondary.length < 4) {
            secondary.add(f);
          }
        }
      }
    }
    RecipeAnchor? anchor(Object? value) {
      for (final a in RecipeAnchor.values) {
        if (a.name == value) return a;
      }
      return null;
    }

    return RecipeFinishing(
      caption: CaptionRegion.values.firstWhere(
        (v) => v.name == json['caption'],
        orElse: () => CaptionRegion.template,
      ),
      badgeRegion: BadgeRegion.values.firstWhere(
        (v) => v.name == json['badgeRegion'],
        orElse: () => BadgeRegion.template,
      ),
      dateLanguage: DateLanguage.values.firstWhere(
        (v) => v.name == json['dateLanguage'],
        orElse: () => DateLanguage.template,
      ),
      badgeCount: json['badgeCount'] == 2 ? 2 : 1,
      annualY: y is num && y.isFinite ? y.toDouble().clamp(.12, .78) : .43,
      verticalCard: json['verticalCard'] == true,
      footerStrip: json['footerStrip'] == true,
      footerAlign: anchor(json['footerAlign']),
      footerPosition: footerY is num && footerY.isFinite
          ? footerY.toDouble().clamp(0, 1)
          : null,
      verticalAnchor: anchor(json['verticalAnchor']),
      calendarBackdrop: json['calendarBackdrop'] != false,
      calendarMonthName: json['calendarMonthName'] == true,
      roundedSwatches: json['roundedSwatches'] == true,
      annualDisplay: AnnualDisplay.values.firstWhere(
        (v) => v.name == json['annualDisplay'],
        orElse: () => AnnualDisplay.template,
      ),
      badgeAnchor: anchor(json['badgeAnchor']) ?? RecipeAnchor.center,
      badgePosition: badgeY is num && badgeY.isFinite
          ? badgeY.toDouble().clamp(0, 1)
          : .85,
      secondaryFields: List.unmodifiable(secondary),
      customSplit: json['customSplit'] == true,
      leftText: text('leftText'),
      rightText: text('rightText'),
      stripText: text('stripText'),
      stripAtPhoto: json['stripAtPhoto'] == true,
      stripPaper: color('stripPaper', 0xfff5f5f3),
      stripInk: color('stripInk', 0xff17181b),
      stripAlign: anchor(json['stripAlign']) ?? RecipeAnchor.center,
      calendarPlateOpacity: plateAlpha is num && plateAlpha.isFinite
          ? plateAlpha.toDouble().clamp(0, 1)
          : .82,
      calendarInk: CalendarInk.values.firstWhere(
        (v) => v.name == json['calendarInk'],
        orElse: () => CalendarInk.template,
      ),
    );
  }
}
