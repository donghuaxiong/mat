import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hx_water_mark/core/collage.dart';
import 'package:hx_water_mark/core/export_variant.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/preset_exchange.dart';
import 'package:hx_water_mark/core/watermark_tokens.dart';
import 'package:hx_water_mark/core/workspace.dart';
import 'package:hx_water_mark/platform/photo_platform.dart';

import 'fixture_data.dart';

/// Keep this suite's preferences in its own fixture folder, never the user's
/// real Mat preferences. Photo inspection/decoding/encoding remain native.
class FeaturePlatform extends MacPhotoPlatform {
  FeaturePlatform(this.folder);
  final Directory folder;
  int preferenceWrites = 0;
  File get prefs => File('${folder.path}/test-preferences.json');
  @override
  Future<String?> readPreferences() async =>
      await prefs.exists() ? prefs.readAsString() : null;
  @override
  Future<void> writePreferences(String json) async {
    preferenceWrites++;
    await prefs.writeAsString(json, flush: true);
  }

  @override
  Future<String?> chooseLogo() async => '${folder.path}/signature.png';
}

void expectNoCaptureFields(PhotoData photo) {
  expect(
    photo.fields.keys.every(
      (f) => f == PhotoField.pixelSize || f == PhotoField.orientation,
    ),
    isTrue,
  );
  expect(photo.fields[PhotoField.pixelSize], isNotEmpty);
  expect(photo.fields[PhotoField.orientation], anyOf(isNull, '1'));
}

