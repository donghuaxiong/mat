// Headless cover-parity audit: renders every brand template from the photo
// region of its installed PhotoBy reference cover and dumps native-size PNGs
// plus the geometry Mat used, so the covers and Mat can be compared offline.
//
// Run with:
//   flutter test --no-pub test/cover_parity_audit_test.dart
// Output:
//   output/photoby-parity/brand-coverage-audit/native/*
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';

const _auditRoot =
    '/Users/donghua_xiong/study/hx-water-mark/output/photoby-parity/brand-coverage-audit';

Future<ui.Image> _decodeCover(String sourceId) async {
  final key = BrandCatalog.referenceAsset(sourceId);
  if (key == null) throw StateError('cover $sourceId not packaged');
  final data = await rootBundle.load(key);
  final codec = await ui.instantiateImageCodec(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
  );
  final image = (await codec.getNextFrame()).image;
  codec.dispose();
  return image;
}

Future<ui.Image> _crop(ui.Image source, List<int> rect) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    source,
    Rect.fromLTWH(
      rect[0].toDouble(),
      rect[1].toDouble(),
      rect[2].toDouble(),
      rect[3].toDouble(),
    ),
    Rect.fromLTWH(0, 0, rect[2].toDouble(), rect[3].toDouble()),
    Paint(),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(rect[2], rect[3]);
  picture.dispose();
  return image;
}

String _inputCoverFor(BrandWatermarkTemplate t) {
  // The inset mark sits inside the photo, so the cover itself is the right
  // input for a geometry comparison.
  final overlay =
      t.cameraPage ||
      t.layout == BrandWatermarkLayout.deviceOverlay ||
      t.layout == BrandWatermarkLayout.centeredBrandStamp ||
      t.layout == BrandWatermarkLayout.floatingBadge ||
      t.layout == BrandWatermarkLayout.signatureOverlay ||
      t.layout == BrandWatermarkLayout.inlineBrandOverlay ||
      t.layout == BrandWatermarkLayout.moonSignature ||
      t.referenceCover == '96-1' ||
      t.referenceCover == '102-1' ||
      t.referenceCover == '238-1';
  if (!overlay) return t.referenceCover;
  // Overlay layouts draw the mark over the whole photo, so the cover itself is
  // the photo: feeding it in lets us compare the mark alone. Camera pages still
  // need a clean crop because Mat composes the body around the photo.
  return t.cameraPage && t.layout != BrandWatermarkLayout.ricohMonochrome
      ? '14-1'
      : t.referenceCover;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Renders every brand template; ~22s alone, and the default 30s ceiling is
  // not enough once the suite runs files in parallel.
  test('cover parity geometry audit', timeout: const Timeout(Duration(minutes: 3)), () async {
    // Headless Flutter renders text with the Ahem stub unless a real face is
    // registered. Arial is metric-compatible with the Helvetica Neue the
    // templates ask for, so the covers' glyph widths line up. Text that leaves
    // fontFamily unset resolves to the test stub family "Ahem", so it is
    // registered as well.
    for (final family in ['Helvetica Neue', 'Ahem']) {
      final loader = FontLoader(family);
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
    }
    final root = Directory('$_auditRoot/native')..createSync(recursive: true);
    final records = <Map<String, Object?>>[];
    final inputs = <String, Map<String, Object?>>{};

    Future<Map<String, Object?>> ensureInput(String key) async {
      final cached = inputs[key];
      if (cached != null) return cached;
      final source = await _decodeCover(key);
      final rect =
          _sourceRects[key] ?? <int>[0, 0, source.width, source.height];
      final cropped = await _crop(source, rect);
      final png = await cropped.toByteData(format: ui.ImageByteFormat.png);
      final file = File('${root.path}/input-$key.png')
        ..writeAsBytesSync(png!.buffer.asUint8List());
      final entry = <String, Object?>{
        'path': file.path,
        'width': rect[2],
        'height': rect[3],
        'rect': rect,
      };
      inputs[key] = entry;
      cropped.dispose();
      source.dispose();
      return entry;
    }

    for (final entry in _sourceRects.entries) {
      await ensureInput(entry.key);
    }

    for (final t in brandWatermarkTemplates) {
      final inputKey = _inputCoverFor(t);
      final input = await ensureInput(inputKey);
      final rect =
          inputKey == '26-1' && t.layout == BrandWatermarkLayout.deviceOverlay
          ? <int>[48, 0, 930, 1240]
          : (input['rect'] as List<int>);
      final image = await _cropImage(input['path'] as String);
      final photo = PhotoData(
        path: 'audit-${t.id}.png',
        width: rect[2],
        height: rect[3],
        fields: {
          PhotoField.make: BrandCatalog.brandById(t.brandId)?.englishName ?? '',
          PhotoField.camera:
              '${BrandCatalog.brandById(t.brandId)?.englishName ?? ''} · DEMO',
          PhotoField.lens: '35mm Lens',
          PhotoField.focal: '35mm',
          PhotoField.aperture: 'f/2.8',
          PhotoField.shutter: '1/250',
          PhotoField.iso: 'ISO 100',
        },
      );
      final style = FrameStyle(
        templateId: t.id,
        subtitle: t.leicaEditorial ? 'MAT STUDIO' : '',
      );
      final geometry = FrameGeometry.resolve(photo, style);
      try {
        final result = await const FrameRenderer().render(
          image: image,
          photo: photo,
          style: style,
          maxLongEdge: null,
        );
        try {
          final png = await result.toByteData(format: ui.ImageByteFormat.png);
          File(
            '${root.path}/${t.id}-${t.referenceCover}.png',
          ).writeAsBytesSync(png!.buffer.asUint8List());
          records.add({
            'template': t.id,
            'name': t.name,
            'cover': t.referenceCover,
            'input': inputKey,
            'input_rect': rect,
            'layout': t.layout.name,
            'canvas': [result.width, result.height],
            'mat_photo': [
              geometry.photo.left,
              geometry.photo.top,
              geometry.photo.width,
              geometry.photo.height,
            ],
            'cover_canvas': null,
          });
        } finally {
          result.dispose();
        }
      } catch (error) {
        // ignore: avoid_print
        print('RENDER_FAILED ${t.id} ${t.referenceCover} $error');
        records.add({
          'template': t.id,
          'name': t.name,
          'cover': t.referenceCover,
          'input': inputKey,
          'layout': t.layout.name,
          'error': '$error',
        });
      } finally {
        image.dispose();
      }
    }

    // Cover sizes for the offline comparison.
    for (final record in records) {
      final cover = record['cover'] as String?;
      if (cover == null) continue;
      final key = BrandCatalog.referenceAsset(cover);
      if (key == null) continue;
      final data = await rootBundle.load(key);
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      final decoded = (await codec.getNextFrame()).image;
      record['cover_canvas'] = [decoded.width, decoded.height];
      decoded.dispose();
      codec.dispose();
    }

    File(
      '$_auditRoot/manifest.json',
    ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(records));
    expect(records, isNotEmpty);
    // ignore: avoid_print
    print('COVER_AUDIT ${records.length} templates -> $_auditRoot');
  });
}

