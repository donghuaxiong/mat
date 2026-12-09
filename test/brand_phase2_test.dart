import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/brand_assets.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/workspace.dart';
import 'package:hx_water_mark/ui/inspector.dart';
import 'package:hx_water_mark/ui/desk_theme.dart';
import 'widget_test.dart' show TestPhotos;
import 'package:hx_water_mark/ui/glass.dart';

class TwoPhotos extends TestPhotos {
  final inspectedOutput = <ui.Image>[];
  final decoded = <(String, int?)>[];
  final writes = <ExportOptions>[];
  @override
  Future<ui.Image> decode(String path, {int? maxEdge}) async {
    decoded.add((path, maxEdge));
    final p = await inspect(path);
    final rec = ui.PictureRecorder();
    Canvas(rec).drawColor(
      path.contains('portrait')
          ? const Color(0xff1040d0)
          : const Color(0xffe03020),
      BlendMode.src,
    );
    final pic = rec.endRecording();
    final im = await pic.toImage(p.width, p.height);
    pic.dispose();
    return im;
  }

  @override
  Future<String> write({
    required ui.Image image,
    required PhotoData photo,
    required ExportOptions options,
  }) async {
    inspectedOutput.add(image.clone());
    writes.add(options);
    return '${options.directory}/${photo.filename}-pair.png';
  }

