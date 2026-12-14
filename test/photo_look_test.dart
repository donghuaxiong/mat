import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/preset_exchange.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Look exchange: versioned only when used; invalid defaults are safe',
    () {
      const plain = FrameStyle(watermark: false, border: false);
      expect(plain.active, isFalse);
      expect(plain.toJson(), isNot(contains('look')));
      expect(FrameStyle.fromJson(plain.toJson()).look, PhotoLook.none);
      final colored = plain.copyWith(look: PhotoLook.mist, lookStrength: .37);
      expect(colored.active, isTrue);
      expect(colored.copyWith(lookStrength: 0).active, isFalse);
      expect(colored.toJson()['version'], 16);
      final saved = decodeTemplate(encodeTemplate(SavedStyle('清雾测试', colored)));
      expect(saved.style.toJson(), colored.toJson());
      final bad = FrameStyle.fromJson({'look': 'bad', 'lookStrength': 22});
      expect(bad.look, PhotoLook.none);
      expect(bad.lookStrength, 1);
    },
  );

  test(
    'Render sRGB look pixels: photo only, no geometry, alpha or source changes',
    () async {
      const photo = PhotoData(path: 'synthetic.png', width: 240, height: 160);
      const plain = FrameStyle(border: false, watermark: false);
      final rec = ui.PictureRecorder();
      final canvas = ui.Canvas(rec);
      canvas.drawColor(const ui.Color(0xffc06030), ui.BlendMode.src);
      canvas.drawRect(
        const ui.Rect.fromLTWH(0, 0, 10, 10),
        ui.Paint()
          ..color = const ui.Color(0x80c06030)
          ..blendMode = ui.BlendMode.src,
      );
      final picture = rec.endRecording();
      final source = await picture.toImage(photo.width, photo.height);
      picture.dispose();
      addTearDown(source.dispose);
      Future<List<int>> pixel(ui.Image im, int x, int y) async {
        final raw = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
        return raw!.buffer
            .asUint8List(raw.offsetInBytes + 4 * (im.width * y + x), 4)
            .toList();
      }

      Future<ui.Image> draw(FrameStyle style) async {
        final out = await const FrameRenderer().render(
          image: source,
          photo: photo,
          style: style,
        );
        addTearDown(out.dispose);
        final size = FrameGeometry.resolve(photo, style).size;
        expect(ui.Size(out.width.toDouble(), out.height.toDouble()), size);
        return out;
      }

      final original = await pixel(source, 120, 80);
      for (final look in PhotoLook.values) {
        final fresh = plain.copyWith(look: look);
        final image = await draw(fresh);
        final rgb = await pixel(image, 120, 80);
        // These are measured digital outputs, not screenshots of the UI.
        // ignore: avoid_print
        print('${look.id} @100%: $rgb');
        expect((await pixel(image, 3, 3)).last, 128);
        if (look == PhotoLook.none) {
          expect(rgb, original);
        } else {
          expect(rgb, isNot(equals(original)));
          final half = await pixel(
            await draw(fresh.copyWith(lookStrength: .5)),
            120,
            80,
          );
          for (var i = 0; i < 3; i++) {
            expect(half[i], closeTo((original[i] + rgb[i]) / 2, 1));
          }
          expect(
            await pixel(await draw(fresh.copyWith(lookStrength: 0)), 120, 80),
            original,
          );
        }
        if (look == PhotoLook.mono) expect(rgb.take(3).toSet().length, 1);
      }
      const framed = FrameStyle(
        templateId: '06',
        solid: 0xffc04050,
        watermark: false,
      );
      final warm = await draw(framed.copyWith(look: PhotoLook.mono));
      expect(await pixel(warm, 1, 1), [192, 64, 80, 255]);
      expect(await pixel(source, 120, 80), original);
    },
  );

  test('224 and 246 apply the look to each distinct photo slot', () async {
    const colors = [0xffff0000, 0xff00ff00, 0xff0000ff];
    final images = <ui.Image>[];
    final photos = <PhotoData>[];
    for (final (i, color) in colors.indexed) {
      final rec = ui.PictureRecorder();
      ui.Canvas(rec).drawColor(ui.Color(color), ui.BlendMode.src);
      final pic = rec.endRecording();
      final image = await pic.toImage(300, 200);
      pic.dispose();
      addTearDown(image.dispose);
      images.add(image);
      photos.add(PhotoData(path: 'input-$i.png', width: 300, height: 200));
    }
    for (final id in ['224', '246']) {
      final style = FrameStyle(
        templateId: id,
        watermark: false,
        look: PhotoLook.mono,
      );
      final third = id == '246' ? photos[2] : null;
      final g = FrameGeometry.resolve(
        photos[0],
        style,
        secondaryPhoto: photos[1],
        thirdPhoto: third,
      );
      final out = await const FrameRenderer().render(
        image: images[0],
        photo: photos[0],
        style: style,
        secondaryImage: images[1],
        secondaryPhoto: photos[1],
        thirdImage: third == null ? null : images[2],
        thirdPhoto: third,
      );
      addTearDown(out.dispose);
      final bytes = (await out.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final slots = [
        g.photo,
        g.secondaryPhoto!,
        if (third != null) g.thirdPhoto!,
      ];
      for (final (i, rect) in slots.indexed) {
        final offset =
            (rect.center.dy.floor() * out.width + rect.center.dx.floor()) * 4;
        for (var channel = 0; channel < 3; channel++) {
          expect(
            bytes.getUint8(offset + channel),
            closeTo([54, 182, 18][i], 1),
            reason: '$id slot $i',
          );
        }
      }
    }
  });
}
