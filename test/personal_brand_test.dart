import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/brand_assets.dart';
import 'package:hx_water_mark/core/workspace.dart';
import 'package:hx_water_mark/ui/inspector.dart';
import 'package:hx_water_mark/ui/desk_theme.dart';
import 'widget_test.dart' show TestPhotos;

Future<Uint8List> identityPng() async {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawColor(const Color(0xffff0000), BlendMode.src);
  final pic = rec.endRecording();
  final im = await pic.toImage(40, 40);
  pic.dispose();
  try {
    final b = (await im.toByteData(format: ui.ImageByteFormat.png))!;
    return b.buffer.asUint8List();
  } finally {
    im.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Personal role controls survive per-photo override in narrow themes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(980, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final w = Workspace(TestPhotos());
      await tester.runAsync(() => w.import(['/horizontal.jpg']));
      for (final dark in [false, true]) {
        for (final id in ['239', '240', '241']) {
          w.setStyle(const FrameStyle(templateId: '01'));
          w.current!.templateOverride = id;
          await tester.pumpWidget(
            MaterialApp(
              theme: DeskColors(dark).theme,
              home: Scaffold(
                body: Align(
                  alignment: Alignment.centerRight,
                  child: AnimatedBuilder(
                    animation: w,
                    builder: (context, _) => Inspector(work: w, width: 204),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('导入头像／身份图'), findsOneWidget);
          final controls = find.text('身份水印透明度');
          await tester.ensureVisible(controls);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$id/$dark');
        }
      }
      await tester.pumpWidget(const SizedBox());
      w.dispose();
    },
  );
  test(
    'Personal identity serializes PNG independently, clamps controls and keeps old styles',
    () async {
      final bytes = await identityPng();
      final s = FrameStyle(
        templateId: '239',
        brandLogoId: 'nikon',
        personalBrand: PersonalBrandOptions(
          avatar: bytes,
          identityOpacity: .4,
          cornerRadius: .08,
          shadow: 0,
        ),
      );
      final restored = FrameStyle.fromJson(s.toJson());
      expect(restored.toJson()['version'], 13);
      expect(restored.personalBrand.avatar, orderedEquals(bytes));
      expect(restored.brandLogoId, 'nikon');
      expect(restored.personalBrand.cornerRadius, .08);
      final cleared = restored.copyWith(
        personalBrand: restored.personalBrand.copyWith(clearAvatar: true),
      );
      expect(cleared.personalBrand.avatar, isNull);
      expect(cleared.brandLogoId, 'nikon');
      expect(const FrameStyle(templateId: '173').toJson()['version'], 11);
      expect(
        FrameStyle.fromJson({
          'template': '173',
          'version': 11,
        }).personalBrand.isDefault,
        isTrue,
      );
      final bad = PersonalBrandOptions.fromJson({
        'identityOpacity': double.nan,
        'cornerRadius': 3,
        'shadow': -1,
      });
      expect(bad.identityOpacity, 1);
      expect(bad.cornerRadius, .15);
      expect(bad.shadow, 0);
      for (final path in ['/tmp/avatar.png', 'https://host/avatar.png']) {
        expect(
          () => PersonalBrandOptions.fromJson({'avatarPng': path}),
          throwsFormatException,
        );
      }
    },
  );
  test(
    'Personal layouts have explicit measured bounds and default EXIF branding',
    () {
      const p = PhotoData(
        path: '/same',
        width: 1314,
        height: 876,
        fields: {PhotoField.make: 'NIKON', PhotoField.camera: 'NIKON D5500'},
      );
      final g = FrameGeometry.resolve(p, const FrameStyle(templateId: '239'));
      // Ratios measured on the app's own in-app preview (canvas 1052x1678,
      // photo 864x1285 at 94,176), which is the runtime geometry.
      expect(g.size, const Size(1504, 1274));
      expect(g.photo, const Rect.fromLTWH(95, 178, 1314, 876));
      expect(
        BrandAssets.logoFor(p, const FrameStyle(templateId: '239'))?.id,
        'nikon',
      );
      expect(
        BrandAssets.logoFor(
          p,
          const FrameStyle(templateId: '239', brandLogoId: 'leica'),
        )?.id,
        'leica',
      );
      expect(
        BrandAssets.logoFor(
          p,
          const FrameStyle(templateId: '239', brandLogoId: 'none'),
        ),
        isNull,
      );
      for (final (id, w, h, size) in [
        ('240', 644, 806, const Size(684, 900)),
        ('241', 644, 968, const Size(684, 1080)),
      ]) {
        final f = FrameGeometry.resolve(
          PhotoData(path: '/x', width: w, height: h),
          FrameStyle(templateId: id),
        );
        expect(f.size, size);
      }
    },
  );
  test(
    '33-1 landscape separates the in-photo identity from the device footer',
    () async {
      const p = PhotoData(
        path: '/synthetic.jpg',
        width: 360,
        height: 240,
        fields: {
          PhotoField.make: 'NIKON',
          PhotoField.camera: 'NIKON D5500',
          PhotoField.iso: 'ISO 200',
        },
      );
      final avatar = await identityPng();
      final style = FrameStyle(
        templateId: '241',
        signature: 'Camera Studio',
        personalBrand: PersonalBrandOptions(avatar: avatar),
      );
      final g = FrameGeometry.resolve(p, style);
      expect(g.size, const Size(368, 261));
      expect(g.photo, const Rect.fromLTWH(4, 4, 360, 240));
      expect(BrandAssets.logoFor(p, style)?.id, 'nikon');
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xff204060), BlendMode.src);
      final picture = recorder.endRecording();
      final input = await picture.toImage(p.width, p.height);
      picture.dispose();
      Future<({int avatar, int name, int device})> pixels(FrameStyle st) async {
        final frame = await const FrameRenderer().render(
          image: input,
          photo: p,
          style: st,
        );
        try {
          final b = (await frame.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          expect(b.getUint8((180 + 80 * frame.width) * 4), 0x20);
          var red = 0, white = 0, black = 0;
          for (var y = 224; y < 261; y++) {
            for (var x = 20; x < 348; x++) {
              final i = (x + y * frame.width) * 4;
              final r = b.getUint8(i),
                  g = b.getUint8(i + 1),
                  b1 = b.getUint8(i + 2);
              if (y < 244) {
                if (r > 200 && g < 70 && b1 < 70) red++;
                if (r > 210 && g > 210 && b1 > 210) white++;
              } else if (r < 170 && g < 170 && b1 < 170) {
                black++;
              }
            }
          }
          return (avatar: red, name: white, device: black);
        } finally {
          frame.dispose();
        }
      }

      try {
        final full = await pixels(style);
        final noIdentity = await pixels(
          style.copyWith(
            personalBrand: PersonalBrandOptions(
              avatar: avatar,
              identityOpacity: 0,
            ),
          ),
        );
        final noBrand = await pixels(style.copyWith(brandLogoId: 'none'));
        final noFooter = await pixels(
          style.copyWith(brandLogoId: 'none', fields: {PhotoField.iso}),
        );
        expect(full.avatar, greaterThan(50));
        expect(full.name, greaterThan(30));
        expect(full.device, greaterThan(30));
        expect(noIdentity, (avatar: 0, name: 0, device: full.device));
        expect(noBrand.avatar, full.avatar);
        expect(noBrand.name, full.name);
        expect(noBrand.device, greaterThan(30));
        expect(noFooter, (avatar: full.avatar, name: full.name, device: 0));
      } finally {
        input.dispose();
      }
    },
  );
  test(
    '32-1 footer leaves name, camera badge and exposure independently visible',
    () async {
      const photo = PhotoData(
        path: '/fixture.jpg',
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
      const style = FrameStyle(templateId: '240', signature: 'Studio');
      final rec = ui.PictureRecorder();
      Canvas(rec).drawColor(const Color(0xff284766), BlendMode.src);
      final picture = rec.endRecording();
      final input = await picture.toImage(photo.width, photo.height);
      picture.dispose();
      Future<({int identity, int label, int logo, int exposure})> ink(
        FrameStyle s,
      ) async {
        final image = await const FrameRenderer().render(
          image: input,
          photo: photo,
          style: s,
        );
        try {
          expect((image.width, image.height), (684, 900));
          final raw = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          int count(int x0, int x1, {bool red = false}) =>
              Iterable<int>.generate(50, (i) => i + 838).fold(0, (sum, y) {
                for (var x = x0; x < x1; x++) {
                  final i = (y * image.width + x) * 4;
                  final r = raw.getUint8(i),
                      g = raw.getUint8(i + 1),
                      b = raw.getUint8(i + 2);
                  final visible = red
                      ? r > 150 && g < 85 && b < 85
                      : r < 160 && g < 160 && b < 160;
                  if (visible) sum++;
                }
                return sum;
              });
          return (
            identity: count(25, 285),
            label: count(322, 425),
            logo: count(438, 480, red: true),
            exposure: count(510, 664),
          );
        } finally {
          image.dispose();
        }
      }

      try {
        final full = await ink(style);
        expect(full.identity, greaterThan(30));
        expect(full.label, greaterThan(30));
        expect(full.logo, greaterThan(30));
        expect(full.exposure, greaterThan(30));
        final hiddenBrand = await ink(style.copyWith(brandLogoId: 'none'));
        expect(hiddenBrand, (
          identity: full.identity,
          label: full.label,
          logo: 0,
          exposure: full.exposure,
        ));
        final hiddenIdentity = await ink(
          style.copyWith(
            personalBrand: const PersonalBrandOptions(identityOpacity: 0),
          ),
        );
        expect(hiddenIdentity, (
          identity: 0,
          label: full.label,
          logo: full.logo,
          exposure: full.exposure,
        ));
        final hiddenExposure = await ink(
          style.copyWith(fields: {PhotoField.camera}),
        );
        expect(hiddenExposure, (
          identity: full.identity,
          label: full.label,
          logo: full.logo,
          exposure: 0,
        ));
      } finally {
        input.dispose();
      }
    },
  );
  test(
    'Identity remains when camera mark hidden; circular cropping and warm cache render',
    () async {
      final bytes = await identityPng();
      const p = PhotoData(path: '/synthetic', width: 300, height: 200);
      final s = FrameStyle(
        templateId: '239',
        signature: 'Mat',
        brandLogoId: 'none',
        personalBrand: PersonalBrandOptions(avatar: bytes),
      );
      expect(BrandAssets.instance.readyFor(p, s), isFalse);
      final rec = ui.PictureRecorder();
      Canvas(rec).drawColor(const Color(0xff103080), BlendMode.src);
      final pic = rec.endRecording();
      final input = await pic.toImage(300, 200);
      pic.dispose();
      try {
        for (var n = 0; n < 2; n++) {
          final out = await const FrameRenderer().render(
            image: input,
            photo: p,
            style: s,
          );
          try {
            expect(BrandAssets.instance.readyFor(p, s), isTrue);
            final rgba = (await out.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            var reds = 0;
            final top = FrameGeometry.resolve(p, s).photo.top.round();
            for (var y = 0; y < top; y++) {
              for (var x = 0; x < out.width; x++) {
                final i = (y * out.width + x) * 4;
                if (rgba.getUint8(i) > 200 && rgba.getUint8(i + 1) < 30) reds++;
              }
            }
            expect(reds, greaterThan(10));
            // Top band grew with the runtime-measured 30-1 ratios; 210 red
            // pixels is still just the small Leica badge, not a flood.
            expect(reds, lessThan(400));
          } finally {
            out.dispose();
          }
        }
        expect(
          BrandAssets.instance.avatarFor(s.copyWith(watermark: false)),
          isNull,
        );
        expect(
          BrandAssets.instance.avatarFor(
            s.copyWith(
              personalBrand: s.personalBrand.copyWith(showAvatar: false),
            ),
          ),
          isNull,
        );
      } finally {
        input.dispose();
      }
    },
  );
}
