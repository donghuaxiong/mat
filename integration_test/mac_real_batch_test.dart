import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/workspace.dart';
import 'package:hx_water_mark/platform/photo_platform.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Mac public photos: priority templates and mixed batch', (
    tester,
  ) async {
    await tester.runAsync(() async {
      const platform = MacPhotoPlatform();
      final input = Directory(
        '${Directory.systemTemp.path}/luokuan-phase2-source',
      );
      expect(
        await input.exists(),
        isTrue,
        reason: '使用有授权的 Mac 实拍测试样片，见 README 的准备步骤',
      );
      final root = await Directory.systemTemp.createTemp('luokuan-phase2-run-');
      final bundle = <PhotoData>[];
      for (final name in [
        'braies.jpg',
        'dock.jpg',
        'lake-small.jpg',
        'cime.jpg',
        'seceda.jpg',
        'loch.heic',
        'portrait.png',
      ]) {
        bundle.add(await platform.inspect('${input.path}/$name'));
      }
      final renderer = FrameRenderer();
      for (final photo in [bundle[0], bundle[2], bundle[4]]) {
        final pixels = await platform.decode(photo.path);
        try {
          final fields = photo.withEdits({
            PhotoField.camera: 'SONY α7R IV',
            PhotoField.focal: '35 mm',
            PhotoField.aperture: 'ƒ/4',
            PhotoField.shutter: '1/250 s',
            PhotoField.iso: 'ISO 100',
          });
          for (final id in ['01', '03', '05', '07']) {
            final folder = await Directory('${root.path}/$id').create();
            final style = FrameStyle(
              templateId: id,
              signature: '山野手记 · Mountain Notes',
              subtitle: '晨光与林间',
            );
            final box = FrameGeometry.resolve(fields, style);
            final output = await renderer.render(
              image: pixels,
              photo: fields,
              style: style,
            );
            try {
              final path = await platform.write(
                image: output,
                photo: fields,
                options: ExportOptions(
                  directory: folder.path,
                  format: OutputFormat.png,
                ),
              );
              final disk = await platform.inspect(path);
              expect(
                (disk.width, disk.height),
                (box.size.width.round(), box.size.height.round()),
              );
              expect(
                box.photo.size,
                ui.Size(photo.width.toDouble(), photo.height.toDouble()),
              );
              // ignore: avoid_print
              print(
                'FRAME $id ${photo.filename} ${disk.width}x${disk.height} region=${box.photo.left.round()},${box.photo.top.round()},${photo.width},${photo.height}',
              );
            } finally {
              output.dispose();
            }
          }
        } finally {
          pixels.dispose();
        }
      }
      final folder = await Directory('${root.path}/queue').create();
      final paths = <String>[];
      for (var i = 0; i < 30; i++) {
        final photo = bundle[i % bundle.length];
        final path = '${folder.path}/run-$i-${photo.filename}';
        await File(photo.path).copy(path);
        paths.add(path);
      }
      final work = Workspace(platform);
      final clock = Stopwatch()..start();
      await work.import(paths);
      final load = clock.elapsedMilliseconds;
      expect(work.photos.length, 30);
      work.setStyle(const FrameStyle(signature: '山野手记'));
      final target = await Directory('${root.path}/batch').create();
      final report = await work.export(
        work.photos,
        ExportOptions(directory: target.path),
      );
      expect(report.failures, isEmpty);
      expect(report.files.length, 30);
      expect(
        root.listSync(recursive: true).where((e) => e.path.endsWith('.part')),
        isEmpty,
      );
      // ignore: avoid_print
      print(
        'HX_REAL_RESULT=${root.path} IMPORT_MS=$load EXPORT_MS=${clock.elapsedMilliseconds - load}',
      );
      work.dispose();
    });
  });
}