Future<ui.Image> _cropImage(String path) async {
  final bytes = File(path).readAsBytesSync();
  final codec = await ui.instantiateImageCodec(bytes);
  final image = (await codec.getNextFrame()).image;
  codec.dispose();
  return image;
}

const _sourceRects = <String, List<int>>{
  '30-1': [72, 118, 540, 812],
  '32-1': [20, 20, 644, 806],
  '33-1': [20, 20, 644, 968],
  '59-1': [62, 144, 562, 209],
  '68-1': [138, 138, 4460, 3344],
  '75-1': [44, 36, 596, 872],
  '79-1': [0, 0, 684, 1008],
  '2-1': [0, 0, 684, 850],
  '6-1': [0, 0, 684, 838],
  '9-1': [0, 0, 684, 806],
  '14-1': [20, 16, 303, 202],
  '15-1': [78, 78, 873, 1020],
  '17-1': [20, 20, 303, 180],
  '18-1': [0, 0, 684, 850],
  '19-1': [22, 32, 299, 202],
  '20-1': [70, 56, 324, 436],
  '26-1': [0, 0, 1026, 1245],
  '27-1': [15, 15, 996, 1227],
  '28-1': [0, 0, 1026, 1275],
  '29-1': [15, 15, 996, 1218],
  '113-1': [40, 596, 1288, 863],
  '114-1': [684, 44, 536, 768],
  '97-1': [78, 78, 873, 1017],
  '98-1': [0, 0, 1026, 1275],
  '96-1': [52, 52, 387, 607],
  '102-1': [10, 10, 664, 520],
  '196-1': [14, 39, 315, 196],
  '205-1': [46, 140, 594, 764],
  '208-1': [5, 5, 332, 222],
  '209-1': [20, 15, 303, 215],
  '235-1': [48, 106, 934, 640],
  '236-1': [24, 53, 467, 320],
  '240-1': [0, 0, 342, 456],
  '241-1': [60, 48, 906, 1116],
  '242-1': [10, 12, 358, 249],
  '243-1': [0, 0, 342, 456],
  '270-1': [15, 15, 996, 666],
  '272-1': [0, 0, 1026, 1274],
  '73-1': [28, 28, 287, 382],
  '191-1': [39, 37, 288, 382],
  '193-1': [33, 41, 456, 336],
  '194-1': [31, 28, 288, 382],
  '195-1': [8, 82, 506, 374],
  '204-1': [46, 107, 249, 264],
  '104-1': [5, 5, 332, 222],
  '206-1': [0, 0, 684, 850],
  '207-1': [0, 0, 684, 850],
  '237-1': [30, 80, 966, 648],
};
