import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/brand_assets.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/collage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const camera = PhotoData(
    path: '/synthetic.jpg',
    width: 360,
    height: 240,
    fields: {
      PhotoField.make: 'NIKON CORPORATION',
      PhotoField.camera: 'NIKON Z8',
      PhotoField.lens: 'NIKKOR Z 35mm',
      PhotoField.focal: '35mm',
      PhotoField.aperture: 'f/2.8',
      PhotoField.shutter: '1/250',
      PhotoField.iso: 'ISO 100',
    },
  );

  test(
    'Every brand asset is bundled and all mappings are referentially intact',
    () {
      expect(BrandCatalog.logos, hasLength(150));
      expect(BrandCatalog.logos.map((x) => x.id).toSet().length, 150);
      expect(BrandCatalog.bodies, hasLength(33));
      for (final brand in BrandCatalog.brands) {
        for (final id in brand.logoIds) {
          expect(BrandCatalog.logoById(id)?.brandId, brand.id, reason: id);
        }
      }
      for (final logo in BrandCatalog.logos) {
        expect(File(logo.assetPath).existsSync(), isTrue, reason: logo.id);
        expect(BrandCatalog.brandById(logo.brandId), isNotNull);
      }
      for (final body in BrandCatalog.bodies) {
        expect(File(body.assetPath).existsSync(), isTrue);
        expect(File(body.thumbnailPath).existsSync(), isTrue);
        final profile = CameraShellProfile.byId(body.templateId)!;
        expect(profile.aspect, closeTo(body.aspect, 1e-8));
        expect(profile.slotLeft, closeTo(body.slotLeft, 1e-8));
        expect(profile.slotTop, closeTo(body.slotTop, 1e-8));
        expect(profile.slotWidth, closeTo(body.slotWidth, 1e-8));
        expect(profile.slotHeight, closeTo(body.slotHeight, 1e-8));
      }
      for (final t in brandWatermarkTemplates) {
        expect(BrandCatalog.logoById(t.defaultLogoId), isNotNull, reason: t.id);
        expect(File(t.thumbnailAsset).existsSync(), isTrue, reason: t.id);
      }
    },
  );

  test('Brand matching has Make priority and safe unknown/model fallbacks', () {
    expect(BrandCatalog.detectBrand('NIKON CORPORATION', 'Z8')?.id, 'nikon');
    expect(BrandCatalog.detectBrand('Canon', 'RICOH GR III')?.id, 'canon');
    expect(BrandCatalog.detectBrand('DJI', 'Hasselblad L2D-20c')?.id, 'dji');
    expect(BrandCatalog.detectBrand(null, 'ILCE-7M3')?.id, 'sony');
    expect(BrandCatalog.detectBrand(null, 'GR IV')?.id, 'ricoh');
    expect(BrandCatalog.detectBrand(null, 'X-T5')?.id, 'fujifilm');
    expect(BrandCatalog.detectBrand('mycanonic camera', 'unknown'), isNull);
    expect(BrandCatalog.detectBrand(null, 'unknown'), isNull);
    expect(FrameTemplate.byId('49').searchText, contains('nikon'));
    expect(FrameTemplate.byId('173').searchText, contains('佳能'));
    expect(
      FrameTemplate.byId('68').brandId,
      isNull,
      reason: 'Unidentified body artwork belongs to the generic filter',
    );
    const noExif = PhotoData(path: '/no-exif.png', width: 360, height: 240);
    final empty = FrameGeometry.resolve(noExif, const FrameStyle());
    final logoOnly = FrameGeometry.resolve(
      noExif,
      const FrameStyle(brandLogoId: 'canon'),
    );
    expect(
      logoOnly.size.height,
      greaterThan(empty.size.height),
      reason: 'A fixed built-in Logo alone must reserve the normal footer',
    );
  });

  test(
    'Brand modes roundtrip schema11 without storing captured EXIF or paths',
    () {
      const base = FrameStyle(templateId: '173');
      expect(BrandAssets.logoFor(camera, base)?.id, 'canon');
      expect(
        BrandAssets.logoFor(
          camera,
          base.copyWith(autoBrandLogo: true),
        )?.brandId,
        'nikon',
      );
      expect(
        BrandAssets.logoFor(camera, base.copyWith(brandLogoId: 'leica'))?.id,
        'leica',
      );
      expect(
        BrandAssets.logoFor(camera, base.copyWith(brandLogoId: 'none')),
        isNull,
      );
      expect(
        BrandAssets.logoFor(camera, base.copyWith(logo: Uint8List(0))),
        isNull,
      );
      for (final mode in [
        base,
        base.copyWith(autoBrandLogo: true),
        base.copyWith(brandLogoId: 'nikon-gold'),
        base.copyWith(brandLogoId: 'none'),
      ]) {
        final restored = FrameStyle.fromJson(mode.toJson());
        expect(restored.brandLogoId, mode.brandLogoId);
        expect(restored.autoBrandLogo, mode.autoBrandLogo);
        expect(restored.toJson()['version'], 11);
        expect(restored.toJson().toString(), isNot(contains('NIKON Z8')));
      }
      expect(
        FrameStyle.fromJson({'template': '01', 'version': 1}).autoBrandLogo,
        isFalse,
      );
      expect(
        FrameStyle.fromJson({
          'template': '173',
          'brandLogoId': '../../private.png',
        }).brandLogoId,
        isNull,
      );
      expect(
        FrameStyle.fromJson({'template': '173', 'brandLogoId': 12}).brandLogoId,
        isNull,
      );
      expect(
        BrandAssets.logoFor(
          const PhotoData(path: 'unknown', width: 50, height: 50),
          base.copyWith(autoBrandLogo: true),
        )?.id,
        'canon',
      );
    },
  );

  test(
    'Brand frame geometry contains all aspect ratios and border toggles',
    () {
      for (final t in [...cameraShellTemplates, ...brandWatermarkTemplates]) {
        for (final size in [
          const ui.Size(360, 240),
          const ui.Size(240, 360),
          const ui.Size(300, 300),
          const ui.Size(6000, 4000),
        ]) {
          final photo = PhotoData(
            path: '/sample',
            width: size.width.toInt(),
            height: size.height.toInt(),
          );
          final style = FrameStyle(templateId: t.id);
          final g = FrameGeometry.resolve(photo, style);
          expect(
            g.photo.width / g.photo.height,
            closeTo(size.width / size.height, 1e-8),
            reason: t.id,
          );
          expect(g.photo.left, greaterThanOrEqualTo(0));
          expect(g.photo.top, greaterThanOrEqualTo(0));
          expect(g.photo.right, lessThanOrEqualTo(g.size.width + 1e-8));
          expect(g.photo.bottom, lessThanOrEqualTo(g.size.height + 1e-8));
          expect(g.supported, isTrue, reason: t.id);
          final bare = FrameGeometry.resolve(
            photo,
            style.copyWith(border: false),
          );
          expect(bare.photo.size, size);
          expect(bare.size, size);
        }
      }
    },
  );

  test(
    'Cold collage caches load per-photo and canvas brands before draw',
    () async {
      const style = FrameStyle(templateId: '46', brandLogoId: 'insta360-217');
      expect(BrandAssets.instance.readyFor(camera, style), isFalse);
      final rec = ui.PictureRecorder();
      Canvas(rec).drawColor(const ui.Color(0xff3c846e), ui.BlendMode.src);
      final pic = rec.endRecording();
      final image = await pic.toImage(360, 240);
      pic.dispose();
      final plan = CollagePlan.resolve(
        count: 2,
        layout: CollageLayout.horizontal,
        gap: .025,
        maxEdge: 600,
      );
      try {
        final result = await const CollageRenderer().preview(
          thumbnails: [image, image],
          photos: [
            for (var i = 0; i < 2; i++)
              CollagePhoto(photo: camera, style: style, palette: const []),
          ],
          plan: plan,
          paper: CollagePaper.white,
          style: style,
          scope: CollageScope.perPhoto,
        );
        result.dispose();
        expect(BrandAssets.instance.readyFor(camera, style), isTrue);
        const canvasStyle = FrameStyle(templateId: '173');
        final assembled = await const CollageRenderer().preview(
          thumbnails: [image, image],
          photos: [
            for (var i = 0; i < 2; i++)
              CollagePhoto(photo: camera, style: style, palette: const []),
          ],
          plan: plan,
          paper: CollagePaper.white,
          style: canvasStyle,
          scope: CollageScope.canvas,
        );
        assembled.dispose();
        expect(
          BrandAssets.instance.readyFor(
            plan.asSource('mat-collage'),
            plan.styleForCanvas(canvasStyle),
          ),
          isTrue,
        );
      } finally {
        image.dispose();
      }
    },
  );

  test(
    'Actual renderer decodes brand Logo and original body, not legacy vectors',
    () async {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      canvas.drawRect(
        const ui.Rect.fromLTWH(0, 0, 360, 240),
        Paint()..color = const ui.Color(0xff3c846e),
      );
      canvas.drawRect(
        const ui.Rect.fromLTWH(80, 60, 150, 120),
        Paint()..color = const ui.Color(0xffe0b470),
      );
      final picture = rec.endRecording();
      final image = await picture.toImage(360, 240);
      picture.dispose();
      final secondRec = ui.PictureRecorder();
      Canvas(secondRec).drawColor(const ui.Color(0xff3450c0), ui.BlendMode.src);
      final secondPic = secondRec.endRecording();
      final second = await secondPic.toImage(240, 360);
      secondPic.dispose();
      const secondData = PhotoData(
        path: '/second-synthetic.png',
        width: 240,
        height: 360,
      );
      final thirdRec = ui.PictureRecorder();
      Canvas(thirdRec).drawColor(const ui.Color(0xffbf5346), ui.BlendMode.src);
      final thirdPic = thirdRec.endRecording();
      final third = await thirdPic.toImage(320, 180);
      thirdPic.dispose();
      const thirdData = PhotoData(
        path: '/third-synthetic.png',
        width: 320,
        height: 180,
      );
      try {
        final circle = await BrandAssets.instance.load(
          BrandCatalog.logoById('hasselblad-7')!.assetPath,
        );
        expect(
          circle.monochrome,
          isFalse,
          reason:
              'Opaque white H inside black disc must not become a flat tint',
        );
        for (final t in [...cameraShellTemplates, ...brandWatermarkTemplates]) {
          final result = await const FrameRenderer().render(
            image: image,
            photo: camera,
            style: FrameStyle(templateId: t.id),
            maxLongEdge: 700,
            secondaryImage: second,
            secondaryPhoto: secondData,
            thirdImage: third,
            thirdPhoto: thirdData,
          );
          expect(result.width, greaterThan(0));
          expect(result.height, greaterThan(0));
          expect(
            BrandAssets.instance.readyFor(camera, FrameStyle(templateId: t.id)),
            isTrue,
          );
          result.dispose();
        }
        final selected = const FrameStyle(templateId: '178');
        final branded = await const FrameRenderer().render(
          image: image,
          photo: camera,
          style: selected,
        );
        final hidden = await const FrameRenderer().render(
          image: image,
          photo: camera,
          style: selected.copyWith(brandLogoId: 'none'),
        );
        try {
          final a = (await branded.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!.buffer.asUint8List();
          final b = (await hidden.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!.buffer.asUint8List();
          var different = 0, red = 0;
          for (var i = 0; i < a.length; i += 4) {
            if (a[i] != b[i] || a[i + 1] != b[i + 1] || a[i + 2] != b[i + 2]) {
              different++;
            }
            if (a[i] > 150 && a[i + 1] < 100 && a[i + 2] < 100) red++;
          }
          expect(different, greaterThan(5));
          expect(red, greaterThan(5));
        } finally {
          branded.dispose();
          hidden.dispose();
        }
      } finally {
        image.dispose();
        second.dispose();
        third.dispose();
      }
    },
  );
}
