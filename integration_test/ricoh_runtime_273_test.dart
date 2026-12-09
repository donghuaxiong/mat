import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/brand_camera_pages.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/platform/photo_platform.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const fixture = String.fromEnvironment('MAT_RUNTIME_FIXTURE_BASE64');
  const before = bool.fromEnvironment('MAT_RUNTIME_BEFORE');
  testWidgets('Ricoh 273-1 same-input native render', (tester) async {
    await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('mat-ricoh-273-');
      final bytes = base64Decode(fixture);
      final path = '${root.path}/same-input.jpg';
      await File(path).writeAsBytes(bytes);
      final info = await const MacPhotoPlatform().inspect(path);
      expect((info.width, info.height), (720, 480));
      expect(info.fields[PhotoField.camera], 'NIKON D5500');
      final codec = await ui.instantiateImageCodec(bytes);
      final input = (await codec.getNextFrame()).image;
      codec.dispose();
      // Use the measured native reference extent only for calibration.
      final p = PhotoData(
        path: path,
        width: 3665,
        height: 2443,
        fields: info.fields,
      );
      final rows = <String, Object?>{};
      List<double>? rect(ui.Rect? r) =>
          r == null ? null : [r.left, r.top, r.width, r.height];
      try {
        for (final (name, style) in [
          ('default', const FrameStyle(templateId: '222')),
          if (!before) ...[
            (
              'custom-title',
              const FrameStyle(templateId: '222', signature: 'Mat test'),
            ),
            (
              'hidden-title',
              const FrameStyle(templateId: '222', fields: {PhotoField.iso}),
            ),
          ],
        ]) {
          final g = BrandCameraPages.geometry(
            p,
            style,
            style.template as BrandWatermarkTemplate,
          );
          final image = await const FrameRenderer().render(
            image: input,
            photo: p,
            style: style,
          );
          try {
            expect((image.width, image.height), (3665, before ? 4887 : 4885));
            final out = (await image.toByteData(
              format: ui.ImageByteFormat.png,
            ))!;
            await File(
              '${root.path}/$name.png',
            ).writeAsBytes(out.buffer.asUint8List());
            rows[name] = {
              'size': [image.width, image.height],
              'photo': rect(g.primaryPhoto),
              'body': rect(g.body),
              'screen': rect(g.screen),
              'screenPhoto': rect(g.screenPhoto),
            };
          } finally {
            image.dispose();
          }
        }
      } finally {
        input.dispose();
      }
      await File('${root.path}/record.json').writeAsString(
        const JsonEncoder.withIndent('  ').convert({
          'input': [info.width, info.height],
          'EXIF': info.fields.map((key, value) => MapEntry(key.name, value)),
          'renders': rows,
        }),
      );
      print('MAT_RICOH_273_ROOT ${root.path}'); // ignore: avoid_print
    });
  }, skip: fixture.isEmpty);
}
