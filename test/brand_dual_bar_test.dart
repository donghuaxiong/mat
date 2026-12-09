import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:hx_water_mark/core/workspace.dart';
import 'package:hx_water_mark/ui/inspector.dart';
import 'package:hx_water_mark/ui/desk_theme.dart';
import 'widget_test.dart' show TestPhotos;
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/brand_assets.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';

void main() {
  testWidgets(
    'Dual Logo inspector toggles second independently in narrow light/dark UI',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(980, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final w = Workspace(TestPhotos());
      for (final dark in [false, true]) {
        w.setStyle(const FrameStyle(templateId: '238', brandLogoId: 'dji'));
        await tester.pumpWidget(
          MaterialApp(
            theme: DeskColors(dark).theme,
            home: Scaffold(
              body: Align(
                alignment: Alignment.centerRight,
                child: AnimatedBuilder(
                  animation: w,
                  builder: (context, _) => Inspector(work: w, width: 204),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final drop = find.byKey(const ValueKey('secondary-brand-logo-null'));
        await tester.ensureVisible(drop);
        await tester.pumpAndSettle();
        await tester.tap(drop);
        await tester.pumpAndSettle();
        await tester.tap(find.text('隐藏第二标识').last);
        await tester.pumpAndSettle();
        expect(w.style.secondaryBrandLogoId, 'none');
        expect(w.style.brandLogoId, 'dji');
        expect(tester.takeException(), isNull);
        final reset = find.byKey(const ValueKey('secondary-brand-logo-none'));
        await tester.ensureVisible(reset);
        await tester.tap(reset);
        await tester.pumpAndSettle();
        await tester.tap(find.text('跟随模板：哈苏').last);
        await tester.pumpAndSettle();
        expect(w.style.secondaryBrandLogoId, isNull);
        expect(w.style.brandLogoId, 'dji');
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
      w.dispose();
    },
  );
  test(
    'Runtime68 dual bar has measured geometry and two independent marks',
    () {
      const p = PhotoData(path: '/synthetic', width: 1410, height: 940);
      const base = FrameStyle(templateId: '238');
      final t = base.template as BrandWatermarkTemplate;
      expect(t.referenceCover, '68-1');
      expect(t.associatedBrandIds, containsAll(['dji', 'hasselblad']));
      final g = FrameGeometry.resolve(p, base);
      expect(g.size.width, 1466);
      expect(g.size.height, 1130);
      expect(g.photo.left, 28);
      expect(g.photo.top, 28);
      expect(
        BrandAssets.logoFor(p, base),
        isNull,
        reason: 'Default observed original export has no primary DJI',
      );
      expect(BrandAssets.secondaryLogoFor(base)?.id, 'hasselblad-2');
      final hiddenFirst = base.copyWith(brandLogoId: 'none');
      expect(BrandAssets.secondaryLogoFor(hiddenFirst)?.id, 'hasselblad-2');
      expect(
        BrandAssets.pathsFor(p, hiddenFirst),
        contains('assets/brands/logos/hasselblad-2.png'),
      );
      final hiddenSecond = base.copyWith(
        secondaryBrandLogoId: 'none',
        brandLogoId: 'dji',
      );
      expect(BrandAssets.logoFor(p, hiddenSecond)?.id, 'dji');
      expect(BrandAssets.secondaryLogoFor(hiddenSecond), isNull);
      expect(
        BrandAssets.pathsFor(p, hiddenSecond),
        isNot(contains('assets/brands/logos/hasselblad-2.png')),
      );
      expect(BrandAssets.pathsFor(p, base.copyWith(watermark: false)), isEmpty);
    },
  );
  test(
    'Dual Logo schema12 validates IDs, preserves overrides and reads old styles',
    () {
      const base = FrameStyle(templateId: '238', secondaryBrandLogoId: 'leica');
      final restored = FrameStyle.fromJson(base.toJson());
      expect(restored.toJson()['version'], 12);
      expect(restored.secondaryBrandLogoId, 'leica');
      expect(
        restored.copyWith(signature: 'MINI4').secondaryBrandLogoId,
        'leica',
      );
      expect(
        restored.copyWith(clearSecondaryBrandLogo: true).secondaryBrandLogoId,
        isNull,
      );
      for (final bad in ['/tmp/untrusted.png', 'https://host/a.png', 22, {}]) {
        expect(
          FrameStyle.fromJson({
            'template': '238',
            'secondaryBrandLogoId': bad,
          }).secondaryBrandLogoId,
          isNull,
        );
      }
      expect(
        FrameStyle.fromJson({
          'template': '173',
          'version': 11,
        }).secondaryBrandLogoId,
        isNull,
      );
      expect(const FrameStyle(templateId: '173').toJson()['version'], 11);
    },
  );
}
