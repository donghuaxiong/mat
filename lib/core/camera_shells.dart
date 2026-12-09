part of 'models.dart';

/// Original placement and artwork are bound through BrandCatalog.
/// Form/tone remain a legacy fallback only; bundled assets drive normal output.
enum CameraShellForm { rangefinder, compact, folding, reflex, twinLens }

enum CameraShellTone { graphite, sand, steel, spruce, brass, indigo, wine }

class CameraShellProfile {
  const CameraShellProfile({
    required this.aspect,
    required this.slotLeft,
    required this.slotTop,
    required this.slotWidth,
    required this.slotHeight,
    required this.form,
    required this.tone,
  });

  /// Body aspect (W/H) and screen opening fractions relative to the body.
  final double aspect, slotLeft, slotTop, slotWidth, slotHeight;
  final CameraShellForm form;
  final CameraShellTone tone;

  int get paper => switch (tone) {
    CameraShellTone.graphite => 0xffeae8e2,
    CameraShellTone.sand => 0xfff0e5d2,
    CameraShellTone.steel => 0xffe4e8ec,
    CameraShellTone.spruce => 0xffe3e7dd,
    CameraShellTone.brass => 0xffeee9dc,
    CameraShellTone.indigo => 0xffe1e4ee,
    CameraShellTone.wine => 0xffffeee9,
  };

  int get body => switch (tone) {
    CameraShellTone.graphite => 0xff2d3135,
    CameraShellTone.sand => 0xff6c5747,
    CameraShellTone.steel => 0xff46535d,
    CameraShellTone.spruce => 0xff34473e,
    CameraShellTone.brass => 0xff3f3a33,
    CameraShellTone.indigo => 0xff313e58,
    CameraShellTone.wine => 0xff54333a,
  };

  int get trim => switch (tone) {
    CameraShellTone.graphite => 0xffa8b4b9,
    CameraShellTone.sand => 0xffd9bd97,
    CameraShellTone.steel => 0xffc1d5dd,
    CameraShellTone.spruce => 0xffa4baa3,
    CameraShellTone.brass => 0xffd9b97f,
    CameraShellTone.indigo => 0xff9eaed6,
    CameraShellTone.wine => 0xffcf9a9f,
  };

  int get slotFill => switch (tone) {
    CameraShellTone.graphite => 0xff11151a,
    CameraShellTone.sand => 0xff29201b,
    CameraShellTone.steel => 0xff20272c,
    CameraShellTone.spruce => 0xff151d18,
    CameraShellTone.brass => 0xff1e1a16,
    CameraShellTone.indigo => 0xff111923,
    CameraShellTone.wine => 0xff291b21,
  };

  static CameraShellProfile? byId(String id) {
    final template = FrameTemplate.byId(id);
    return template is CameraShellTemplate ? template.profile : null;
  }
}

class CameraShellTemplate extends FrameTemplate {
  const CameraShellTemplate(String id, String name, this.profile)
    : super(id, name, '相机外框', FrameKind.cameraShell);

  final CameraShellProfile profile;
}

