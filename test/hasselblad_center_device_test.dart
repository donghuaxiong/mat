import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';

const _style = FrameStyle(templateId: '184');
const _photo = PhotoData(
  path: '/synthetic.jpg',
  width: 720,
  height: 480,
  fields: {
    PhotoField.camera: 'NIKON D5500',
    PhotoField.lens: 'AF-S DX 35mm',
    PhotoField.focal: '35 mm',
    PhotoField.iso: 'ISO 200',
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('184 preserves the openings and applies the measured wide footer', () {
    final template = _style.template as BrandWatermarkTemplate;
    expect(template.referenceCover, '29-1');
    expect(template.defaultLogoId, 'hasselblad-5');
    final wide = FrameGeometry.resolve(_photo, _style);
    expect(wide.size, const Size(734, 554));
    expect(wide.photo, const Rect.fromLTWH(7, 7, 720, 480));
    final portrait = FrameGeometry.resolve(
      const PhotoData(path: '/portrait.png', width: 996, height: 1218),
      _style,
    );
    expect(portrait.size, const Size(1026, 1368));
    expect(portrait.photo, const Rect.fromLTWH(15, 15, 996, 1218));
  });

  test(
    'The centered H, actual camera, and optional lens use separate rows',
    () async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xff425c72), BlendMode.src);
      final picture = recorder.endRecording();
      final original = await picture.toImage(720, 480);
      picture.dispose();

      Future<(int, int, int)> render(FrameStyle style) async {
        final image = await const FrameRenderer().render(
          image: original,
          photo: _photo,
          style: style,
        );
        try {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          expect(data.getUint8((100 * 734 + 400) * 4), 0x42);
          int ink(ByteData b, int top, int bottom) {
            var count = 0;
            for (var y = top; y < bottom; y++) {
              for (var x = 10; x < 724; x++) {
                if (b.getUint8((y * 734 + x) * 4) < 170) count++;
              }
            }
            return count;
          }

          return (
            ink(data, 488, 503),
            ink(data, 511, 532),
            ink(data, 540, 554),
          );
        } finally {
          image.dispose();
        }
      }

      try {
        final standard = await render(_style);
        final enabled = await render(
          _style.copyWith(fields: {PhotoField.camera, PhotoField.lens}),
        );
        final noMark = await render(_style.copyWith(brandLogoId: 'none'));
        final noText = await render(
          _style.copyWith(fields: {PhotoField.focal, PhotoField.iso}),
        );
        final override = await render(
          _style.copyWith(fields: {}, subtitle: 'Lens note'),
        );
        expect(standard.$1, greaterThan(25));
        expect(standard.$2, greaterThan(25));
        expect(standard.$3, 0);
        expect(enabled.$1, standard.$1);
        expect(enabled.$2, standard.$2);
        expect(enabled.$3, greaterThan(25));
        expect(noMark, (0, standard.$2, 0));
        expect(noText, (standard.$1, 0, 0));
        expect(override.$3, greaterThan(25));
      } finally {
        original.dispose();
      }
    },
  );
}