  void release() {
    for (final image in inspectedOutput) {
      image.dispose();
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'All79 brand references map without turning Logo variants into templates',
    () {
      expect(brandWatermarkTemplates.length, 76);
      expect(FrameTemplate.all.length, 248);
      final covered = {
        for (final t in brandWatermarkTemplates) t.referenceCover,
        for (final t in brandWatermarkTemplates) ...t.referenceAliases,
      };
      expect(covered, BrandCatalog.referenceIds.toSet());
      expect(deviceOverlayProfiles.length, 17);
      for (final p in deviceOverlayProfiles) {
        final t = brandWatermarkTemplates.singleWhere(
          (t) => t.referenceCover == p.sourceCover,
        );
        expect(t.defaultLogoId, p.parts.single.logoId);
        for (final b in p.parts) {
          expect(b.left, greaterThanOrEqualTo(0));
          expect(b.top, greaterThanOrEqualTo(0));
          expect(b.left + b.width, lessThanOrEqualTo(1.001));
          expect(b.top + b.height, lessThanOrEqualTo(1.001));
        }
      }
      expect(
        FrameTemplate.byId('212').associatedBrandIds,
        containsAll(['insta360', 'leica']),
      );
      expect(
        FrameTemplate.byId('218').associatedBrandIds,
        containsAll(['leica', 'xiaomi']),
      );
      expect(
        FrameTemplate.byId('226').associatedBrandIds,
        containsAll(['fujifilm', 'hasselblad']),
      );
      expect(FrameTemplate.byId('213').searchText, contains('flow 2 pro'));
    },
  );
  test(
    'All17 device marks keep measured ink placement, gold year and red collaboration',
    () async {
      final r = ui.PictureRecorder();
      Canvas(r).drawColor(const Color(0xff24394a), BlendMode.src);
      final p = r.endRecording();
      final background = await p.toImage(300, 400);
      p.dispose();
      const photo = PhotoData(
        path: '/clean-device-test',
        width: 300,
        height: 400,
      );
      try {
        for (final profile in deviceOverlayProfiles) {
          final t = brandWatermarkTemplates.singleWhere(
            (t) => t.referenceCover == profile.sourceCover,
          );
          final im = await const FrameRenderer().render(
            image: background,
            photo: photo,
            style: FrameStyle(templateId: t.id),
          );
          try {
            final bytes = (await im.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            var left = 300,
                top = 400,
                right = -1,
                bottom = -1,
                gold = 0,
                red = 0;
            for (var y = 0; y < 400; y++) {
              for (var x = 0; x < 300; x++) {
                final i = (y * 300 + x) * 4;
                final rr = bytes.getUint8(i),
                    gg = bytes.getUint8(i + 1),
                    bb = bytes.getUint8(i + 2);
                if ((rr - 36).abs() + (gg - 57).abs() + (bb - 74).abs() > 10) {
                  if (x < left) left = x;
                  if (y < top) top = y;
                  if (x > right) right = x;
                  if (y > bottom) bottom = y;
                }
                if (rr > 100 && gg > 80 && rr - bb > 20 && gg - bb > 5) gold++;
                if (rr > 120 && gg < 100 && bb < 100) red++;
              }
            }
            final part = profile.parts.single;
            final asset = BrandCatalog.logoById(part.logoId)!;
            final src = BrandAssets.instance.bitmap(asset.assetPath)!.inkBounds;
            final requested = Rect.fromLTWH(
              part.left * 300,
              part.top * 400,
              part.width * 300,
              part.height * 400,
            );
            final expected = Alignment.center.inscribe(
              applyBoxFit(BoxFit.contain, src.size, requested.size).destination,
              requested,
            );
            expect(
              left,
              closeTo(expected.left, 3),
              reason: profile.sourceCover,
            );
            expect(top, closeTo(expected.top, 3), reason: profile.sourceCover);
            expect(
              right + 1,
              closeTo(expected.right, 3),
              reason: profile.sourceCover,
            );
            expect(
              bottom + 1,
              closeTo(expected.bottom, 3),
              reason: profile.sourceCover,
            );
            if (profile.sourceCover == '164-1') {
              expect(
                gold,
                greaterThan(3),
                reason: '2025 must retain original gold ink',
              );
            }
            if (profile.sourceCover == '214-1') {
              expect(
                red,
                greaterThan(3),
                reason: 'Leica co-brand must retain red',
              );
            }
          } finally {
            im.dispose();
          }
        }
      } finally {
        background.dispose();
      }
    },
  );
  test(
    'Double-photo renderer refuses missing/self inputs and keeps actual two colors',
    () async {
      Future<ui.Image> color(int w, int h, Color c) async {
        final r = ui.PictureRecorder();
        Canvas(r).drawColor(c, BlendMode.src);
        final p = r.endRecording();
        final im = await p.toImage(w, h);
        p.dispose();
        return im;
      }

      final a = await color(120, 80, const Color(0xffff0000));
      final b = await color(80, 120, const Color(0xff0000ff));
      const p = PhotoData(path: '/one', width: 120, height: 80);
      const q = PhotoData(path: '/two', width: 80, height: 120);
      const style = FrameStyle(templateId: '224', brandLogoId: 'none');
      try {
        await expectLater(
          const FrameRenderer().render(image: a, photo: p, style: style),
          throwsStateError,
        );
        await expectLater(
          const FrameRenderer().render(
            image: a,
            photo: p,
            style: style,
            secondaryImage: a,
            secondaryPhoto: p,
          ),
          throwsStateError,
        );
        final out = await const FrameRenderer().render(
          image: a,
          photo: p,
          style: style,
          secondaryImage: b,
          secondaryPhoto: q,
        );
        try {
          expect(out.width, 120);
          expect(out.height, 260);
          final bytes = (await out.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          expect(bytes.getUint8((10 * out.width + 10) * 4), 255);
          expect(bytes.getUint8((240 * out.width + 10) * 4 + 2), 255);
        } finally {
          out.dispose();
        }
        final plain = await const FrameRenderer().render(
          image: a,
          photo: p,
          style: style.copyWith(border: false),
        );
        expect((plain.width, plain.height), (120, 80));
        plain.dispose();
      } finally {
        a.dispose();
        b.dispose();
      }
    },
  );
  test(
    'Workspace pair selection is explicit and absent from presets; missing second fails',
    () async {
      final platform = TwoPhotos();
      final work = Workspace(platform);
      try {
        await work.chooseAndImport();
        work.setStyle(const FrameStyle(templateId: '224', brandLogoId: 'none'));
        final first = work.photos.first, second = work.photos.last;
        final fail = await work.export([
          first,
        ], const ExportOptions(directory: '/output'));
        expect(fail.files, isEmpty);
        expect(fail.failures.values.single, contains('第二张'));
        expect(work.canExport, isFalse);
        work.setBrandSecondary(second);
        expect(work.canExport, isTrue);
        expect(work.brandSecondaryFor(first), same(second));
        final result = await work.export([
          first,
        ], const ExportOptions(directory: '/output'));
        expect(result.failures, isEmpty);
        expect(result.files, hasLength(1));
        expect(platform.writes.single.preserve, isFalse);
        final image = platform.inspectedOutput.single;
        final g = FrameGeometry.resolve(
          first.displayed,
          work.style,
          secondaryPhoto: second.displayed,
        );
        expect(
          (image.width, image.height),
          (g.size.width.toInt(), g.size.height.toInt()),
        );
        await work.savePreset('two-photo-style');
        expect(platform.preferences, isNot(contains('/photos/')));
        work.select(1);
        expect(work.brandSecondaryFor(second), isNull);
      } finally {
        work.dispose();
        platform.release();
      }
    },
  );
  testWidgets(
    'Narrow light/dark inspector selects second photo and hides fixed-page insets',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(980, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final work = Workspace(TestPhotos());
      await tester.runAsync(work.chooseAndImport);
      for (final dark in [false, true]) {
        work.setStyle(const FrameStyle(templateId: '224'));
        work.setBrandSecondary(null);
        await tester.pumpWidget(
          MaterialApp(
            theme: DeskColors(dark).theme,
            home: Scaffold(
              body: AnimatedBuilder(
                animation: work,
                builder: (c, _) =>
                    <Widget>[Inspector(work: work, width: 204)].single,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final field = find.byWidgetPredicate(
          (w) => w is GlassDropdown && w.items.any((i) => i.value is PhotoEntry),
        );
        await tester.ensureVisible(field);
        await tester.tap(field);
        await tester.pumpAndSettle();
        await tester.tap(find.text('portrait.jpg').last);
        await tester.pumpAndSettle();
        expect(
          work.brandSecondaryFor(work.photos.first),
          same(work.photos.last),
        );
        expect(find.text('边框比例'), findsNothing);
        expect(find.text('四边微调'), findsNothing);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
      work.dispose();
    },
  );
}
