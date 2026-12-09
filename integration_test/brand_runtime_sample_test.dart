import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/platform/photo_platform.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const fixture = String.fromEnvironment('MAT_RUNTIME_FIXTURE_BASE64');
  const ref = String.fromEnvironment(
    'MAT_RUNTIME_REFERENCE',
    defaultValue: '98-1',
  );
  const expectedHeight = int.fromEnvironment(
    'MAT_RUNTIME_HEIGHT',
    defaultValue: 0,
  );
  const baseline = bool.fromEnvironment('MAT_RUNTIME_BEFORE');
  const avatarBase64 = String.fromEnvironment('MAT_RUNTIME_AVATAR_BASE64');
  testWidgets(
    'Render PhotoBy $ref comparison fixture with native EXIF',
    (tester) async {
      await tester.runAsync(() async {
        final (
          id,
          title,
          sub,
          photoRect,
          canvasWidth,
          canvasHeight,
        ) = switch (ref) {
          '28-1' => (
            '183',
            'Hasselblad X1D II 50C',
            '',
            const ui.Rect.fromLTWH(0, 0, 1440, 960),
            1440,
            1048,
          ),
          '29-1' => (
            '184',
            'Hasselblad CFV2',
            '',
            const ui.Rect.fromLTWH(14, 14, 1438, 959),
            1466,
            1106,
          ),
          '33-1' => (
            '241',
            'PhotoBy.Studio',
            '',
            baseline
                ? const ui.Rect.fromLTWH(30, 30, 1438, 959)
                : const ui.Rect.fromLTWH(14, 14, 1438, 959),
            baseline ? 1498 : 1466,
            baseline ? 1126 : 1042,
          ),
          '98-1' => (
            '186',
            'Hasselblad X2D',
            '天津',
            const ui.Rect.fromLTWH(0, 0, 1440, 960),
            1440,
            1034,
          ),
          _ => throw ArgumentError.value(ref, 'MAT_RUNTIME_REFERENCE'),
        };
        final dir = await Directory.systemTemp.createTemp('mat-runtime-$ref-');
        final bytes = base64Decode(fixture);
        final path = '${dir.path}/same-input.jpg';
        await File(path).writeAsBytes(bytes);
        final native = await const MacPhotoPlatform().inspect(path);
        expect((native.width, native.height), (720, 480));
        final codec = await ui.instantiateImageCodec(bytes);
        final image = (await codec.getNextFrame()).image;
        codec.dispose();
        final data = PhotoData(
          path: path,
          // Match the reference photo area in the comparison only.
          // This does not change Mat's regular export sizing.
          width: photoRect.width.toInt(),
          height: photoRect.height.toInt(),
          fields: native.fields,
        );
        if (ref == '33-1') {
          expect(
            avatarBase64,
            isNotEmpty,
            reason: 'Explicit calibration-only crop',
          );
        }
        final avatar = avatarBase64.isEmpty ? null : base64Decode(avatarBase64);
        final personal = PersonalBrandOptions(avatar: avatar);
        final outputs = <String, Object?>{};
        try {
          for (final (name, style) in [
            ('default', FrameStyle(templateId: id)),
            (
              'custom',
              FrameStyle(
                templateId: id,
                signature: title,
                subtitle: sub,
                personalBrand: personal,
              ),
            ),
            if (ref == '28-1' || ref == '29-1') ...[
              (
                'lens',
                FrameStyle(
                  templateId: id,
                  signature: title,
                  fields: const {PhotoField.camera, PhotoField.lens},
                ),
              ),
              (
                'no-logo',
                FrameStyle(
                  templateId: id,
                  signature: title,
                  brandLogoId: 'none',
                ),
              ),
            ],
            if (ref == '33-1') ...[
              (
                'no-logo',
                FrameStyle(
                  templateId: id,
                  signature: title,
                  brandLogoId: 'none',
                  personalBrand: personal,
                ),
              ),
              (
                'no-avatar',
                FrameStyle(
                  templateId: id,
                  signature: title,
                  personalBrand: PersonalBrandOptions(
                    avatar: avatar,
                    showAvatar: false,
                  ),
                ),
              ),
              (
                'no-identity',
                FrameStyle(
                  templateId: id,
                  signature: title,
                  personalBrand: PersonalBrandOptions(
                    avatar: avatar,
                    identityOpacity: 0,
                  ),
                ),
              ),
            ],
          ]) {
            final geometry = FrameGeometry.resolve(data, style);
            expect(geometry.photo, photoRect);
            final frame = await const FrameRenderer().render(
              image: image,
              photo: data,
              style: style,
            );
            try {
              expect(
                (frame.width, frame.height),
                (
                  canvasWidth,
                  expectedHeight == 0 ? canvasHeight : expectedHeight,
                ),
              );
              final encoded = (await frame.toByteData(
                format: ui.ImageByteFormat.png,
              ))!;
              await File(
                '${dir.path}/$name.png',
              ).writeAsBytes(encoded.buffer.asUint8List());
              outputs[name] = {
                'canvas': [frame.width, frame.height],
                'photo': [
                  geometry.photo.left,
                  geometry.photo.top,
                  geometry.photo.width,
                  geometry.photo.height,
                ],
              };
            } finally {
              frame.dispose();
            }
          }
        } finally {
          image.dispose();
        }
        await File('${dir.path}/record.json').writeAsString(
          const JsonEncoder.withIndent('  ').convert({
            'inputFields': native.fields.map(
              (key, value) => MapEntry(key.name, value),
            ),
            'outputs': outputs,
          }),
        );
        final label = ref.split('-').first;
        print('MAT_RUNTIME_${label}_ROOT ${dir.path}'); // ignore: avoid_print
      });
    },
    skip: fixture.isEmpty,
  );
}
