import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/brand_assets.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/workspace.dart';
import 'package:hx_water_mark/ui/desk_theme.dart';
import 'package:hx_water_mark/ui/inspector.dart';

import 'widget_test.dart' show TestPhotos;

const autumn = FrameStyle(templateId: '248');
const leaf = FrameStyle(templateId: '247');

Future<ui.Image> solid(int w, int h, int argb) async {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawColor(Color(argb), BlendMode.src);
  final pic = rec.endRecording();
  try {
    return await pic.toImage(w, h);
  } finally {
    pic.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Both autumn covers share a layout, decoration setting is preset-safe',
    () {
      final t = autumn.template as BrandWatermarkTemplate;
      expect(t.referenceCover, '79-1');
      expect(t.referenceAliases, ['80-1']);
      expect(t.associatedBrandIds, contains('sony'));
      expect(autumn.toJson()['version'], 11);
      for (final icon in [
        FestiveIcon.moonCake,
        FestiveIcon.fullMoon,
        FestiveIcon.none,
      ]) {
        final style = autumn.copyWith(festiveIcon: icon);
        expect(style.toJson()['version'], 14);
        expect(FrameStyle.fromJson(style.toJson()).festiveIcon, icon);
      }
      expect(
        FrameStyle.fromJson({
          ...autumn.toJson(),
          'festiveIcon': '/private/path.png',
        }).festiveIcon,
        FestiveIcon.template,
      );
      const p = PhotoData(path: '/p', width: 684, height: 1008);
      final cold = BrandAssets.pathsFor(
        p,
        autumn.copyWith(festiveIcon: FestiveIcon.fullMoon),
      );
      expect(cold, [BrandAssets.fullMoon]);
      expect(BrandAssets.pathsFor(p, autumn.copyWith(border: false)), isEmpty);
      expect(
        BrandAssets.pathsFor(p, autumn.copyWith(festiveIcon: FestiveIcon.none)),
        isEmpty,
      );
      expect(BrandAssets.pathsFor(p, leaf.copyWith(watermark: false)), [
        BrandAssets.leafPaper,
      ]);
      expect(BrandAssets.pathsFor(p, leaf.copyWith(solid: 0xffffffff)), [
        BrandAssets.dragonBoat,
      ]);
    },
  );

  test(
    'Photo aperture matches references; green paper is independent of the photograph and boat',
    () async {
      const photo = PhotoData(path: '/photo', width: 596, height: 872);
      final p = FrameGeometry.resolve(photo, leaf);
      expect(p.size, const Size(684, 980));
      expect(p.photo, const Rect.fromLTWH(44, 36, 596, 872));
      final img = await solid(596, 872, 0xff254d76);
      final result = await const FrameRenderer().render(
        image: img,
        photo: photo,
        style: leaf,
      );
      final off = await const FrameRenderer().render(
        image: img,
        photo: photo,
        style: leaf.copyWith(watermark: false),
      );
      try {
        final data = (await result.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final hidden = (await off.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        int px(int x, int y) => data.getUint32((y * result.width + x) * 4);
        expect(px(300, 350), 0x254d76ff);
        final corner = px(5, 5);
        expect((corner >> 16) & 255, greaterThan(corner >> 24));
        final offCorner = hidden.getUint32((5 * off.width + 5) * 4);
        expect((offCorner >> 16) & 255, greaterThan(offCorner >> 24));
        var ink = 0;
        for (var y = 934; y < 957; y++) {
          for (var x = 359; x < 478; x++) {
            final color = px(x, y);
            if (color >> 24 > 230 && ((color >> 16) & 255) > 170) ink++;
          }
        }
        expect(
          ink,
          greaterThan(180),
          reason: 'gold mask is a separate drawn layer',
        );
      } finally {
        img.dispose();
        result.dispose();
        off.dispose();
      }
    },
  );

  test(
    'Switching cake, moon and hidden only changes the rendered footer',
    () async {
      const p = PhotoData(
        path: '/wide',
        width: 684,
        height: 1008,
        fields: {
          PhotoField.camera: 'ILCE-7M3',
          PhotoField.focal: '28 mm',
          PhotoField.shutter: '1/100 s',
        },
      );
      final img = await solid(684, 1008, 0xff305070);
      final canvas = FrameGeometry.resolve(p, autumn);
      expect(canvas.size, const Size(684, 1092));
      final renders = <ui.Image>[];
      try {
        for (final icon in [
          FestiveIcon.moonCake,
          FestiveIcon.fullMoon,
          FestiveIcon.none,
        ]) {
          renders.add(
            await const FrameRenderer().render(
              image: img,
              photo: p,
              style: autumn.copyWith(festiveIcon: icon),
            ),
          );
        }
        final rasters = await Future.wait(
          renders.map((i) => i.toByteData(format: ui.ImageByteFormat.rawRgba)),
        );
        int px(int i, int x, int y) => rasters[i]!.getUint32((y * 684 + x) * 4);
        int count(int i, bool Function(int) matches) {
          var result = 0;
          for (var y = 1030; y < 1070; y++) {
            for (var x = 372; x < 420; x++) {
              if (matches(px(i, x, y))) result++;
            }
          }
          return result;
        }

        for (var i = 0; i < 3; i++) {
          expect(px(i, 392, 104), 0x305070ff);
        }
        expect(
          count(0, (v) => (v >> 16 & 255) - (v >> 8 & 255) > 40),
          greaterThan(100),
        );
        expect(
          count(
            1,
            (v) => (v >> 24) < 190 && ((v >> 24) - (v >> 16 & 255)).abs() < 15,
          ),
          greaterThan(400),
        );
        for (var i = 0; i < 3; i++) {
          final source = rasters[i]!.buffer.asUint32List(0, 684 * 1008);
          expect(source.every((value) => value == source.first), isTrue);
        }
        expect(count(2, (v) => v != 0xffffffff), 0);
      } finally {
        for (final i in renders) {
          i.dispose();
        }
        img.dispose();
      }
    },
  );

  testWidgets('Inspector switches the icon in a narrow dark workspace', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(980, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final w = Workspace(TestPhotos())..setStyle(autumn);
    await tester.pumpWidget(
      MaterialApp(
        theme: DeskColors(true).theme,
        home: Scaffold(
          body: Align(
            alignment: Alignment.centerRight,
            child: AnimatedBuilder(
              animation: w,
              builder: (_, _) => Inspector(work: w, width: 204),
            ),
          ),
        ),
      ),
    );
    final picker = find.byKey(const ValueKey('festive-icon-template'));
    await tester.ensureVisible(picker);
    await tester.pumpAndSettle();
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('月亮').last);
    await tester.pumpAndSettle();
    expect(w.style.festiveIcon, FestiveIcon.fullMoon);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    w.dispose();
  });
}
