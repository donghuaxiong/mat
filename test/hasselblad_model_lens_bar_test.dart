import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/brand_assets.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';

const _style = FrameStyle(templateId: '183');
const _photo = PhotoData(
  path: '/synthetic.jpg',
  width: 720,
  height: 480,
  fields: {
    PhotoField.camera: 'NIKON D5500',
    PhotoField.lens: 'AF-S DX 35mm',
    PhotoField.focal: '35 mm',
    PhotoField.aperture: 'ƒ/4',
    PhotoField.shutter: '1/250 s',
    PhotoField.iso: 'ISO 200',
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    '183 uses the measured landscape footer and the same portrait opening',
    () {
      final t = _style.template as BrandWatermarkTemplate;
      expect(t.referenceCover, '28-1');
      expect(BrandAssets.pathsFor(_photo, _style), [
        'assets/brands/logos/hasselblad-5.png',
      ]);
      final land = FrameGeometry.resolve(_photo, _style);
      expect(land.size, const Size(720, 524));
      expect(land.photo, const Rect.fromLTWH(0, 0, 720, 480));
      final tall = FrameGeometry.resolve(
        const PhotoData(path: '/cover.jpg', width: 1026, height: 1275),
        _style,
      );
      expect(tall.size, const Size(1026, 1368));
      expect(tall.photo, const Rect.fromLTWH(0, 0, 1026, 1275));
    },
  );

  test(
    'EXIF lens and text override are independent of the right-side H',
    () async {
      final raw = ui.PictureRecorder();
      Canvas(raw).drawColor(const Color(0xff323c46), BlendMode.src);
      final picture = raw.endRecording();
      final image = await picture.toImage(720, 480);
      picture.dispose();
      Future<ByteData> draw(FrameStyle st) async {
        final im = await const FrameRenderer().render(
          image: image,
          photo: _photo,
          style: st,
        );
        try {
          final rgba = (await im.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          expect(rgba.getUint8((540 + 100 * 720) * 4), 0x32);
          return rgba;
        } finally {
          im.dispose();
        }
      }

      int ink(ByteData raw, int from, int to) {
        var hits = 0;
        for (var y = 481; y < 524; y++) {
          for (var x = from; x < to; x++) {
            if (raw.getUint8((x + y * 720) * 4) < 190) hits++;
          }
        }
        return hits;
      }

      try {
        final defaults = await draw(_style);
        final paired = await draw(
          _style.copyWith(fields: {PhotoField.camera, PhotoField.lens}),
        );
        final lensOnly = await draw(_style.copyWith(fields: {PhotoField.lens}));
        final subtitleOnly = await draw(
          _style.copyWith(fields: {}, subtitle: 'Lens label'),
        );
        final ignored = await draw(
          _style.copyWith(fields: {PhotoField.iso, PhotoField.focal}),
        );
        final noLogo = await draw(_style.copyWith(brandLogoId: 'none'));
        expect(ink(defaults, 0, 610), greaterThan(100));
        expect(ink(paired, 0, 610), greaterThan(100));
        expect(ink(lensOnly, 0, 610), greaterThan(100));
        expect(ink(subtitleOnly, 0, 610), greaterThan(100));
        expect(ink(ignored, 0, 610), 0);
        final logoCount = ink(defaults, 640, 720);
        expect(logoCount, greaterThan(100));
        for (final variant in [paired, lensOnly, subtitleOnly, ignored]) {
          expect(ink(variant, 640, 720), logoCount);
        }
        expect(ink(noLogo, 640, 720), 0);
        expect(ink(noLogo, 0, 610), greaterThan(100));
      } finally {
        image.dispose();
      }
    },
  );
}
