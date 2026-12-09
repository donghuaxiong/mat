import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const before = bool.fromEnvironment('MAT_STATIC_32_BEFORE');
  testWidgets('Render the PhotoBy 32-1 cover calibration fixture', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('mat-cover-32-');
      final asset = await rootBundle.load('assets/brands/references/32-1.png');
      final codec = await ui.instantiateImageCodec(asset.buffer.asUint8List());
      final cover = (await codec.getNextFrame()).image;
      codec.dispose();
      expect((cover.width, cover.height), (684, 900));
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawImageRect(
        cover,
        const ui.Rect.fromLTWH(20, 20, 644, 806),
        const ui.Rect.fromLTWH(0, 0, 644, 806),
        ui.Paint(),
      );
      final picture = recorder.endRecording();
      final input = await picture.toImage(644, 806);
      picture.dispose();
      cover.dispose();

      final avatarRecorder = ui.PictureRecorder();
      ui.Canvas(
        avatarRecorder,
      ).drawColor(const ui.Color(0xffbb8062), ui.BlendMode.src);
      final avatarPic = avatarRecorder.endRecording();
      final avatar = await avatarPic.toImage(48, 48);
      avatarPic.dispose();
      final avatarPng = (await avatar.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
      avatar.dispose();

      // Only an explicit reference fixture. Do not persist the Photos app's
      // sample identity, derive EXIF from a screenshot, or install defaults.
      const photo = PhotoData(
        path: '/cover-crop.png',
        width: 644,
        height: 806,
        fields: {
          PhotoField.make: 'LEICA',
          PhotoField.camera: 'Leica M10',
          PhotoField.focal: '28 mm',
          PhotoField.aperture: 'ƒ/4',
          PhotoField.shutter: '1/100 s',
          PhotoField.iso: 'ISO 200',
        },
      );
      final style = FrameStyle(
        templateId: '240',
        signature: 'LIUYUESEN',
        personalBrand: PersonalBrandOptions(avatar: avatarPng),
      );
      final modes = {
        'paired': style,
        if (!before) ...{
          'default-identity': const FrameStyle(templateId: '240'),
          'no-brand': style.copyWith(brandLogoId: 'none'),
          'no-identity': style.copyWith(
            personalBrand: PersonalBrandOptions(
              avatar: avatarPng,
              identityOpacity: 0,
            ),
          ),
          'no-exposure': style.copyWith(fields: {PhotoField.camera}),
        },
      };
      final outputs = <String, Object?>{};
      try {
        for (final entry in modes.entries) {
          final r = FrameGeometry.resolve(photo, entry.value).photo;
          expect(r, const ui.Rect.fromLTWH(20, 20, 644, 806));
          final image = await const FrameRenderer().render(
            image: input,
            photo: photo,
            style: entry.value,
          );
          try {
            expect((image.width, image.height), (684, 900));
            final png = (await image.toByteData(
              format: ui.ImageByteFormat.png,
            ))!;
            await File(
              '${root.path}/${entry.key}.png',
            ).writeAsBytes(png.buffer.asUint8List());
            outputs[entry.key] = {
              'canvas': [image.width, image.height],
              'photo': [r.left, r.top, r.width, r.height],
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
          'scope':
              'Installed cover crop plus synthetic avatar, not an original runtime JPEG',
          'outputs': outputs,
        }),
      );
      print('MAT_COVER_32_ROOT ${root.path}'); // ignore: avoid_print
    });
  });
}
