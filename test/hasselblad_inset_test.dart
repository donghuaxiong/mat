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

const style = FrameStyle(templateId: '229');
const source = PhotoData(
  path: '/synthetic.png',
  width: 1328,
  height: 888,
  fields: {
    PhotoField.focal: '28 mm',
    PhotoField.aperture: 'ƒ/2.8',
    PhotoField.shutter: '1/125 s',
    PhotoField.iso: 'ISO 100',
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'One template, measured shared aperture and backwards compatible preset settings',
    () {
      final t = style.template as BrandWatermarkTemplate;
      expect(t.referenceCover, '102-1');
      expect(t.referenceAliases, ['100-1']);
      final g = FrameGeometry.resolve(source, style);
      final v = FrameGeometry.resolve(
        source,
        style.copyWith(insetExposure: true),
      );
      expect(g.size, const Size(1368, 928));
      expect(g.photo, const Rect.fromLTWH(20, 20, 1328, 888));
      expect(v.size, g.size);
      expect(v.photo, g.photo);
      expect(style.toJson()['version'], 11);
      expect(FrameStyle.fromJson(style.toJson()).insetExposure, isFalse);
      final enabled = style.copyWith(insetExposure: true);
      expect(enabled.toJson()['version'], 15);
      expect(FrameStyle.fromJson(enabled.toJson()).insetExposure, isTrue);
      expect(
        FrameStyle.fromJson({
          ...enabled.toJson(),
          'insetExposure': 'true',
        }).insetExposure,
        isFalse,
      );
      expect(BrandAssets.pathsFor(source, enabled), [
        'assets/brands/logos/hasselblad.png',
      ]);
    },
  );

  test(
    'Inset wordmark moves up and independent exposure text obeys the EXIF field switches',
    () async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xff213450), BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(source.width, source.height);
      picture.dispose();
      final frames = <ui.Image>[];
      final on = style.copyWith(insetExposure: true);
      try {
        for (final st in [
          style,
          on,
          on.copyWith(fields: {}),
          on.copyWith(brandLogoId: 'none'),
          on.copyWith(fields: {PhotoField.aperture}),
          on.copyWith(watermark: false),
        ]) {
          frames.add(
            await const FrameRenderer().render(
              image: image,
              photo: source,
              style: st,
            ),
          );
        }
        final data = await Future.wait(
          frames.map(
            (out) => out.toByteData(format: ui.ImageByteFormat.rawRgba),
          ),
        );
        int px(int i, int x, int y) => data[i]!.getUint32((y * 1368 + x) * 4);
        int light(int i, int l, int t, int r, int b) {
          var n = 0;
          for (var y = t; y < b; y++) {
            for (var x = l; x < r; x++) {
              final v = px(i, x, y);
              if ((v >> 24) > 145 && ((v >> 16) & 255) > 145) n++;
            }
          }
          return n;
        }

        for (var i = 0; i < 6; i++) {
          expect(px(i, 600, 500), 0x213450ff);
          expect(px(i, 3, 3), 0xffffffff);
        }
        expect(light(0, 550, 746, 825, 814), 0);
        expect(light(0, 550, 822, 825, 886), greaterThan(100));
        expect(light(1, 550, 746, 825, 814), greaterThan(100));
        expect(light(1, 405, 824, 964, 882), greaterThan(200));
        expect(light(2, 405, 824, 964, 882), 0);
        expect(light(3, 550, 746, 825, 814), 0);
        expect(light(3, 405, 824, 964, 882), light(1, 405, 824, 964, 882));
        expect(
          light(4, 405, 824, 964, 882),
          inInclusiveRange(1, light(1, 405, 824, 964, 882) - 1),
        );
        expect(light(5, 405, 746, 964, 886), 0);
      } finally {
        for (final out in frames) {
          out.dispose();
        }
        image.dispose();
      }
    },
  );

  testWidgets(
    'Narrow theme inspector toggles real exposure variant without selecting another ID',
    (tester) async {
      tester.view.physicalSize = const Size(980, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final w = Workspace(TestPhotos())..setStyle(style);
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
      final label = find.text('图内曝光参数');
      final button = find.ancestor(of: label, matching: find.byType(Row)).first;
      final toggle = find.descendant(of: button, matching: find.byType(Switch));
      await tester.ensureVisible(label);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(w.style.insetExposure, isTrue);
      expect(w.style.templateId, '229');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      w.dispose();
    },
  );
}
