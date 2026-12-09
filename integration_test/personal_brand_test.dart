import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:integration_test/integration_test.dart';
// Reuse exact original68 input bytes, not the other test's main() or probes.
import 'brand_dual_bar_test.dart' show inputFixture;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Personal brand native exports and original30 canvas', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('mat-personal-brand-');
      print('MAT_PERSONAL_ROOT ${dir.path}'); // ignore: avoid_print
      final bytes = base64Decode(inputFixture);
      await File('${dir.path}/same-input.jpg').writeAsBytes(bytes);
      final avatar = base64Decode(identityFixture);
      await File(
        '${dir.path}/identity-calibration-only.png',
      ).writeAsBytes(avatar);
      final codec = await ui.instantiateImageCodec(bytes);
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      final rows = <Map<String, Object?>>[];
      try {
        for (final (id, variant) in [
          ('239', 'same-input'),
          ('239', 'hidden-brand'),
          ('239', 'hidden-identity'),
          ('240', 'footer-role'),
          ('241', 'image-role'),
          ('242', 'center-stamp'),
        ]) {
          final photo = PhotoData(
            path: '/same-input.jpg',
            width: id == '239' ? 1314 : 720,
            height: id == '239' ? 876 : 480,
            fields: const {
              PhotoField.make: 'NIKON',
              PhotoField.camera: 'NIKON D5500',
              PhotoField.focal: '35 mm',
              PhotoField.aperture: 'ƒ/4',
              PhotoField.shutter: '1/250 s',
              PhotoField.iso: 'ISO 200',
            },
          );
          final style = FrameStyle(
            templateId: id,
            signature: 'PhotoBy.Studio',
            brandLogoId: variant == 'hidden-brand' ? 'none' : null,
            personalBrand: PersonalBrandOptions(
              avatar: avatar,
              showAvatar: variant != 'hidden-identity',
            ),
          );
          final out = await const FrameRenderer().render(
            image: image,
            photo: photo,
            style: style,
          );
          try {
            final png = (await out.toByteData(format: ui.ImageByteFormat.png))!;
            final path = '${dir.path}/$id-$variant.png';
            await File(path).writeAsBytes(png.buffer.asUint8List());
            if (id == '239') {
              expect(out.width, 1466);
              expect(out.height, 1186);
            }
            final g = FrameGeometry.resolve(photo, style);
            rows.add({
              'template': id,
              'variant': variant,
              'file': path,
              'size': [out.width, out.height],
              'photoRect': [
                g.photo.left,
                g.photo.top,
                g.photo.width,
                g.photo.height,
              ],
              'style': style.toJson(),
              'scope': id == '239'
                  ? 'same-input render at measured original30 canvas; not pixel-complete parity'
                  : 'static-layout diagnostic, no original same-input export',
            });
          } finally {
            out.dispose();
          }
        }
      } finally {
        image.dispose();
      }
      await File('${dir.path}/records.json').writeAsString(jsonEncode(rows));
    });
  });
}

// Calibration-only crop of the original30 exported Leica identity mark. Never
// bundled as a default production identity or used as a private-photo avatar.
const identityFixture =
    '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';
