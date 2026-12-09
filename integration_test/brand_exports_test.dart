import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/brand_assets.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/workspace.dart';
import 'package:hx_water_mark/main.dart';
import 'package:hx_water_mark/platform/photo_platform.dart';
import 'package:integration_test/integration_test.dart';
import 'fixture_data.dart';

class BrandTestPlatform extends MacPhotoPlatform {
  @override
  Future<String?> readPreferences() async => null;
  @override
  Future<void> writePreferences(String json) async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Mac brand templates: original resources, native PNG and UI',
    (tester) async {
      final platform = BrandTestPlatform();
      final temp = await tester.runAsync(
        () => Directory.systemTemp.createTemp('mat-brand-0.19-'),
      );
      expect(temp, isNotNull);
      final auditRoot = temp!.path;
      // ignore: avoid_print
      print('MAT_BRAND_NATIVE_ROOT $auditRoot');
      final output = Directory('$auditRoot/native-exports');
      final records = <Map<String, Object?>>[];
      late String firstInput;
      await tester.runAsync(() async {
        await output.create(recursive: true);
        final inputs = <Map<String, Object?>>[];
        for (final t in brandWatermarkTemplates) {
          // Full-photo overlay covers already contain the original mark.
          // Use the clean hero crop from cover26 for these two diagnostics,
          // otherwise the fixture itself would introduce a duplicate mark.
          final inputCover =
              t.layout == BrandWatermarkLayout.hasselbladInsetMark
              ? '14-1'
              : t.cameraPage ||
                    t.layout == BrandWatermarkLayout.deviceOverlay ||
                    t.layout == BrandWatermarkLayout.centeredBrandStamp ||
                    t.layout == BrandWatermarkLayout.floatingBadge ||
                    t.layout == BrandWatermarkLayout.signatureOverlay ||
                    t.layout == BrandWatermarkLayout.inlineBrandOverlay ||
                    t.layout == BrandWatermarkLayout.moonSignature ||
                    t.referenceCover == '96-1' ||
                    t.referenceCover == '102-1' ||
                    t.referenceCover == '238-1'
              ? (t.cameraPage &&
                        t.layout != BrandWatermarkLayout.ricohMonochrome
                    ? '14-1'
                    : '26-1')
              : t.referenceCover;
          final data = await rootBundle.load(
            BrandCatalog.referenceAsset(inputCover)!,
          );
          final codec = await ui.instantiateImageCodec(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          );
          final cover = (await codec.getNextFrame()).image;
          codec.dispose();
          final rect =
              inputCover == '26-1' &&
                  t.layout == BrandWatermarkLayout.deviceOverlay
              ? [48, 0, 930, 1240]
              : _sourceRects[inputCover]!;
          final rec = ui.PictureRecorder();
          Canvas(rec).drawImageRect(
            cover,
            Rect.fromLTWH(
              rect[0].toDouble(),
              rect[1].toDouble(),
              rect[2].toDouble(),
              rect[3].toDouble(),
            ),
            Rect.fromLTWH(0, 0, rect[2].toDouble(), rect[3].toDouble()),
            Paint(),
          );
          final pic = rec.endRecording();
          final image = await pic.toImage(rect[2], rect[3]);
          pic.dispose();
          if (t.requiresThirdPhoto) {
            for (final (role, y) in [(2, 394.0), (3, 644.0)]) {
              final recorder = ui.PictureRecorder();
              Canvas(recorder).drawImageRect(
                cover,
                Rect.fromLTWH(62, y, 562, 209),
                const Rect.fromLTWH(0, 0, 562, 209),
                Paint(),
              );
              final picture = recorder.endRecording();
              final isolated = await picture.toImage(562, 209);
              picture.dispose();
              try {
                final png = (await isolated.toByteData(
                  format: ui.ImageByteFormat.png,
                ))!;
                await File(
                  '$auditRoot/xpan-$role.png',
                ).writeAsBytes(png.buffer.asUint8List());
              } finally {
                isolated.dispose();
              }
            }
          }
          cover.dispose();
          final path = '$auditRoot/input-${t.referenceCover}.png';
          try {
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            await File(path).writeAsBytes(png!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
          inputs.add({
            'source_cover': t.referenceCover,
            'input_source_cover': inputCover,
            'path': path,
            'width': rect[2],
            'height': rect[3],
          });
        }
        firstInput = inputs.first['path'] as String;
        for (final t in brandWatermarkTemplates) {
          final input = inputs.firstWhere(
            (i) => i['source_cover'] == t.referenceCover,
          );
          final image = await platform.decode(input['path'] as String);
          final photo = PhotoData(
            path: input['path'] as String,
            width: input['width'] as int,
            height: input['height'] as int,
            fields: {
              PhotoField.make: BrandCatalog.brandById(t.brandId)!.englishName,
              PhotoField.camera:
                  '${BrandCatalog.brandById(t.brandId)!.englishName} · DEMO',
              PhotoField.lens: '35mm Lens',
              PhotoField.focal: '35mm',
              PhotoField.aperture: 'f/2.8',
              PhotoField.shutter: '1/250',
              PhotoField.iso: 'ISO 100',
            },
          );
          final actualPalette = await paletteFrom(image);
          final style = FrameStyle(
            templateId: t.id,
            subtitle: t.leicaEditorial ? 'MAT STUDIO' : '',
          );
          final secondInput = t.requiresThirdPhoto
              ? {'path': '$auditRoot/xpan-2.png', 'width': 562, 'height': 209}
              : t.requiresSecondPhoto
              ? inputs.firstWhere((i) => i['source_cover'] == '26-1')
              : null;
          final secondaryImage = secondInput == null
              ? null
              : await platform.decode(secondInput['path'] as String);
          final secondaryPhoto = secondInput == null
              ? null
              : PhotoData(
                  path: secondInput['path'] as String,
                  width: secondInput['width'] as int,
                  height: secondInput['height'] as int,
                );
          final thirdPhoto = t.requiresThirdPhoto
              ? PhotoData(
                  path: '$auditRoot/xpan-3.png',
                  width: 562,
                  height: 209,
                )
              : null;
          final thirdImage = thirdPhoto == null
              ? null
              : await platform.decode(thirdPhoto.path);
          final result = await const FrameRenderer().render(
            image: image,
            photo: photo,
            style: style,
            maxLongEdge: 1000,
            palette: actualPalette,
            secondaryImage: secondaryImage,
            secondaryPhoto: secondaryPhoto,
            thirdPhoto: thirdPhoto,
            thirdImage: thirdImage,
          );
          try {
            final path = await platform.write(
              image: result,
              photo: photo,
              options: ExportOptions(
                directory: output.path,
                format: OutputFormat.png,
                preserve: false,
                filenameStem: '${t.id}-${t.referenceCover}',
              ),
            );
            final actual = await platform.inspect(path);
            expect(actual.width, result.width);
            expect(actual.height, result.height);
            expect(actual.fields[PhotoField.make], isNull);
            if (t.layout == BrandWatermarkLayout.sonyMidAutumnBar) {
              final variantDir = await Directory(
                '$auditRoot/theme-variants',
              ).create();
              for (final icon in [FestiveIcon.fullMoon, FestiveIcon.none]) {
                final variant = await const FrameRenderer().render(
                  image: image,
                  photo: photo,
                  style: style.copyWith(festiveIcon: icon),
                  maxLongEdge: 1000,
                );
                try {
                  final output = await platform.write(
                    image: variant,
                    photo: photo,
                    options: ExportOptions(
                      directory: variantDir.path,
                      format: OutputFormat.png,
                      filenameStem: '248-${icon.name}',
                      preserve: false,
                    ),
                  );
                  final readback = await platform.inspect(output);
                  expect(
                    (readback.width, readback.height),
                    (actual.width, actual.height),
                  );
                } finally {
                  variant.dispose();
                }
              }
            }
            if (t.layout == BrandWatermarkLayout.hasselbladInsetMark) {
              final variantDir = await Directory(
                '$auditRoot/inset-variants',
              ).create();
              final variant = await const FrameRenderer().render(
                image: image,
                photo: photo,
                style: style.copyWith(insetExposure: true),
                maxLongEdge: 1000,
              );
              try {
                final file = await platform.write(
                  image: variant,
                  photo: photo,
                  options: ExportOptions(
                    directory: variantDir.path,
                    format: OutputFormat.png,
                    filenameStem: '229-100-1-exposure',
                    preserve: false,
                  ),
                );
                final readback = await platform.inspect(file);
                expect(
                  (readback.width, readback.height),
                  (actual.width, actual.height),
                );
              } finally {
                variant.dispose();
              }
            }
            records.add({
              'template': t.id,
              'name': t.name,
              'source_cover': t.referenceCover,
              'input_source_cover': input['input_source_cover'],
              'secondary_input': secondaryPhoto?.path,
              'third_input': thirdPhoto?.path,
              'file': path,
              'size': [actual.width, actual.height],
              'scope':
                  'actual native Mat render from diagnostic reference crop; sample metadata, not PhotoBy same-input export',
            });
          } finally {
            result.dispose();
            image.dispose();
            secondaryImage?.dispose();
            thirdImage?.dispose();
          }
        }
        final input = inputs.firstWhere((i) => i['source_cover'] == '14-1');
        final photo = PhotoData(
          path: input['path'] as String,
          width: input['width'] as int,
          height: input['height'] as int,
        );
        final image = await platform.decode(photo.path);
        try {
          for (final body in BrandCatalog.bodies) {
            final style = FrameStyle(
              templateId: body.templateId,
              watermark: false,
            );
            final result = await const FrameRenderer().render(
              image: image,
              photo: photo,
              style: style,
              maxLongEdge: 800,
            );
            try {
              final path = await platform.write(
                image: result,
                photo: photo,
                options: ExportOptions(
                  directory: output.path,
                  format: OutputFormat.png,
                  preserve: false,
                  filenameStem: 'body-${body.templateId}',
                ),
              );
              expect(BrandAssets.instance.bitmap(body.assetPath), isNotNull);
              final actual = await platform.inspect(path);
              expect(actual.width, result.width);
              expect(actual.height, result.height);
              records.add({
                'template': body.templateId,
                'name': body.name,
                'file': path,
                'size': [actual.width, actual.height],
                'scope':
                    'original packaged body artwork + unchanged photo aspect; contain/no-crop Mat policy',
              });
            } finally {
              result.dispose();
            }
          }
        } finally {
          image.dispose();
        }
        await File(
          '$auditRoot/native-exports.json',
        ).writeAsString(const JsonEncoder.withIndent('  ').convert(records));
      });
      if (records.length !=
          brandWatermarkTemplates.length + BrandCatalog.bodies.length) {
        return;
      }
      final work = Workspace(platform);
      await tester.runAsync(() async {
        final tagged = File('$auditRoot/tagged-primary.jpg');
        await tagged.writeAsBytes(base64Decode(fixtures['lake-exif.jpg']!));
        await work.import([tagged.path, firstInput]);
        expect(work.photos.length, 2);
        final primary = work.photos.first;
        expect(primary.source.fields[PhotoField.make], isNotEmpty);
        work.useTemplate('224');
        work.setBrandSecondary(work.photos.last);
        final dir = await Directory('$auditRoot/workspace-pair').create();
        final result = await work.export(
          [primary],
          ExportOptions(
            directory: dir.path,
            format: OutputFormat.jpeg,
            preserve: true,
            maxLongEdge: 1400,
          ),
        );
        expect(result.failures, isEmpty);
        expect(result.files, hasLength(1));
        final actual = await platform.inspect(result.files.single);
        expect(
          actual.fields[PhotoField.make],
          isNull,
          reason: 'A two-source composition must not inherit the primary EXIF',
        );
        final geometry = FrameGeometry.resolve(
          primary.displayed,
          work.style,
          secondaryPhoto: work.photos.last.displayed,
        );
        final size = geometry.outputSize(1400);
        expect(
          (actual.width, actual.height),
          (size.width.toInt(), size.height.toInt()),
        );
        await File('$auditRoot/workspace-pair-evidence.json').writeAsString(
          jsonEncode({
            'file': result.files.single,
            'primary': primary.source.path,
            'secondary': work.photos.last.source.path,
            'sourceMake': primary.source.fields[PhotoField.make],
            'outputMake': actual.fields[PhotoField.make],
            'size': [actual.width, actual.height],
            'note':
                'Real Workspace import/select/export via Mac ImageIO; preserve=true input intentionally suppressed for pair',
          }),
        );
        await work.import(['$auditRoot/xpan-2.png', '$auditRoot/xpan-3.png']);
        expect(work.photos.length, 4);
        work.select(0);
        work.useTemplate('246');
        expect(work.canExport, isFalse);
        final middle = work.photos[2], bottom = work.photos[3];
        work.setBrandSecondary(middle);
        work.setBrandThird(bottom);
        expect(work.canExport, isTrue);
        final xpanDir = await Directory('$auditRoot/workspace-xpan').create();
        final options = ExportOptions(
          directory: xpanDir.path,
          format: OutputFormat.jpeg,
          preserve: true,
          maxLongEdge: 1000,
        );
        final xpan = await work.export([primary], options);
        expect(xpan.failures, isEmpty);
        expect(xpan.files, hasLength(1));
        final actualXpan = await platform.inspect(xpan.files.single);
        expect(actualXpan.fields[PhotoField.make], isNull);
        final xpanGeom = FrameGeometry.resolve(
          primary.displayed,
          work.style,
          secondaryPhoto: middle.displayed,
          thirdPhoto: bottom.displayed,
        );
        final xpanSize = xpanGeom.outputSize(1000);
        expect(
          (actualXpan.width, actualXpan.height),
          (xpanSize.width.toInt(), xpanSize.height.toInt()),
        );
        await File('$auditRoot/workspace-xpan-evidence.json').writeAsString(
          jsonEncode({
            'file': xpan.files.single,
            'primary': primary.source.path,
            'middle': middle.source.path,
            'bottom': bottom.source.path,
            'size': [actualXpan.width, actualXpan.height],
            'sourceMake': primary.source.fields[PhotoField.make],
            'outputMake': actualXpan.fields[PhotoField.make],
            'note':
                'Distinct files through real Workspace export, preserve=true still strips single-source metadata',
          }),
        );
      });
      work.setView(WorkspaceView.templates);
      work.useTemplate('224');
      const key = Key('brand-native-screen');
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: LuokuanApp(work: work, systemIntegration: false),
        ),
      );
      for (final appearance in [Appearance.light, Appearance.dark]) {
        work.setAppearance(appearance);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(key),
        );
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          try {
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            await File(
              '$auditRoot/ui-pair-${appearance.name}.png',
            ).writeAsBytes(data!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }
      work.useTemplate('246');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(key),
        );
        final image = await boundary.toImage(pixelRatio: 1);
        try {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!;
          await File(
            '$auditRoot/ui-xpan.png',
          ).writeAsBytes(data.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
      work.useTemplate('177');
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(key),
        );
        final image = await boundary.toImage(pixelRatio: 1);
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '$auditRoot/ui-standard.png',
          ).writeAsBytes(data!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
      await tester.pumpWidget(const SizedBox());
      work.dispose();
      expect(
        records.length,
        brandWatermarkTemplates.length + BrandCatalog.bodies.length,
      );
      // ignore: avoid_print
      print('MAT_BRAND_NATIVE_OUTPUTS ${records.length}');
      // ignore: avoid_print
      print('MAT_BRAND_LAYOUTS ${brandWatermarkTemplates.length}');
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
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
