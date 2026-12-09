import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/workspace.dart';
import 'package:hx_water_mark/main.dart';
import 'package:hx_water_mark/ui/glass.dart';
import 'package:hx_water_mark/ui/desk_theme.dart';
import 'package:hx_water_mark/ui/inspector.dart';

import 'widget_test.dart' show TestPhotos;

Finder keyedPrefix(String prefix) => find.byWidgetPredicate(
  (widget) =>
      widget.key is ValueKey<String> &&
      (widget.key! as ValueKey<String>).value.startsWith(prefix),
);

void main() {
  testWidgets('Brand logo modes work without a photo in both narrow themes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(980, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final work = Workspace(TestPhotos());
    final brand = BrandCatalog.brands.firstWhere((b) => b.logoIds.isNotEmpty);
    final logo = BrandCatalog.logoById(brand.logoIds.first)!;
    for (final dark in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: DeskColors(dark).theme,
          home: Scaffold(
            body: Align(
              alignment: Alignment.centerRight,
              child: AnimatedBuilder(
                animation: work,
                builder: (context, child) => Inspector(work: work, width: 204),
              ),
            ),
          ),
        ),
      );
      for (final (mode, style) in <(String, FrameStyle)>[
        ('template', const FrameStyle(autoBrandLogo: false)),
        ('auto', const FrameStyle(autoBrandLogo: true)),
        ('fixed', FrameStyle(brandLogoId: logo.id, autoBrandLogo: false)),
        ('none', const FrameStyle(brandLogoId: 'none', autoBrandLogo: false)),
      ]) {
        work.setStyle(style);
        await tester.pumpAndSettle();
        final field = find.byKey(ValueKey('brand-logo-mode-$mode'));
        expect(field, findsOneWidget);
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$dark / $mode');
        if (mode == 'fixed') {
          expect(keyedPrefix('brand-logo-family-'), findsOneWidget);
          expect(keyedPrefix('brand-logo-variant-'), findsOneWidget);
        } else {
          expect(keyedPrefix('brand-logo-family-'), findsNothing);
        }
      }
      final modeField = find.byKey(const ValueKey('brand-logo-mode-none'));
      await tester.ensureVisible(modeField);
      await tester.tap(modeField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('手动指定品牌标识').last);
      await tester.pumpAndSettle();
      expect(BrandCatalog.logoById(work.style.brandLogoId), isNotNull);
      expect(work.style.autoBrandLogo, isFalse);
      final finalBrand = BrandCatalog.brands.lastWhere(
        (b) => b.logoIds.isNotEmpty,
      );
      final familyField = keyedPrefix('brand-logo-family-');
      await tester.ensureVisible(familyField);
      await tester.tap(familyField);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(finalBrand.name),
        260,
        scrollable: find.byType(Scrollable).last,
        maxScrolls: 30,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(finalBrand.name).last);
      await tester.pumpAndSettle();
      expect(
        BrandCatalog.logoById(work.style.brandLogoId)?.brandId,
        finalBrand.id,
      );
      final variant = BrandCatalog.logoById(finalBrand.logoIds.last)!;
      final variantField = keyedPrefix('brand-logo-variant-');
      await tester.ensureVisible(variantField);
      await tester.tap(variantField);
      await tester.pumpAndSettle();
      final variantItem = find.text(variant.name).last;
      await tester.ensureVisible(variantItem);
      await tester.pumpAndSettle();
      await tester.tap(variantItem);
      await tester.pumpAndSettle();
      expect(work.style.brandLogoId, variant.id);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
    work.dispose();
  });

  testWidgets(
    'Brand filter intersects searches, recent templates and favorites',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(980, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final work = Workspace(TestPhotos());
      work.setView(WorkspaceView.templates);
      await tester.pumpWidget(LuokuanApp(work: work, systemIntegration: false));
      await tester.pumpAndSettle();
      final template = FrameTemplate.all.firstWhere((t) => t.brandId != null);
      final brand = BrandCatalog.brandById(template.brandId)!;
      final original = work.style;
      final filter = keyedPrefix('template-brand-filter-');
      expect(filter, findsOneWidget);
      tester.widget<GlassDropdown<String>>(filter).onChanged!(
        brand.id,
      );
      await tester.pumpAndSettle();
      expect(work.style, same(original));
      final brandTemplates = FrameTemplate.all.where(
        (t) => t.associatedBrandIds.contains(brand.id),
      );
      expect(find.text('匹配 ${brandTemplates.length} 款'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('template-search')),
        'NO-MATCH-BRAND-TEST',
      );
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的模板，试试其他品牌或分类'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('template-search')), '');
      work.toggleFavorite(template.id);
      await tester.tap(find.text('收藏').first);
      await tester.pumpAndSettle();
      expect(find.text('匹配 1 款'), findsOneWidget);
      await tester.tap(find.text('最近').first);
      await tester.pumpAndSettle();
      expect(find.text('匹配 0 款'), findsOneWidget);
      work.useTemplate(template.id);
      await tester.pumpAndSettle();
      expect(find.text('匹配 1 款'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      work.dispose();
    },
  );
}