// Numeric source: PhotoBy 2.5.6 camera_frame.json SHA-256 ee020e27adc8fc3e450df58b4ad01631f61fbbcfa9df3e77503db8cab0fde874.
// The source row order is retained. Form and tone are Mat-owned design choices.
const cameraShellTemplates = <CameraShellTemplate>[
  CameraShellTemplate(
    '39',
    'Hasselblad 907X',
    CameraShellProfile(
      aspect: 1.0465949821,
      slotLeft: 0.1267123288,
      slotTop: 0.247311828,
      slotWidth: 0.6883561644,
      slotHeight: 0.541218638,
      form: CameraShellForm.rangefinder,
      tone: CameraShellTone.graphite,
    ),
  ),
  CameraShellTemplate(
    '40',
    'Leica-M11-2',
    CameraShellProfile(
      aspect: 1.7894736842,
      slotLeft: 0.2810457516,
      slotTop: 0.3157894737,
      slotWidth: 0.4346405229,
      slotHeight: 0.5263157895,
      form: CameraShellForm.compact,
      tone: CameraShellTone.sand,
    ),
  ),
  CameraShellTemplate(
    '41',
    'Hasselbad-X2DII',
    CameraShellProfile(
      aspect: 1.3779904306,
      slotLeft: 0.0763888889,
      slotTop: 0.3349282297,
      slotWidth: 0.5277777778,
      slotHeight: 0.5358851675,
      form: CameraShellForm.folding,
      tone: CameraShellTone.steel,
    ),
  ),
  CameraShellTemplate(
    '42',
    'Leica-M10-R',
    CameraShellProfile(
      aspect: 1.7558139535,
      slotLeft: 0.243013245,
      slotTop: 0.304127907,
      slotWidth: 0.4768211921,
      slotHeight: 0.5988372093,
      form: CameraShellForm.reflex,
      tone: CameraShellTone.spruce,
    ),
  ),
  CameraShellTemplate(
    '43',
    'Leica-M11-1',
    CameraShellProfile(
      aspect: 1.7743902439,
      slotLeft: 0.2783505155,
      slotTop: 0.3109756098,
      slotWidth: 0.439862543,
      slotHeight: 0.5304878049,
      form: CameraShellForm.twinLens,
      tone: CameraShellTone.brass,
    ),
  ),
  CameraShellTemplate(
    '44',
    'Leica M10',
    CameraShellProfile(
      aspect: 1.7365269461,
      slotLeft: 0.2448275862,
      slotTop: 0.3173652695,
      slotWidth: 0.4724137931,
      slotHeight: 0.6047904192,
      form: CameraShellForm.rangefinder,
      tone: CameraShellTone.indigo,
    ),
  ),
  CameraShellTemplate(
    '45',
    'Canon R5 Mark II',
    CameraShellProfile(
      aspect: 1.3349056604,
      slotLeft: 0.1236749117,
      slotTop: 0.4528301887,
      slotWidth: 0.5017667845,
      slotHeight: 0.4575471698,
      form: CameraShellForm.compact,
      tone: CameraShellTone.wine,
    ),
  ),
  CameraShellTemplate(
    '46',
    'Fujifilm X100VI',
    CameraShellProfile(
      aspect: 1.7894736842,
      slotLeft: 0.1111111111,
      slotTop: 0.3274853801,
      slotWidth: 0.4803921569,
      slotHeight: 0.5847953216,
      form: CameraShellForm.folding,
      tone: CameraShellTone.sand,
    ),
  ),
  CameraShellTemplate(
    '47',
    'Fujifilm X-M5-1',
    CameraShellProfile(
      aspect: 1.7368421053,
      slotLeft: 0.1616161616,
      slotTop: 0.2397660819,
      slotWidth: 0.5521885522,
      slotHeight: 0.6783625731,
      form: CameraShellForm.reflex,
      tone: CameraShellTone.steel,
    ),
  ),
  CameraShellTemplate(
    '48',
    'Fujifilm X-M5-2',
    CameraShellProfile(
      aspect: 1.7664670659,
      slotLeft: 0.1559322034,
      slotTop: 0.2395209581,
      slotWidth: 0.5559322034,
      slotHeight: 0.6946107784,
      form: CameraShellForm.twinLens,
      tone: CameraShellTone.spruce,
    ),
  ),
  CameraShellTemplate(
    '49',
    'Nikon',
    CameraShellProfile(
      aspect: 1.726744186,
      slotLeft: 0.0909090909,
      slotTop: 0.1627906977,
      slotWidth: 0.5824915825,
      slotHeight: 0.7558139535,
      form: CameraShellForm.rangefinder,
      tone: CameraShellTone.brass,
    ),
  ),
  CameraShellTemplate(
    '50',
    'Nikon-Zf-1',
    CameraShellProfile(
      aspect: 1.4615384615,
      slotLeft: 0.1333333333,
      slotTop: 0.4820512821,
      slotWidth: 0.449122807,
      slotHeight: 0.4461538462,
      form: CameraShellForm.compact,
      tone: CameraShellTone.indigo,
    ),
  ),
  CameraShellTemplate(
    '51',
    'Nikon Zf-2',
    CameraShellProfile(
      aspect: 1.4782608696,
      slotLeft: 0.1339869281,
      slotTop: 0.4830917874,
      slotWidth: 0.4477124183,
      slotHeight: 0.4444444444,
      form: CameraShellForm.folding,
      tone: CameraShellTone.wine,
    ),
  ),
  CameraShellTemplate(
    '52',
    'Nikon Z62',
    CameraShellProfile(
      aspect: 1.3454545455,
      slotLeft: 0.1283783784,
      slotTop: 0.4454545455,
      slotWidth: 0.4864864865,
      slotHeight: 0.4318181818,
      form: CameraShellForm.reflex,
      tone: CameraShellTone.graphite,
    ),
  ),
  CameraShellTemplate(
    '53',
    'GR4 Monochrome',
    CameraShellProfile(
      aspect: 1.755952381,
      slotLeft: 0.0508474576,
      slotTop: 0.1964285714,
      slotWidth: 0.5898305085,
      slotHeight: 0.6607142857,
      form: CameraShellForm.twinLens,
      tone: CameraShellTone.steel,
    ),
  ),
  CameraShellTemplate(
    '54',
    'GR4 HDF',
    CameraShellProfile(
      aspect: 1.748502994,
      slotLeft: 0.051369863,
      slotTop: 0.2035928144,
      slotWidth: 0.5924657534,
      slotHeight: 0.6886227545,
      form: CameraShellForm.rangefinder,
      tone: CameraShellTone.spruce,
    ),
  ),
  CameraShellTemplate(
    '55',
    'Ricoh',
    CameraShellProfile(
      aspect: 1.6982248521,
      slotLeft: 0.06271777,
      slotTop: 0.1952662722,
      slotWidth: 0.6132404181,
      slotHeight: 0.7041420118,
      form: CameraShellForm.compact,
      tone: CameraShellTone.brass,
    ),
  ),
  CameraShellTemplate(
    '56',
    'Sony A1 II',
    CameraShellProfile(
      aspect: 1.4405940594,
      slotLeft: 0.1305841924,
      slotTop: 0.4158415842,
      slotWidth: 0.4879725086,
      slotHeight: 0.4702970297,
      form: CameraShellForm.folding,
      tone: CameraShellTone.indigo,
    ),
  ),
  CameraShellTemplate(
    '57',
    'Sony A7V',
    CameraShellProfile(
      aspect: 1.4433962264,
      slotLeft: 0.1339869281,
      slotTop: 0.4103773585,
      slotWidth: 0.4869281046,
      slotHeight: 0.4764150943,
      form: CameraShellForm.reflex,
      tone: CameraShellTone.wine,
    ),
  ),
  CameraShellTemplate(
    '58',
    'Sony RX1RM3',
    CameraShellProfile(
      aspect: 1.6271186441,
      slotLeft: 0.0798611111,
      slotTop: 0.2655367232,
      slotWidth: 0.5520833333,
      slotHeight: 0.6779661017,
      form: CameraShellForm.twinLens,
      tone: CameraShellTone.graphite,
    ),
  ),
  CameraShellTemplate(
    '59',
    'Sony',
    CameraShellProfile(
      aspect: 1.3256880734,
      slotLeft: 0.1003460208,
      slotTop: 0.4357798165,
      slotWidth: 0.4775086505,
      slotHeight: 0.4770642202,
      form: CameraShellForm.rangefinder,
      tone: CameraShellTone.sand,
    ),
  ),
  CameraShellTemplate(
    '60',
    'Sony RX',
    CameraShellProfile(
      aspect: 1.6900584795,
      slotLeft: 0.0795847751,
      slotTop: 0.1052631579,
      slotWidth: 0.6435986159,
      slotHeight: 0.8011695906,
      form: CameraShellForm.compact,
      tone: CameraShellTone.spruce,
    ),
  ),
  CameraShellTemplate(
    '61',
    'Sony A7C2',
    CameraShellProfile(
      aspect: 1.6936416185,
      slotLeft: 0.1399317406,
      slotTop: 0.3410404624,
      slotWidth: 0.5187713311,
      slotHeight: 0.5953757225,
      form: CameraShellForm.folding,
      tone: CameraShellTone.brass,
    ),
  ),
  CameraShellTemplate(
    '62',
    'PowerShot G9',
    CameraShellProfile(
      aspect: 1.5675675676,
      slotLeft: 0.075862069,
      slotTop: 0.2054054054,
      slotWidth: 0.6655172414,
      slotHeight: 0.6918918919,
      form: CameraShellForm.reflex,
      tone: CameraShellTone.indigo,
    ),
  ),
  CameraShellTemplate(
    '63',
    'Lumix S5M2',
    CameraShellProfile(
      aspect: 1.287037037,
      slotLeft: 0.1330935252,
      slotTop: 0.5277777778,
      slotWidth: 0.4892086331,
      slotHeight: 0.4259259259,
      form: CameraShellForm.twinLens,
      tone: CameraShellTone.wine,
    ),
  ),
  CameraShellTemplate(
    '64',
    'Lumix S9',
    CameraShellProfile(
      aspect: 1.6393442623,
      slotLeft: 0.1433333333,
      slotTop: 0.3387978142,
      slotWidth: 0.53,
      slotHeight: 0.5846994536,
      form: CameraShellForm.rangefinder,
      tone: CameraShellTone.graphite,
    ),
  ),
  CameraShellTemplate(
    '65',
    'Sigma BF',
    CameraShellProfile(
      aspect: 1.7857142857,
      slotLeft: 0.0533333333,
      slotTop: 0.0892857143,
      slotWidth: 0.5266666667,
      slotHeight: 0.630952381,
      form: CameraShellForm.compact,
      tone: CameraShellTone.sand,
    ),
  ),
  CameraShellTemplate(
    '66',
    'Sigam BF',
    CameraShellProfile(
      aspect: 1.7790697674,
      slotLeft: 0.0522875817,
      slotTop: 0.0872093023,
      slotWidth: 0.5261437908,
      slotHeight: 0.6569767442,
      form: CameraShellForm.folding,
      tone: CameraShellTone.steel,
    ),
  ),
  CameraShellTemplate(
    '67',
    'Sigma fp',
    CameraShellProfile(
      aspect: 1.7777777778,
      slotLeft: 0.1019736842,
      slotTop: 0.0935672515,
      slotWidth: 0.5723684211,
      slotHeight: 0.6842105263,
      form: CameraShellForm.reflex,
      tone: CameraShellTone.brass,
    ),
  ),
  CameraShellTemplate(
    '68',
    'CAMERA 1',
    CameraShellProfile(
      aspect: 1.6686046512,
      slotLeft: 0.0871080139,
      slotTop: 0.1162790698,
      slotWidth: 0.6620209059,
      slotHeight: 0.8372093023,
      form: CameraShellForm.twinLens,
      tone: CameraShellTone.indigo,
    ),
  ),
  CameraShellTemplate(
    '69',
    'GAMERA 2',
    CameraShellProfile(
      aspect: 1.8058823529,
      slotLeft: 0.1270358306,
      slotTop: 0.3176470588,
      slotWidth: 0.4918566775,
      slotHeight: 0.6058823529,
      form: CameraShellForm.rangefinder,
      tone: CameraShellTone.wine,
    ),
  ),
  CameraShellTemplate(
    '70',
    'CAMERA 6',
    CameraShellProfile(
      aspect: 1.6263736264,
      slotLeft: 0.0675675676,
      slotTop: 0.2527472527,
      slotWidth: 0.6081081081,
      slotHeight: 0.6648351648,
      form: CameraShellForm.compact,
      tone: CameraShellTone.graphite,
    ),
  ),
  CameraShellTemplate(
    '71',
    'GAMERA 10',
    CameraShellProfile(
      aspect: 1.6666666667,
      slotLeft: 0.1066666667,
      slotTop: 0.1777777778,
      slotWidth: 0.6533333333,
      slotHeight: 0.7388888889,
      form: CameraShellForm.folding,
      tone: CameraShellTone.sand,
    ),
  ),
];
