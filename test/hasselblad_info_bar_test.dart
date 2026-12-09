import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';

const _style = FrameStyle(templateId: '186');
const _landscape = PhotoData(
  path: '/synthetic.jpg',
  width: 720,
  height: 480,
  fields: {
    PhotoField.camera: 'NIKON D5500',
    PhotoField.focal: '35 mm',
    PhotoField.aperture: 'ƒ/4',
    PhotoField.shutter: '1/250 s',
    PhotoField.iso: 'ISO 200',
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('186 keeps its ID and adjusts the measured landscape footer only', () {
    final t = _style.template as BrandWatermarkTemplate;
    expect(t.referenceCover, '98-1');
    expect(t.defaultLogoId, 'hasselblad-7');
    final land = FrameGeometry.resolve(_landscape, _style);
    expect(land.photo, const Rect.fromLTWH(0, 0, 720, 480));
    expect(land.size, const Size(720, 517));
    final tall = FrameGeometry.resolve(
      const PhotoData(path: '/portrait.jpg', width: 1026, height: 1275),
      _style,
    );
    expect(tall.size, const Size(1026, 1368));
    expect(
      FrameGeometry.resolve(_landscape, _style.copyWith(watermark: false)).size,
      const Size(720, 480),
    );
  });

  test('Left title and H mark are separate from the right EXIF row', () async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(const Color(0xff5c6574), BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(720, 480);
    picture.dispose();
    int dark(ByteData bytes, int left, int right) {
      var count = 0;
      for (var y = 484; y < 517; y++) {
        for (var x = left; x < right; x++) {
          if (bytes.getUint8((y * 720 + x) * 4) < 170) count++;
        }
      }
      return count;
    }

    Future<(int, int)> measure(FrameStyle style) async {
      final frame = await const FrameRenderer().render(
        image: image,
        photo: _landscape,
        style: style,
      );
      try {
        final bytes = (await frame.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        expect(bytes.getUint8((200 * 720 + 400) * 4), 0x5c);
        return (dark(bytes, 8, 361), dark(bytes, 378, 720));
      } finally {
        frame.dispose();
      }
    }

    try {
      final standard = await measure(_style);
      final noLogo = await measure(_style.copyWith(brandLogoId: 'none'));
      final noExif = await measure(
        _style.copyWith(fields: {PhotoField.camera}),
      );
      final exposureOnly = await measure(
        _style.copyWith(
          fields: {PhotoField.focal, PhotoField.iso},
          brandLogoId: 'none',
        ),
      );
      final logoOnly = await measure(_style.copyWith(fields: {}));
      final noMarks = await measure(
        _style.copyWith(fields: {}, brandLogoId: 'none'),
      );
      expect(standard.$1, greaterThan(100));
      expect(standard.$2, greaterThan(100));
      expect(noLogo.$1, greaterThan(100));
      expect(noLogo.$2, standard.$2);
      expect(noExif.$1, standard.$1);
      expect(noExif.$2, 0);
      expect(exposureOnly.$1, greaterThan(100));
      expect(exposureOnly.$2, 0);
      expect(logoOnly.$1, greaterThan(100));
      expect(logoOnly.$2, 0);
      expect(noMarks, (0, 0));
    } finally {
      image.dispose();
    }
  });
}
