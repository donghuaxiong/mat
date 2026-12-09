// Bakes the in-app template previews: every template is rendered once with a
// photograph pulled from the archived reference covers, so the shelf shows what
// Mat actually produces and neighbouring tiles do not repeat the same picture.
// Output goes to build/preview-raw/, tool/pack_previews.py then packs it.
//
// Usage: flutter test --no-pub test/preview_bake_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';

const _root = String.fromEnvironment(
  'MAT_PREVIEW_ROOT',
  defaultValue: 'build/preview-raw',
);
const _photoDir = 'assets/sample/photos';

Future<ui.Image> _decode(String path, int width) async {
  final bytes = File(path).readAsBytesSync();
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: width);
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

PhotoData _photo(String tag, ui.Image image) => PhotoData(
  path: 'preview-$tag.jpg',
  width: image.width,
  height: image.height,
  fields: {
    PhotoField.make: 'Hasselblad',
    PhotoField.camera: 'Hasselblad X2D',
    PhotoField.lens: 'XCD 55V',
    PhotoField.focal: '55mm',
    PhotoField.aperture: 'f/2.5',
    PhotoField.shutter: '1/250',
    PhotoField.iso: 'ISO 100',
    PhotoField.captureDate: '2026.12.08 09:41',
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('bake template previews', () async {
    // Headless text falls back to the Ahem stub, which draws solid blocks.
    // Register a Helvetica-metric face so the baked previews show real type.
    final loader = FontLoader('Helvetica Neue');
    for (final path in [
      '/System/Library/Fonts/Supplemental/Arial.ttf',
      '/System/Library/Fonts/Supplemental/Arial Bold.ttf',
      '/System/Library/Fonts/Supplemental/Arial Italic.ttf',
    ]) {
      final file = File(path);
      if (!file.existsSync()) continue;
      loader.addFont(
        file.readAsBytes().then((bytes) => ByteData.view(bytes.buffer)),
      );
    }
    await loader.load();

    final avatar = File('assets/sample/preview-avatar.png').readAsBytesSync();
    final files =
        Directory(_photoDir)
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.jpg'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    expect(files.length, greaterThan(20), reason: 'photo pool missing');
    final photos = <ui.Image>[];
    for (final file in files) {
      photos.add(await _decode(file.path, 900));
    }

    final out = Directory(_root)..createSync(recursive: true);
    var written = 0;
    final skipped = <String>[];
    final templates = FrameTemplate.all;
    for (var i = 0; i < templates.length; i++) {
      final t = templates[i];
      final primary = photos[i % photos.length];
      final secondary = photos[(i + 7) % photos.length];
      final third = photos[(i + 13) % photos.length];
      final style = FrameStyle(
        templateId: t.id,
        signature: 'MAT STUDIO',
        subtitle: 'PHOTOGRAPHER',
        personalBrand: PersonalBrandOptions(avatar: avatar),
      );
      try {
        final result = await const FrameRenderer().render(
          image: primary,
          photo: _photo('a$i', primary),
          style: style,
          secondaryImage: secondary,
          secondaryPhoto: _photo('b$i', secondary),
          thirdImage: third,
          thirdPhoto: _photo('c$i', third),
          maxLongEdge: null,
        );
        try {
          final png = await result.toByteData(format: ui.ImageByteFormat.png);
          File(
            '${out.path}/${t.id}.png',
          ).writeAsBytesSync(png!.buffer.asUint8List());
          written++;
        } finally {
          result.dispose();
        }
      } on Object catch (error) {
        skipped.add('${t.id} $error');
      }
    }
    for (final image in photos) {
      image.dispose();
    }
    // ignore: avoid_print
    print('PREVIEW_BAKE $written written, ${skipped.length} skipped');
    for (final s in skipped) {
      // ignore: avoid_print
      print('PREVIEW_SKIP $s');
    }
  }, timeout: const Timeout(Duration(minutes: 6)));
}