Future<void> verifyDecodeBranches(
  MacPhotoPlatform platform,
  Directory root,
  PhotoData source,
) async {
  final target = await Directory('${root.path}/decode-parity').create();
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawColor(const ui.Color(0x00000000), ui.BlendMode.src);
  canvas.drawRect(
    const ui.Rect.fromLTWH(100, 100, 2000, 1800),
    ui.Paint()..color = const ui.Color(0x80804020),
  );
  canvas.drawRect(
    const ui.Rect.fromLTWH(800, 600, 300, 700),
    ui.Paint()..color = const ui.Color(0xffff8030),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(2200, 2000);
  picture.dispose();
  final String path;
  try {
    path = await platform.write(
      image: image,
      photo: source,
      options: ExportOptions(
        directory: target.path,
        format: OutputFormat.png,
        preserve: false,
        filenameStem: 'transparent-4mp',
      ),
    );
  } finally {
    image.dispose();
  }
  const channel = MethodChannel('com.hxwatermark/photos');
  final inline = (await channel.invokeMapMethod<String, dynamic>('decode', {
    'path': path,
  }))!;
  expect(inline['pixels'], isA<Uint8List>());
  final scratch = await Directory.systemTemp.createTemp('hx-decode-');
  try {
    final backed = (await channel.invokeMapMethod<String, dynamic>('decode', {
      'path': path,
      'scratch': scratch.path,
    }))!;
    expect(
      backed['fileBacked'],
      isTrue,
      reason:
          'Exercise the >16MiB native scratch branch, not the inline fallback',
    );
    expect(backed.containsKey('pixels'), isFalse);
    expect(
      await File('${scratch.path}/pixels.rgba').readAsBytes(),
      orderedEquals(inline['pixels'] as Uint8List),
    );
  } finally {
    await scratch.delete(recursive: true);
  }
  final decoded = await platform.decode(path);
  try {
    final raw = (await decoded.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    expect((decoded.width, decoded.height), (2200, 2000));
    expect(
      raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes),
      orderedEquals(inline['pixels'] as Uint8List),
    );
    expect(raw.getUint8(3), 0);
    final alpha = raw.getUint8(((200 * decoded.width + 200) * 4) + 3);
    expect(alpha, inInclusiveRange(127, 129));
  } finally {
    decoded.dispose();
  }
}

Future<void> verifyFinishingVariants(
  MacPhotoPlatform platform,
  Directory root,
  PhotoData photo,
  List<ui.Color> palette,
  List<Map<String, Object?>> manifest,
) async {
  final directory = await Directory('${root.path}/variants').create();
  final source = await platform.decode(photo.path);
  final cases = <(String, String, RecipeOptions)>[
    (
      'annual-title',
      '165',
      const RecipeOptions(
        finishing: RecipeFinishing(
          annualDisplay: AnnualDisplay.titleFirst,
          dateLanguage: DateLanguage.chinese,
          annualY: .78,
        ),
      ),
    ),
    (
      'annual-number',
      '165',
      const RecipeOptions(
        finishing: RecipeFinishing(annualDisplay: AnnualDisplay.numberOnly),
      ),
    ),
    (
      'card-vertical',
      '162',
      const RecipeOptions(finishing: RecipeFinishing(verticalCard: true)),
    ),
    (
      'badge-bottom',
      '82',
      const RecipeOptions(
        badge: RecipeBadge.laurels,
        finishing: RecipeFinishing(
          badgeRegion: BadgeRegion.bottom,
          badgeCount: 2,
        ),
      ),
    ),
    (
      'badge-side',
      '83',
      const RecipeOptions(
        badge: RecipeBadge.medal,
        finishing: RecipeFinishing(
          badgeRegion: BadgeRegion.left,
          badgePosition: .8,
        ),
      ),
    ),
    (
      'two-parameter-zones',
      '142',
      const RecipeOptions(
        badge: RecipeBadge.laurels,
        finishing: RecipeFinishing(
          badgeRegion: BadgeRegion.top,
          badgeAnchor: RecipeAnchor.right,
          secondaryFields: [PhotoField.iso, PhotoField.camera],
        ),
      ),
    ),
    (
      'red-strip',
      '141',
      const RecipeOptions(
        finishing: RecipeFinishing(
          footerStrip: true,
          stripAtPhoto: true,
          stripText: '{{camera}} · {{iso}}',
        ),
      ),
    ),
    (
      'paper-foot',
      '161',
      const RecipeOptions(
        finishing: RecipeFinishing(caption: CaptionRegion.bottom),
      ),
    ),
    (
      'calendar',
      '144',
      const RecipeOptions(
        finishing: RecipeFinishing(
          calendarBackdrop: false,
          calendarMonthName: true,
          calendarInk: CalendarInk.light,
        ),
      ),
    ),
    (
      'rounded-swatches',
      '91',
      const RecipeOptions(finishing: RecipeFinishing(roundedSwatches: true)),
    ),
    (
      'independent-footer',
      '100',
      const RecipeOptions(
        mirror: true,
        finishing: RecipeFinishing(
          footerAlign: RecipeAnchor.right,
          footerPosition: .8,
        ),
      ),
    ),
    (
      'independent-columns',
      '131',
      const RecipeOptions(
        finishing: RecipeFinishing(
          customSplit: true,
          leftText: '{{camera}}',
          rightText: '{{iso}}',
        ),
      ),
    ),
    (
      'vertical-signature',
      '163',
      const RecipeOptions(
        finishing: RecipeFinishing(verticalAnchor: RecipeAnchor.right),
      ),
    ),
  ];
  try {
    for (final (tag, id, options) in cases) {
      final style = resolveWatermarkTokens(
        FrameStyle(
          templateId: id,
          signature: 'Mat 年度手记',
          subtitle: 'Synthetic memory',
          recipeOptions: options,
        ),
        photo,
        1,
      );
      final geometry = FrameGeometry.resolve(photo, style);
      final image = await const FrameRenderer().render(
        image: source,
        photo: photo,
        style: style,
        palette: palette,
      );
      try {
        final path = await platform.write(
          image: image,
          photo: photo,
          options: ExportOptions(
            directory: directory.path,
            format: OutputFormat.png,
            preserve: false,
            filenameStem: tag,
          ),
        );
        final result = await platform.inspect(path);
        expect(
          (result.width, result.height),
          (geometry.size.width.toInt(), geometry.size.height.toInt()),
        );
        manifest.add({
          'path': path,
          'width': result.width,
          'height': result.height,
          'format': 'png',
        });
      } finally {
        image.dispose();
      }
    }
  } finally {
    source.dispose();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Native extended workflows: template exchange, snapshots, formats, collage and decode parity',
    (tester) async {
      await tester.runAsync(() async {
        final root = await Directory.systemTemp.createTemp('mat-feature-qa-');
        for (final entry in fixtures.entries) {
          await File(
            '${root.path}/${entry.key}',
          ).writeAsBytes(base64Decode(entry.value));
        }
        final platform = FeaturePlatform(root);
        final work = Workspace(platform);
        final output = await Directory('${root.path}/multi').create();
        final manifests = <Map<String, Object?>>[];
        final input = [
          'lake-exif.jpg',
          'orientation-6.jpg',
          'native.heic',
          'without-exif.png',
        ];
        final originals = <String, List<int>>{
          for (final f in input) f: await File('${root.path}/$f').readAsBytes(),
        };
        try {
          await work.import([for (final f in input) '${root.path}/$f']);
          expect(work.photos, hasLength(4));
          await work.pickLogo();
          expect(work.logo, isNotNull);
          work.editCurrent(PhotoField.iso, 'ISO 500');
          work.markBatch(false);
          work.toggleMarked(work.photos[0]);
          work.toggleMarked(work.photos[2]);
          work.syncCurrent(
            text: false,
            position: false,
            fields: true,
            markedOnly: true,
          );
          expect(work.photos[2].displayed.fields[PhotoField.iso], 'ISO 500');
          expect(work.photos[2].source.fields[PhotoField.iso], 'ISO 640');
          expect(work.photos[1].displayed.fields[PhotoField.iso], 'ISO 200');
          work.setStyle(
            work.style.copyWith(
              templateId: '142',
              signature: 'Mat · {{filename}}',
              recipeOptions: const RecipeOptions(
                badge: RecipeBadge.laurels,
                finishing: RecipeFinishing(
                  badgeRegion: BadgeRegion.top,
                  badgeAnchor: RecipeAnchor.right,
                  secondaryFields: [PhotoField.iso, PhotoField.camera],
                ),
              ),
            ),
          );
          for (var i = 0; i < 50; i++) {
            work.setAppearance(i.isEven ? Appearance.light : Appearance.dark);
            work.setView(
              i.isEven ? WorkspaceView.gallery : WorkspaceView.templates,
            );
          }
          await work.savePreset('参数测试');
          final prefs = (await platform.readPreferences())!;
          expect(prefs, isNot(contains(root.path)));
          expect(prefs, isNot(contains('D5500')));
          expect(prefs, isNot(contains('ISO 500')));
          final restored = Workspace(platform);
          await restored.restore();
          expect(restored.photos, isEmpty);
          expect(restored.view, WorkspaceView.templates);
          expect(restored.appearance, Appearance.dark);
          expect(
            restored
                .presets
                .single
                .style
                .recipeOptions
                .finishing
                .secondaryFields,
            [PhotoField.iso, PhotoField.camera],
          );
          await restored.applyPreset(restored.presets.single);
          expect(restored.logo, isNotNull);
          expect(restored.style.toJson()['version'], FrameStyle.currentSchema);
          restored.dispose();
          final exchange = await Directory('${root.path}/templates').create();
          final first = await writeTemplateFile(
            exchange.path,
            work.presets.single,
          );
          final second = await writeTemplateFile(
            exchange.path,
            work.presets.single,
          );
          expect(first, isNot(second));
          final exchanged = await readTemplateFile(first);
          expect(exchanged.style.toJson(), work.presets.single.style.toJson());
          final importedFolder = await Directory(
            '${root.path}/imported',
          ).create();
          final imported = Workspace(FeaturePlatform(importedFolder));
          final invalid = File('${exchange.path}/invalid.json');
          await invalid.writeAsString('{"kind":"wrong"}');
          final (count, errors) = await imported.importPresets([
            first,
            second,
            invalid.path,
          ]);
          expect(count, 2);
          expect(errors, hasLength(1));
          expect(imported.presets.map((p) => p.name).toSet(), hasLength(2));
          imported.dispose();

          work.setStyle(
            work.style.copyWith(
              templateId: '01',
              recipeOptions: const RecipeOptions(),
            ),
          );
          final before = {
            for (final p in work.markedPhotos)
              p.source.filename: FrameGeometry.resolve(
                p.displayed,
                work.styleFor(p),
              ),
          };
          const variants = [
            ExportVariant(suffix: 'full-jpg', preserve: true),
            ExportVariant(
              suffix: 'share-png',
              format: OutputFormat.png,
              maxLongEdge: 512,
              preserve: false,
            ),
            ExportVariant(
              suffix: 'small-heic',
              format: OutputFormat.heic,
              maxLongEdge: 600,
              preserve: false,
            ),
            ExportVariant(
              suffix: 'archive-tiff',
              format: OutputFormat.tiff,
              preserve: false,
            ),
          ];
          final job = work.exportMultiple(
            work.markedPhotos,
            variants: variants,
            directory: output.path,
          );
          work.setStyle(
            const FrameStyle(
              templateId: '165',
              signature: 'Changed after queue',
            ),
          );
          final report = await job;
          expect(report.failures, isEmpty);
          expect(report.files, hasLength(8));
          expect(
            report.variants.every((v) => v.succeeded == 2 && v.failed == 0),
            isTrue,
          );
          for (final path in report.files) {
            final name = path.split(Platform.pathSeparator).last;
            final entry = before.entries.firstWhere(
              (e) => name.startsWith(e.key.split('.').first),
            );
            final variant = variants.firstWhere((v) => name.contains(v.suffix));
            final size = entry.value.outputSize(variant.maxLongEdge);
            manifests.add({
              'path': path,
              'width': size.width.toInt(),
              'height': size.height.toInt(),
              'format': variant.format.name,
            });
            expect(await File(path).length(), greaterThan(0));
            if (variant.format != OutputFormat.tiff) {
              final disk = await platform.inspect(path);
              expect(
                (disk.width, disk.height),
                (size.width.toInt(), size.height.toInt()),
              );
              if (!variant.preserve) expectNoCaptureFields(disk);
            }
          }
          final priorBytes = {
            for (final p in report.files) p: await File(p).readAsBytes(),
          };
          final collision = await work.exportMultiple(
            work.markedPhotos,
            variants: variants,
            directory: output.path,
          );
          expect(collision.failures, isEmpty);
          expect(collision.files, hasLength(8));
          expect(
            collision.files.toSet().intersection(report.files.toSet()),
            isEmpty,
          );
          for (final item in priorBytes.entries) {
            expect(
              await File(item.key).readAsBytes(),
              orderedEquals(item.value),
            );
          }
          // No real preferences were touched; current options and JSON roundtrip
          // are exercised through the file-isolated preference adapter above.
          await work.savePreset('规格记忆');
          final opts = Workspace(platform);
          await opts.restore();
          expect(
            opts.exportVariants.map((v) => v.toJson()),
            variants.map((v) => v.toJson()),
          );
          opts.dispose();

          final collageDir = await Directory('${root.path}/collages').create();
          const collage = CollageRenderer();
          for (final layout in CollageLayout.values) {
            final count =
                layout.exactCount ??
                (layout == CollageLayout.splitGrid ? 5 : 3);
            final entries = [
              for (var i = 0; i < count; i++)
                work.photos[i % work.photos.length],
            ];
            final photos = [
              for (var i = 0; i < count; i++)
                CollagePhoto(
                  photo: entries[i].displayed,
                  style: FrameStyle(
                    templateId: i.isEven ? '131' : '07',
                    signature: 'Mat {{index}}',
                  ),
                  palette: entries[i].palette,
                ),
            ];
            final plan = CollagePlan.resolve(
              count: count,
              layout: layout,
              gap: .02,
              maxEdge: 1200,
              page: CollagePage.album,
              heading: 'Synthetic album',
              caption: 'Mat test',
              split: const CollageSplit(bandCount: 3, leadingCount: 1),
              cellOverlays: [
                for (var i = 0; i < count; i++)
                  const CollageOverlay(
                    text: '{{index}} · {{filename}}',
                    backing: true,
                  ),
              ],
              boardTitle: const CollageOverlay(
                text: 'Mat synthetic board',
                y: .12,
                scale: 1.3,
              ),
            );
            for (final scope in CollageScope.values) {
              final style = const FrameStyle(
                templateId: '76',
                signature: 'Mat album',
              );
              final preview = await collage.preview(
                thumbnails: entries.map((e) => e.thumb).toList(),
                photos: photos,
                plan: plan,
                paper: CollagePaper.tea,
                style: style,
                scope: scope,
              );
              expect(preview.width, greaterThan(0));
              preview.dispose();
              final path = await collage.export(
                platform: platform,
                photos: photos,
                plan: plan,
                paper: CollagePaper.tea,
                style: style,
                scope: scope,
                options: ExportOptions(
                  directory: collageDir.path,
                  format: OutputFormat.png,
                  preserve: false,
                  maxLongEdge: 720,
                  filenameStem: '${layout.name}-${scope.name}',
                ),
              );
              final size = collage.outputSize(
                plan,
                style,
                scope,
                maxLongEdge: 720,
              );
              final disk = await platform.inspect(path);
              expect(
                (disk.width, disk.height),
                (size.width.toInt(), size.height.toInt()),
              );
              expectNoCaptureFields(disk);
              manifests.add({
                'path': path,
                'width': disk.width,
                'height': disk.height,
                'format': 'png',
              });
            }
          }
          await verifyFinishingVariants(
            platform,
            root,
            work.photos.first.displayed,
            work.photos.first.palette,
            manifests,
          );
          await verifyDecodeBranches(platform, root, work.photos.first.source);
          for (final entry in originals.entries) {
            expect(
              await File('${root.path}/${entry.key}').readAsBytes(),
              orderedEquals(entry.value),
            );
          }
          expect(
            root
                .listSync(recursive: true)
                .where((f) => f.path.endsWith('.part')),
            isEmpty,
          );
          await File(
            '${root.path}/manifest.json',
          ).writeAsString(jsonEncode(manifests));
          // ignore: avoid_print
          print(
            'MAT_FEATURES_ROOT=${root.path} OUTPUTS=${manifests.length} PREF_WRITES=${platform.preferenceWrites}',
          );
        } finally {
          work.dispose();
        }
      });
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
