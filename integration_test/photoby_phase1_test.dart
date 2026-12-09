import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/workspace.dart';
import 'package:hx_water_mark/platform/photo_platform.dart';
import 'package:integration_test/integration_test.dart';

import 'fixture_data.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Native PNG rounded card and distinct JPEG encodes', (
    tester,
  ) async {
    await tester.runAsync(() async {
      const platform = MacPhotoPlatform();
      final root = await Directory.systemTemp.createTemp('mat-phase4-');
      final file = File('${root.path}/lake-exif.jpg');
      final original = base64Decode(fixtures['lake-exif.jpg']!);
      await file.writeAsBytes(original);
      final work = Workspace(platform);
      await work.import([file.path]);
      expect(work.photos, hasLength(1));
      final p = work.photos.single.source;
      work.setStyle(const FrameStyle(templateId: '16', signature: '山野手记'));
      final g = FrameGeometry.resolve(p, work.style);
      expect(g.photo.size, ui.Size(p.width.toDouble(), p.height.toDouble()));
      for (final (dir, fmt, quality) in [
        ('rounded-png', OutputFormat.png, 95),
        ('quality-60', OutputFormat.jpeg, 60),
        ('quality-100', OutputFormat.jpeg, 100),
      ]) {
        final path = await Directory('${root.path}/$dir').create();
        final report = await work.export(
          work.photos,
          ExportOptions(
            directory: path.path,
            format: fmt,
            jpegQuality: quality,
          ),
        );
        expect(report.failures, isEmpty);
        expect(report.files, hasLength(1));
        final encoded = await File(report.files.single).readAsBytes();
        final image = await ui.instantiateImageCodec(encoded);
        final bitmap = (await image.getNextFrame()).image;
        try {
          expect(
            (bitmap.width, bitmap.height),
            (g.size.width.toInt(), g.size.height.toInt()),
          );
          final bytes = (await bitmap.toByteData(
            format: ui.ImageByteFormat.rawStraightRgba,
          ))!;
          if (fmt == OutputFormat.png) {
            expect(bytes.getUint8(3), 0);
            final x = g.photo.left.round(), y = g.photo.top.round();
            expect(bytes.getUint8(((y * bitmap.width + x) * 4) + 3), 255);
          } else {
            expect(bytes.getUint8(0), greaterThan(245));
          }
        } finally {
          bitmap.dispose();
          image.dispose();
        }
      }
      final jpeg = [
        for (final x in [60, 100])
          await File('${root.path}/quality-$x/lake-exif-framed.jpg').length(),
      ];
      expect(jpeg[0], lessThan(jpeg[1]));
      expect(await file.readAsBytes(), orderedEquals(original));
      expect(
        root.listSync(recursive: true).where((f) => f.path.endsWith('.part')),
        isEmpty,
      );
      // ignore: avoid_print
      print(
        'HX_PHASE4_ROOT=${root.path} JPEG_60=${jpeg[0]} JPEG_100=${jpeg[1]}',
      );
      work.dispose();
    });
  });
}
