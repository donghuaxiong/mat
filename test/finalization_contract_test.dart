// Authored during source-only finalization. Not executed until the user
// explicitly authorizes testing. Stage-2 execution evidence lives in output/verification.
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/export_variant.dart';
import 'package:hx_water_mark/core/collage.dart';
import 'package:hx_water_mark/core/watermark_tokens.dart';

void main() {
  test('catalog IDs stay stable and unique', () {
    expect(FrameTemplate.all.length, 172 + brandWatermarkTemplates.length);
    expect(
      FrameTemplate.all.map((v) => v.id).toSet().length,
      FrameTemplate.all.length,
    );
    for (var id = 1; id <= 172; id++) {
      final key = id.toString().padLeft(2, '0');
      expect(FrameTemplate.byId(key).id, key);
    }
    expect(FrameTemplate.byId('01').name, '白底双列');
    expect(FrameTemplate.byId('172').name, '机背预览同图页');
  });

  test('old schemas preserve defaults and finishing is round-trippable', () {
    final old = FrameStyle.fromJson({'version': 1, 'template': '01'});
    expect(old.recipeOptions.isDefault, isTrue);
    expect(old.recipeOptions.finishing.isDefault, isTrue);
    expect(old.toJson()['version'], 3);
    final fine = RecipeFinishing(
      caption: CaptionRegion.bottom,
      badgeRegion: BadgeRegion.left,
      badgeCount: 2,
      annualY: .72,
      dateLanguage: DateLanguage.chinese,
      verticalCard: true,
      footerStrip: true,
      footerAlign: RecipeAnchor.right,
      footerPosition: .72,
      verticalAnchor: RecipeAnchor.right,
      calendarBackdrop: false,
      calendarMonthName: true,
      roundedSwatches: true,
      annualDisplay: AnnualDisplay.titleFirst,
      badgeAnchor: RecipeAnchor.right,
      badgePosition: .2,
      secondaryFields: const [PhotoField.camera, PhotoField.iso],
      customSplit: true,
      leftText: '{{camera}}',
      rightText: '{{iso}}',
      stripText: '{{filename}}',
      stripAtPhoto: true,
      stripPaper: 0xff850d12,
      stripInk: 0xffeeeeee,
      stripAlign: RecipeAnchor.left,
      calendarPlateOpacity: .3,
      calendarInk: CalendarInk.light,
    );
    final style = old.copyWith(recipeOptions: RecipeOptions(finishing: fine));
    final stored = style.toJson();
    expect(stored['version'], 10);
    expect(
      FrameStyle.fromJson(stored).recipeOptions.finishing.toJson(),
      fine.toJson(),
    );
  });

  test('finishing rejects unsafe enum and numeric values on import', () {
    final f = RecipeFinishing.fromJson({
      'caption': '../external',
      'annualY': double.infinity,
      'badgeCount': -200,
      'badgePosition': double.nan,
      'calendarPlateOpacity': double.infinity,
      'calendarInk': 'not-an-ink',
      'stripPaper': -1,
      'secondaryFields': ['iso', 'iso', '/tmp/field', 'camera'],
    });
    expect(f.caption, CaptionRegion.template);
    expect(f.annualY, .43);
    expect(f.badgeCount, 1);
    expect(f.badgePosition, .85);
    expect(f.calendarPlateOpacity, .82);
    expect(f.calendarInk, CalendarInk.template);
    expect(f.stripPaper, 0xfff5f5f3);
    expect(f.secondaryFields, [PhotoField.iso, PhotoField.camera]);
    expect(RecipeFinishing.fromJson({'annualY': 900}).annualY, .78);
  });

  test('independent captions resolve each photo without leaking a path', () {
    const raw = FrameStyle(
      recipeOptions: RecipeOptions(
        finishing: RecipeFinishing(
          customSplit: true,
          leftText: '{{camera}}',
          rightText: '{{iso}}',
          stripText: '{{filename}} · {{index}}',
        ),
      ),
    );
    const photo = PhotoData(
      path: '/synthetic/portrait.jpg',
      width: 900,
      height: 1200,
      fields: {PhotoField.camera: 'Mat Camera', PhotoField.iso: 'ISO 100'},
    );
    final resolved = resolveWatermarkTokens(
      raw,
      photo,
      3,
    ).recipeOptions.finishing;
    expect(resolved.leftText, 'Mat Camera');
    expect(resolved.rightText, 'ISO 100');
    expect(resolved.stripText, 'portrait · 03');
    expect(raw.recipeOptions.finishing.leftText, '{{camera}}');
  });

  test('nonuniform collage allocations preserve 2–12 photos', () {
    for (var count = 2; count <= 12; count++) {
      for (var bands = 2; bands <= 4; bands++) {
        final split = CollageSplit(
          bandCount: bands,
          leadingCount: 9,
          extraCounts: const [9, 9],
          weights: const [double.nan, -1],
        );
        final allocations = split.allocations(count);
        expect(allocations.reduce((a, b) => a + b), count);
        expect(allocations.every((n) => n > 0), isTrue);
        expect(allocations.length, bands.clamp(2, count));
      }
    }
    expect(CollageLayout.splitGrid.accepts(1), isFalse);
    expect(CollageLayout.splitGrid.accepts(12), isTrue);
    expect(CollageLayout.splitGrid.accepts(13), isFalse);
  });

  test('mirror exchanges margins but never source width or height', () {
    const photo = PhotoData(path: '/synthetic.jpg', width: 900, height: 1200);
    const style = FrameStyle(templateId: '83', signature: 'Mirror');
    final base = FrameGeometry.resolve(photo, style);
    final mirror = FrameGeometry.resolve(
      photo,
      style.copyWith(recipeOptions: const RecipeOptions(mirror: true)),
    );
    expect(mirror.size, base.size);
    expect(mirror.photo.size, base.photo.size);
    expect(mirror.photo.left, base.size.width - base.photo.right);
    expect(mirror.photo.top, base.photo.top);
    expect(base.photo.width, photo.width);
  });

  test('metadata fields and selected parameter order remain independent', () {
    const fields = [
      PhotoField.camera,
      PhotoField.iso,
      PhotoField.lens,
      PhotoField.captureDate,
    ];
    final options = RecipeOptions(
      parameterFields: fields,
      gridMode: ParameterGridMode.rows,
    );
    final loaded = RecipeOptions.fromJson(options.toJson());
    expect(loaded.parameterFields, fields);
    expect(loaded.gridMode, ParameterGridMode.rows);
    expect(loaded.needsSchema9, isTrue);
    final malformed = RecipeOptions.fromJson({
      'parameterFields': ['iso', 'iso', '/tmp/not-a-field', 'camera'],
    });
    expect(malformed.parameterFields.length, 4);
    expect(malformed.parameterFields.toSet().length, 4);
  });

  test('multi-export recipes have distinct suffixes and strict bounds', () {
    expect(ExportVariant.acceptable(ExportVariant.defaults), isTrue);
    expect(
      ExportVariant.acceptable([
        const ExportVariant(suffix: 'Same'),
        const ExportVariant(suffix: 'same'),
      ]),
      isFalse,
    );
    expect(const ExportVariant(suffix: '../outside').valid, isFalse);
    expect(
      const ExportVariant(suffix: 'share', maxLongEdge: 12500).valid,
      isFalse,
    );
  });
}
