import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';

const cases = <(String, Size, Rect)>[
  ('243', Size(684, 710), Rect.fromLTWH(52, 52, 387, 607)),
  ('244', Size(1368, 2052), Rect.fromLTWH(40, 596, 1288, 863)),
  ('245', Size(1368, 856), Rect.fromLTWH(684, 44, 536, 768)),
];

PhotoData sample(int w, int h) => PhotoData(
  path: '/synthetic.png',
  width: w,
  height: h,
  fields: const {
    PhotoField.camera: 'Demo Camera',
    PhotoField.shutter: '1/6400 s',
    PhotoField.iso: 'ISO 60',
    PhotoField.focal: '35 mm',
    PhotoField.aperture: 'ƒ/2.8',
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Measured reference canvas and aperture with preserve-aspect, no-upscale policy',
    () {
      for (final (id, canvas, slot) in cases) {
        final style = FrameStyle(templateId: id);
        final photo = sample(slot.width.toInt(), slot.height.toInt());
        final g = FrameGeometry.resolve(photo, style);
        expect(g.size, canvas, reason: id);
        expect(g.photo, slot, reason: id);
        final fixed = FrameGeometry.resolve(
          photo,
          style.copyWith(canvasAspect: CanvasAspect.square),
        );
        expect(fixed.photo.size, slot.size);
        final plain = FrameGeometry.resolve(
          photo,
          style.copyWith(border: false),
        );
        expect(plain.photo, Offset.zero & slot.size);
        expect(plain.size, slot.size);
        for (final (w, h) in [
          (4000, 3000),
          (600, 1300),
          (8000, 150),
          (18000, 16000),
        ]) {
          final geom = FrameGeometry.resolve(sample(w, h), style);
          expect(geom.photo.width / geom.photo.height, closeTo(w / h, 1e-8));
          expect(geom.photo.width, lessThanOrEqualTo(w + 1e-6));
          expect(geom.photo.height, lessThanOrEqualTo(h + 1e-6));
          expect(geom.photo.right, lessThanOrEqualTo(geom.size.width));
          expect(geom.photo.bottom, lessThanOrEqualTo(geom.size.height));
          expect(geom.size.longestSide, lessThanOrEqualTo(8192));
          expect(
            geom.size.width * geom.size.height,
            lessThanOrEqualTo(36000000),
          );
        }
      }
    },
  );

  test(
    'Native brand colors retained; watermark and EXIF switches affect only their regions',
    () async {
      final rec = ui.PictureRecorder();
      Canvas(rec).drawColor(const Color(0xff204d73), BlendMode.src);
      final picture = rec.endRecording();
      final image = await picture.toImage(250, 250);
      picture.dispose();
      Future<ui.Image> run(
        String id,
        Rect slot, {
        bool mark = true,
        bool shutter = true,
      }) => const FrameRenderer().render(
        image: image,
        photo: sample(slot.width.toInt(), slot.height.toInt()),
        style: FrameStyle(
          templateId: id,
          watermark: mark,
          signature: id == '243' ? '' : '展签',
          fields: {
            PhotoField.camera,
            PhotoField.aperture,
            PhotoField.focal,
            PhotoField.iso,
            if (shutter) PhotoField.shutter,
          },
        ),
      );
      try {
        for (final (id, _, slot) in cases) {
          final on = await run(id, slot);
          final off = await run(id, slot, mark: false);
          final masked = id == '243'
              ? await run(id, slot, shutter: false)
              : null;
          try {
            final a = (await on.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            final b = (await off.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            final m = await masked?.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            int pixel(ByteData d, int x, int y) =>
                d.getUint32((y * on.width + x) * 4);
            int changed(Rect rect) {
              var n = 0;
              for (var y = rect.top.toInt(); y < rect.bottom; y++) {
                for (var x = rect.left.toInt(); x < rect.right; x++) {
                  if (pixel(a, x, y) != pixel(b, x, y)) n++;
                }
              }
              return n;
            }

            expect(
              pixel(a, slot.center.dx.toInt(), slot.center.dy.toInt()),
              0x204d73ff,
            );
            expect(pixel(a, 1, 1), id == '243' ? 0xffffffff : 0x000000ff);
            if (id == '243') {
              expect(pixel(a, 51, 300), 0x111111ff);
              const shutterBox = Rect.fromLTWH(538, 96, 50, 32);
              expect(changed(shutterBox), greaterThan(25));
              for (var y = 96; y < 128; y++) {
                for (var x = 538; x < 588; x++) {
                  expect(pixel(m!, x, y), pixel(b, x, y));
                }
              }
              var dark = 0;
              var whiteInterior = 0;
              for (var y = 587; y < 598; y++) {
                for (var x = 557; x < 567; x++) {
                  final v = pixel(a, x, y) >> 24;
                  if (v < 40) dark++;
                  if (v > 220) whiteInterior++;
                }
              }
              expect(dark, greaterThan(20));
              expect(whiteInterior, greaterThan(3));
            } else {
              final box = id == '244'
                  ? const Rect.fromLTWH(644, 1664, 78, 78)
                  : const Rect.fromLTWH(320, 464, 39, 39);
              expect(changed(box), greaterThan(200));
              var red = 0;
              for (var y = box.top.toInt(); y < box.bottom; y++) {
                for (var x = box.left.toInt(); x < box.right; x++) {
                  final v = pixel(a, x, y);
                  if ((v >> 24) > 150 && ((v >> 16) & 255) < 90) red++;
                }
              }
              expect(
                red,
                greaterThan(200),
                reason: 'red Leica round badge must not be tinted white',
              );
            }
          } finally {
            on.dispose();
            off.dispose();
            masked?.dispose();
          }
        }
      } finally {
        image.dispose();
      }
    },
  );
}
