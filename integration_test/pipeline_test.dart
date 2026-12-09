import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/workspace.dart';
import 'package:hx_water_mark/platform/photo_platform.dart';

import 'fixture_data.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Mac Image I/O + Flutter: orientation, all 172 templates, GPS, and 30-file batch',
    (tester) async {
      await tester.runAsync(() async {
        const platform = MacPhotoPlatform();
        final root = await Directory.systemTemp.createTemp('luokuan-qa-');
        final out = await Directory('${root.path}/exports').create();
        for (final entry in fixtures.entries) {
          await File(
            '${root.path}/${entry.key}',
          ).writeAsBytes(base64Decode(entry.value));
        }
        final initial = await File('${root.path}/lake-exif.jpg').readAsBytes();
        final photo = await platform.inspect('${root.path}/lake-exif.jpg');
        final rotated = await platform.inspect(
          '${root.path}/orientation-6.jpg',
        );
        final heic = await platform.inspect('${root.path}/native.heic');
        final blank = await platform.inspect('${root.path}/without-exif.png');
        expect((photo.width, photo.height), (720, 480));
        expect((rotated.width, rotated.height), (320, 480));
        expect(photo.fields[PhotoField.iso], 'ISO 200');
        expect(heic.fields[PhotoField.iso], 'ISO 640');
        expect(blank.fields, {PhotoField.pixelSize: '390 × 390 px'});
        final decoded = await platform.decode(rotated.path);
        expect((decoded.width, decoded.height), (320, 480));
        final rgb = await decoded.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        // Orientation 6 rotates clockwise: raw bottom-left (blue) is now top-left.
        expect(rgb!.getUint8(2), greaterThan(180));
        expect(rgb.getUint8(0), lessThan(85));
        decoded.dispose();
        final input = await platform.decode(heic.path);
        expect((input.width, input.height), (720, 480));
        input.dispose();
        final original = await platform.decode(photo.path);
        final logo = await decodeLogo(base64Decode(fixtures['signature.png']!));
        const engine = FrameRenderer();
        final palette = await paletteFrom(original);
        for (final template in FrameTemplate.all) {
          final style = FrameStyle(
            templateId: template.id,
            signature: '山野手记',
            subtitle: '湖岸笔记',
          );
          final expected = FrameGeometry.resolve(photo, style);
          final image = await engine.render(
            image: original,
            photo: photo,
            style: style,
            logo: logo,
            palette: palette,
            flatten: true,
          );
          expect(
            (image.width, image.height),
            (expected.size.width.toInt(), expected.size.height.toInt()),
          );
          if (template.id == '01' || template.id == '09') {
            final folder = await Directory(
              '${out.path}/${template.id}',
            ).create();
            final file = await platform.write(
              image: image,
              photo: photo,
              options: ExportOptions(
                directory: folder.path,
                format: OutputFormat.png,
              ),
            );
            expect(await File(file).exists(), isTrue);
          }
          image.dispose();
        }
        for (final fixture in [rotated, blank]) {
          final variantSource = await platform.decode(fixture.path);
          final colors = await paletteFrom(variantSource);
          try {
            for (final template in FrameTemplate.all) {
              final style = FrameStyle(
                templateId: template.id,
                signature: '湖岸 · 摄影',
              );
              final bounds = FrameGeometry.resolve(fixture, style);
              final frame = await engine.render(
                image: variantSource,
                photo: fixture,
                style: style,
                palette: colors,
              );
              expect(
                (frame.width, frame.height),
                (bounds.size.width.toInt(), bounds.size.height.toInt()),
              );
              // Rect edge subtraction may differ by ~1e-13 px for fractional
              // camera apertures. Keep the no-rescale assertion subpixel-strict.
              expect(
                bounds.photo.width,
                closeTo(fixture.width.toDouble(), 1e-8),
                reason: 'template ${template.id}: complete photo width',
              );
              expect(
                bounds.photo.height,
                closeTo(fixture.height.toDouble(), 1e-8),
                reason: 'template ${template.id}: complete photo height',
              );
              frame.dispose();
            }
          } finally {
            variantSource.dispose();
          }
        }
        logo.dispose();
        original.dispose();
        final work = Workspace(platform);
        await work.import([
          '${root.path}/broken.jpg',
          photo.path,
          rotated.path,
          heic.path,
          blank.path,
          photo.path,
        ]);
        expect(work.photos.length, 4);
        expect(work.importFailures.length, 1);
        work.setStyle(const FrameStyle(signature: '湖岸 · 摄影', border: false));
        final solo = await work.export([
          work.photos.first,
        ], ExportOptions(directory: out.path));
        expect(solo.files.length, 1);
        final inspected = await platform.inspect(solo.files.first);
        expect((inspected.width, inspected.height), (720, 480));
        expect(inspected.fields[PhotoField.iso], 'ISO 200');
        final collision = await work.export([
          work.photos.first,
        ], ExportOptions(directory: out.path, preserve: false));
        expect(collision.files.single.endsWith('-2.jpg'), isTrue);
        final stripped = await platform.inspect(collision.files.single);
        expect(stripped.fields, {
          PhotoField.orientation: '1',
          PhotoField.pixelSize: '720 × 480 px',
        });

        final batch = await Directory('${root.path}/batch').create();
        final paths = [photo.path, rotated.path, heic.path, blank.path];
        final group = <String>[];
        for (var i = 0; i < 30; i++) {
          final origin = paths[i % paths.length];
          final target = '${batch.path}/frame-$i.${origin.split('.').last}';
          await File(origin).copy(target);
          group.add(target);
        }
        final big = Workspace(platform);
        await big.import(group);
        expect(big.photos.length, 30);
        final batchOut = await Directory('${out.path}/batch').create();
        final clock = Stopwatch()..start();
        final report = await big.export(
          big.photos,
          ExportOptions(directory: batchOut.path),
        );
        clock.stop();
        expect(report.files.length, 30);
        expect(report.failures, isEmpty);

        final errorOut = await Directory('${out.path}/batch-error').create();
        await File(big.photos[1].source.path).delete();
        final partial = await big.export(
          big.photos.take(3).toList(),
          ExportOptions(directory: errorOut.path),
        );
        expect(partial.files.length, 2);
        expect(partial.failures.length, 1);
        final missing = await big.export([
          big.photos.first,
        ], ExportOptions(directory: '${out.path}/does-not-exist'));
        expect(missing.files, isEmpty);
        expect(missing.failures.length, 1);
        final cancelOut = await Directory('${out.path}/cancel').create();
        bool didCancel = false;
        void onProgress() {
          if (!didCancel && (big.progress?.done ?? 0) >= 1) {
            didCancel = true;
            big.cancelExport();
          }
        }

        big.addListener(onProgress);
        final cancelled = await big.export(
          big.photos,
          ExportOptions(directory: cancelOut.path),
        );
        big.removeListener(onProgress);
        expect(cancelled.cancelled, isTrue);
        expect(cancelled.files.length, 1);
        expect(await File(photo.path).readAsBytes(), orderedEquals(initial));
        expect(
          out.listSync(recursive: true).where((e) => e.path.endsWith('.part')),
          isEmpty,
        );
        final highDir = await Directory('${out.path}/24mp-source').create();
        final raster = ui.PictureRecorder();
        final canvas = ui.Canvas(raster);
        canvas.drawColor(const ui.Color(0xff698989), ui.BlendMode.src);
        canvas.drawRect(
          const ui.Rect.fromLTWH(950, 100, 3800, 1100),
          ui.Paint()..color = const ui.Color(0xffacc8de),
        );
        final picture = raster.endRecording();
        final largeImage = await picture.toImage(6000, 4000);
        picture.dispose();
        final bigPath = await platform.write(
          image: largeImage,
          photo: photo,
          options: ExportOptions(directory: highDir.path, preserve: false),
        );
        largeImage.dispose();
        final large = Workspace(platform);
        await large.import([bigPath]);
        expect(large.photos.single.source.width, 6000);
        expect(large.photos.single.source.height, 4000);
        final bigDir = await Directory('${out.path}/24mp-results').create();
        final scaleClock = Stopwatch()..start();
        for (final id in ['01', '09']) {
          large.setStyle(FrameStyle(templateId: id, signature: '全尺寸验收'));
          final expected = FrameGeometry.resolve(
            large.photos.single.source,
            large.style,
          );
          final highReport = await large.export(
            large.photos,
            ExportOptions(directory: bigDir.path, preserve: false),
          );
          expect(highReport.failures, isEmpty);
          final result = await platform.inspect(highReport.files.single);
          expect(
            (result.width, result.height),
            (expected.size.width.toInt(), expected.size.height.toInt()),
          );
        }
        scaleClock.stop();
        large.dispose();
        // ignore: avoid_print
        print('HX_24MP_TWO_EXPORT_MS=${scaleClock.elapsedMilliseconds}');
        // The host post-checks the files actually encoded by the app.
        // ignore: avoid_print
        print('HX_QA_FILES=${root.path} BATCH_MS=${clock.elapsedMilliseconds}');
        work.dispose();
        big.dispose();
      });
    },
  );
}
