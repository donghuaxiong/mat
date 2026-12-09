import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hx_water_mark/core/workspace.dart';
import 'package:hx_water_mark/main.dart';
import 'package:hx_water_mark/platform/photo_platform.dart';

import 'fixture_data.dart';

class TestAdapter extends MacPhotoPlatform {
  const TestAdapter(this.sources, this.target);
  final List<String> sources;
  final String target;
  @override
  Future<List<String>> choosePhotos() async => sources;
  @override
  Future<String?> chooseDirectory() async => target;
  @override
  Future<String?> readPreferences() async => null;
  @override
  Future<void> writePreferences(String json) async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Actual Mac workbench and exporter in all 6 layout/theme pairs', (
    tester,
  ) async {
    final root = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('luokuan-ui-');
      for (final item in fixtures.entries) {
        await File(
          '${root.path}/${item.key}',
        ).writeAsBytes(base64Decode(item.value));
      }
      await Directory('${root.path}/exports').create();
      return root;
    }))!;
    final platform = TestAdapter([
      for (final f in [
        'lake-exif.jpg',
        'orientation-6.jpg',
        'native.heic',
        'without-exif.png',
      ])
        '${root.path}/$f',
    ], '${root.path}/exports');
    final work = Workspace(platform);
    const key = Key('real-app-capture');
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: LuokuanApp(work: work),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('将照片拖到这里'), findsOneWidget);
    await tester.tap(find.text('选择照片'));
    for (
      var i = 0;
      i < 80 &&
          (work.photos.length != 4 ||
              work.importing ||
              work.current?.preview == null);
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 35));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    expect(work.photos.length, 4);
    work.setStyle(
      work.style.copyWith(signature: '山野手记', subtitle: '多洛米蒂 · 秋日纪行'),
    );
    await tester.pumpAndSettle();
    for (final theme in ['亮色', '暗色']) {
      await tester.tap(find.text(theme));
      await tester.pumpAndSettle();
      for (final view in ['列表', '画廊', '模板']) {
        await tester.tap(find.widgetWithText(TextButton, view).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(work.style.signature, '山野手记');
        expect(work.current!.source.filename, 'lake-exif.jpg');
        final name = '${work.appearance.name}-${work.view.name}';
        await tester.runAsync(() async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(key),
          );
          final image = await boundary.toImage();
          try {
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File('${root.path}/$name.png').writeAsBytes(
              bytes!.buffer.asUint8List(
                bytes.offsetInBytes,
                bytes.lengthInBytes,
              ),
            );
          } finally {
            image.dispose();
          }
        });
      }
    }
    await tester.tap(find.text('导出 4 张'));
    await tester.pumpAndSettle();
    expect(find.text('导出成片'), findsOneWidget);
    await tester.tap(find.text('选择文件夹'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导出 4 张').last);
    for (var i = 0; i < 80 && work.lastReport == null; i++) {
      await tester.pump(const Duration(milliseconds: 35));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pumpAndSettle();
    expect(work.lastReport?.files.length, 4);
    expect(find.text('成片已保存'), findsOneWidget);
    // ignore: avoid_print
    print('HX_UI_FILES=${root.path}');
  });
}
