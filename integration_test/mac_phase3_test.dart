import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/workspace.dart';
import 'package:hx_water_mark/main.dart';
import 'package:hx_water_mark/platform/photo_platform.dart';
import 'package:integration_test/integration_test.dart';

class Phase3Platform extends MacPhotoPlatform {
  const Phase3Platform(this.paths, this.target);
  final List<String> paths;
  final String target;

  @override
  Future<List<String>> choosePhotos() async => paths;
  @override
  Future<String?> chooseDirectory() async => target;
  @override
  Future<String?> readPreferences() async => null;
  @override
  Future<void> writePreferences(String json) async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Mac workbench: real photos, canvas, mark exception, 15 folio', (
    tester,
  ) async {
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('luokuan-phase3-'),
    ))!;
    final src = '${Directory.systemTemp.path}/luokuan-phase2-source';
    final names = ['braies.jpg', 'lake-small.jpg', 'seceda.jpg'];
    final sources = [for (final name in names) '$src/$name'];
    final targets = <String, String>{};
    await tester.runAsync(() async {
      for (final sub in ['batch', 'plain', 'folio', 'reference', 'screens']) {
        targets[sub] = (await Directory('${root.path}/$sub').create()).path;
      }
    });
    final platform = Phase3Platform(sources, targets['batch']!);
    final work = Workspace(platform);
    const screen = Key('phase3-screenshot');
    await tester.pumpWidget(
      RepaintBoundary(
        key: screen,
        child: LuokuanApp(work: work),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> settleUntil(bool Function() ready) async {
      for (var i = 0; i < 100 && !ready(); i++) {
        await tester.pump(const Duration(milliseconds: 25));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
      }
      expect(ready(), isTrue);
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('选择照片'));
    await settleUntil(
      () =>
          !work.importing &&
          work.photos.length == 3 &&
          work.current?.preview != null,
    );
    final hashes = (await tester.runAsync(
      () => Future.wait([for (final p in sources) File(p).readAsBytes()]),
    ))!;

    // Select the real inspector controls, then verify that stage and exporter use them.
    final ratio = find.byWidgetPredicate(
      (w) => w is DropdownButton<CanvasAspect>,
    );
    await tester.ensureVisible(ratio);
    await tester.tap(ratio);
    await tester.pumpAndSettle();
    await tester.tap(find.text('4:5').last);
    await tester.pumpAndSettle();
    expect(work.style.canvasAspect, CanvasAspect.social);
    // A long inspector can extend beyond the window; direct scrolling uses its own region.
    final markToggle = find.text('自定义图内位置');
    final inspector = find.byType(ListView).last;
    if (markToggle.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        markToggle,
        170,
        scrollable: find.descendant(
          of: inspector,
          matching: find.byType(Scrollable),
        ),
      );
    }
    await tester.ensureVisible(markToggle);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('自定义图内位置').last);
    await tester.pumpAndSettle();
    expect(work.style.markLayout, isNotNull);
    work.setStyle(
      work.style.copyWith(
        templateId: '07',
        signature: '山野手记',
        subtitle: 'Mountain Notes',
        fields: {},
      ),
    );
    await tester.pumpAndSettle();

    final handle = find.byKey(const Key('watermark-drag'));
    expect(handle, findsOneWidget);
    await tester.drag(handle, const Offset(-110, -80));
    await tester.pumpAndSettle();
    final group = work.style.markLayout!.point;
    expect(group.x, lessThan(.8));
    expect(group.y, lessThan(.9));
    work.select(1);
    await settleUntil(() => work.current?.preview != null);
    final one = find.text('仅本张位置');
    await tester.ensureVisible(one);
    await tester.tap(find.bySemanticsLabel('仅本张位置').last);
    await tester.pumpAndSettle();
    expect(work.current?.markPoint, isNotNull);
    await tester.drag(handle, const Offset(55, 90));
    await tester.pumpAndSettle();
    final point = work.current!.markPoint!;
    expect(point.y, greaterThan(group.y + .1));
    expect(work.style.markLayout!.point, same(group));

    Future<void> screenshot(String name) async {
      await tester.runAsync(() async {
        final r = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(screen),
        );
        final image = await r.toImage();
        try {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!;
          await File('${targets['screens']}/$name.png').writeAsBytes(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          );
        } finally {
          image.dispose();
        }
      });
    }

    await screenshot('custom-mark-workbench');
    await tester.tap(find.text('导出 3 张'));
    await tester.pumpAndSettle();
    expect(find.text('导出成片'), findsOneWidget);
    expect(find.byKey(const Key('export-size')), findsOneWidget);
    await tester.tap(find.text('PNG'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择文件夹'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导出 3 张').last);
    await settleUntil(() => work.lastReport != null);
    expect(work.lastReport?.files.length, 3);
    expect(work.lastReport?.failures, isEmpty);

    await tester.runAsync(() async {
      for (var i = 0; i < sources.length; i++) {
        final e = work.photos[i];
        final data = e.source;
        final actual = work.styleFor(e);
        final g = FrameGeometry.resolve(data, actual);
        final mark = ManualMark.resolve(g.photo, data, actual, hasLogo: false)!;
        final disk = await platform.inspect(work.lastReport!.files[i]);
        expect(
          (disk.width, disk.height),
          (g.size.width.toInt(), g.size.height.toInt()),
        );
        expect(disk.width * 5, disk.height * 4);
        final normalized = await platform.decode(data.path);
        final pure = actual.copyWith(
          border: false,
          watermark: false,
          clearMarkLayout: true,
        );
        final folio = FrameStyle(
          templateId: '15',
          signature: '山野手记 Mountain Notes',
          subtitle: '晨光与林间',
        );
        final demo = data.withEdits({
          PhotoField.camera: '示例相机 · Camera',
          PhotoField.focal: '35 mm',
          PhotoField.aperture: 'ƒ/4',
          PhotoField.shutter: '1/250 s',
        });
        try {
          final ref = await platform.write(
            image: normalized,
            photo: data,
            options: ExportOptions(
              directory: targets['reference']!,
              format: OutputFormat.png,
            ),
          );
          expect(File(ref).existsSync(), isTrue);
          for (final (key, style, photo) in [
            ('plain', pure, data),
            ('folio', folio, demo),
          ]) {
            final scene = await const FrameRenderer().render(
              image: normalized,
              photo: photo,
              style: style,
            );
            try {
              await platform.write(
                image: scene,
                photo: data,
                options: ExportOptions(
                  directory: targets[key]!,
                  format: OutputFormat.png,
                ),
              );
            } finally {
              scene.dispose();
            }
          }
        } finally {
          normalized.dispose();
        }
        String rect(Rect r) =>
            '${r.left.floor()},${r.top.floor()},${r.right.ceil()},${r.bottom.ceil()}';
        final f = FrameGeometry.resolve(demo, folio);
        // ignore: avoid_print
        print(
          'HX_PHASE3 ${names[i]} ${rect(g.photo)} ${rect(mark.box)} ${rect(f.photo)}',
        );
        expect(await File(sources[i]).readAsBytes(), orderedEquals(hashes[i]));
      }
      expect(
        root.listSync(recursive: true).where((f) => f.path.endsWith('.part')),
        isEmpty,
      );
      // ignore: avoid_print
      print('HX_PHASE3_ROOT=${root.path}');
    });
    await tester.pumpWidget(const SizedBox());
    work.dispose();
  });
}
