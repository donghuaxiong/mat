import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/workspace.dart';
import 'package:hx_water_mark/ui/desk_theme.dart';
import 'package:hx_water_mark/ui/inspector.dart';

import 'widget_test.dart' show TestPhotos;
import 'package:hx_water_mark/ui/glass.dart';

const style = FrameStyle(templateId: '246');
PhotoData photo(int index, [int w = 562, int h = 209]) =>
    PhotoData(path: '/photos/p$index.jpg', width: w, height: h);

Future<ui.Image> solid(Color color, [int width = 100, int height = 60]) async {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawColor(color, BlendMode.src);
  final pic = rec.endRecording();
  try {
    return await pic.toImage(width, height);
  } finally {
    pic.dispose();
  }
}

class ThreePhotos extends TestPhotos {
  @override
  Future<List<String>> choosePhotos() async => [
    photo(1).path,
    photo(2).path,
    photo(3).path,
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Reference aperture geometry; fixed canvas moves all three; mixed inputs contain without enlargement',
    () {
      final base = FrameGeometry.resolve(
        photo(1),
        style,
        secondaryPhoto: photo(2),
        thirdPhoto: photo(3),
      );
      expect(base.size, const Size(684, 915));
      expect(base.photo, const Rect.fromLTWH(62, 144, 562, 209));
      expect(base.secondaryPhoto, const Rect.fromLTWH(62, 394, 562, 209));
      expect(base.thirdPhoto, const Rect.fromLTWH(62, 644, 562, 209));
      final padded = FrameGeometry.resolve(
        photo(1),
        style.copyWith(canvasAspect: CanvasAspect.square),
        secondaryPhoto: photo(2),
        thirdPhoto: photo(3),
      );
      expect(padded.size, const Size(915, 915));
      for (final (a, b) in [
        (base.photo, padded.photo),
        (base.secondaryPhoto!, padded.secondaryPhoto!),
        (base.thirdPhoto!, padded.thirdPhoto!),
      ]) {
        expect(b, a.shift(const Offset(115, 0)));
      }
      final big = FrameGeometry.resolve(
        photo(1, 24000, 6000),
        style,
        secondaryPhoto: photo(2, 2000, 4000),
        thirdPhoto: photo(3, 30, 100),
      );
      expect(big.size.longestSide, lessThanOrEqualTo(8192));
      expect(big.size.width * big.size.height, lessThanOrEqualTo(36000000));
      expect(big.photo.width / big.photo.height, closeTo(4, 1e-8));
      expect(
        big.secondaryPhoto!.width / big.secondaryPhoto!.height,
        closeTo(.5, 1e-8),
      );
      expect(big.thirdPhoto!.width, lessThanOrEqualTo(30 + 1e-8));
      expect(big.thirdPhoto!.height, lessThanOrEqualTo(100 + 1e-8));
    },
  );

  test(
    'Three independent pixels, matching slot order, duplicate/missing rejection and no-border fallback',
    () async {
      final a = await solid(const Color(0xffff0000)),
          b = await solid(const Color(0xff00ff00)),
          c = await solid(const Color(0xff0000ff));
      final p1 = photo(1), p2 = photo(2), p3 = photo(3);
      const painter = FrameRenderer();
      Future<ui.Image> render({
        bool swapped = false,
        bool plain = false,
        bool duplicate = false,
        bool missing = false,
      }) => painter.render(
        image: a,
        photo: p1,
        style: style.copyWith(border: !plain, watermark: false),
        secondaryImage: plain
            ? null
            : swapped
            ? c
            : b,
        secondaryPhoto: plain
            ? null
            : swapped
            ? p3
            : p2,
        thirdImage: plain || missing
            ? null
            : swapped
            ? b
            : c,
        thirdPhoto: plain || missing
            ? null
            : duplicate
            ? p2
            : swapped
            ? p2
            : p3,
      );
      try {
        await expectLater(render(duplicate: true), throwsStateError);
        await expectLater(render(missing: true), throwsStateError);
        for (final swapped in [false, true]) {
          final out = await render(swapped: swapped);
          try {
            final d = (await out.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            int pixel(int y) => d.getUint32((y * out.width + 343) * 4);
            expect(pixel(240), 0xff0000ff);
            expect(pixel(490), swapped ? 0x0000ffff : 0x00ff00ff);
            expect(pixel(740), swapped ? 0x00ff00ff : 0x0000ffff);
            expect(pixel(20), 0xffffffff);
          } finally {
            out.dispose();
          }
        }
        final plain = await render(plain: true);
        try {
          expect((plain.width, plain.height), (562, 209));
        } finally {
          plain.dispose();
        }
      } finally {
        a.dispose();
        b.dispose();
        c.dispose();
      }
    },
  );

  testWidgets(
    'Narrow inspector chooses two different companions and swaps order in light/dark',
    (tester) async {
      tester.view.physicalSize = const Size(980, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final platform = ThreePhotos();
      final w = Workspace(platform);
      await tester.runAsync(w.chooseAndImport);
      final first = w.photos[0], second = w.photos[1], third = w.photos[2];
      w.useTemplate('224');
      w.setBrandSecondary(third);
      w.useTemplate('246');
      expect(
        w.brandSecondaryFor(first),
        isNull,
        reason: 'Do not reuse Ricoh selections',
      );
      final pick = find.byWidgetPredicate(
        (v) => v is GlassDropdown && v.items.any((i) => i.value is PhotoEntry),
      );
      for (final dark in [false, true]) {
        w.setBrandSecondary(null);
        w.setBrandThird(null);
        expect(w.canExport, isFalse);
        await tester.pumpWidget(
          MaterialApp(
            theme: DeskColors(dark).theme,
            home: Scaffold(
              body: Align(
                alignment: Alignment.centerRight,
                child: AnimatedBuilder(
                  animation: w,
                  builder: (_, _) => Inspector(work: w, width: 204),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> choose(int i, String name) async {
          final field = pick.at(i);
          await tester.ensureVisible(field);
          await tester.pumpAndSettle();
          await tester.tap(field);
          await tester.pumpAndSettle();
          await tester.tap(find.text(name).last);
          await tester.pumpAndSettle();
        }

        await choose(0, 'p2.jpg');
        expect(w.canExport, isFalse);
        w.setBrandThird(second);
        expect(w.brandThirdFor(first), isNull);
        await choose(1, 'p3.jpg');
        expect(w.canExport, isTrue);
        final swap = find.text('交换中段与底段');
        await tester.ensureVisible(swap);
        await tester.tap(swap);
        await tester.pumpAndSettle();
        expect(w.brandSecondaryFor(first), same(third));
        expect(w.brandThirdFor(first), same(second));
        expect(find.text('边框比例'), findsNothing);
        expect(tester.takeException(), isNull);
      }
      w.select(1);
      expect(
        w.canExport,
        isFalse,
        reason: 'Current photo must differ from its companions',
      );
      w.removeCurrent();
      expect(w.brandThirdFor(first), isNull);
      w.select(0);
      w.useTemplate('224');
      expect(w.brandSecondaryFor(first), same(third));
      await tester.pumpWidget(const SizedBox());
      w.dispose();
    },
  );
}
