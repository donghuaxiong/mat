import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/workspace.dart';
import 'package:hx_water_mark/main.dart';
import 'package:hx_water_mark/platform/photo_platform.dart';

class TestPhotos implements PhotoPlatform {
  String? preferences;
  final previewReads = <String>[];
  Completer<void>? holdFirstPreview;
  @override
  Future<List<String>> choosePhotos() async => [
    '/photos/land.jpg',
    '/photos/portrait.jpg',
  ];
  @override
  Future<String?> chooseLogo() async => null;
  @override
  Future<String?> chooseDirectory() async => '/output';
  @override
  Future<String?> suggestedExportDirectory() async => '/output';
  @override
  Future<List<String>> choosePresetFiles() async => [];
  @override
  Future<List<String>> expandPhotoInputs(
    List<String> paths, {
    bool recursive = true,
  }) async => paths;
  @override
  Future<String> saveTemplate({
    required String directory,
    required String name,
    required String content,
  }) async => '$directory/$name.mat-template.json';
  @override
  Future<PhotoData> inspect(String path) async => PhotoData(
    path: path,
    width: path.contains('portrait') ? 40 : 100,
    height: 60,
    fields: {
      PhotoField.camera: path.contains('portrait') ? 'Test B' : 'Test A',
    },
  );
  @override
  Future<ui.Image> decode(String path, {int? maxEdge}) async {
    if (maxEdge == 1440) {
      previewReads.add(path);
      if (previewReads.length == 1) await holdFirstPreview?.future;
    }
    final width = path.contains('portrait') ? 40 : 100;
    final r = ui.PictureRecorder();
    Canvas(r).drawColor(const Color(0xff718c82), BlendMode.src);
    final picture = r.endRecording();
    try {
      return await picture.toImage(width, 60);
    } finally {
      picture.dispose();
    }
  }

  @override
  Future<String> write({
    required ui.Image image,
    required PhotoData photo,
    required ExportOptions options,
  }) async => '${options.directory}/${photo.filename}-framed.png';
  @override
  Future<void> reveal(String path) async {}
  @override
  Future<String?> readPreferences() async => preferences;
  @override
  Future<void> writePreferences(String json) async => preferences = json;
}

void main() {
  testWidgets(
    'Every template inspector works at minimum size with variant options',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(980, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final work = Workspace(TestPhotos());
      await tester.pumpWidget(LuokuanApp(work: work, systemIntegration: false));
      await tester.runAsync(work.chooseAndImport);
      for (final theme in Appearance.values.where(
        (a) => a != Appearance.system,
      )) {
        work.setAppearance(theme);
        for (var photo = 0; photo < 2; photo++) {
          work.select(photo);
          for (final template in FrameTemplate.all) {
            work.setStyle(
              FrameStyle(
                templateId: template.id,
                signature: '合成测试 · Mat',
                recipeOptions: const RecipeOptions(
                  badge: RecipeBadge.laurels,
                  finishing: RecipeFinishing(
                    caption: CaptionRegion.bottom,
                    badgeRegion: BadgeRegion.bottom,
                    badgeCount: 2,
                    verticalCard: true,
                    footerStrip: true,
                    stripAtPhoto: true,
                    customSplit: true,
                    leftText: '{{camera}}',
                    rightText: '{{iso}}',
                    footerPosition: .8,
                    calendarMonthName: true,
                    annualDisplay: AnnualDisplay.titleFirst,
                    calendarInk: CalendarInk.light,
                    secondaryFields: [PhotoField.camera, PhotoField.iso],
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '${theme.name}, photo=$photo, template=${template.id}',
            );
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
      work.dispose();
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'Fixed ratios add only integer padding and old presets are unchanged',
    () {
      const land = PhotoData(path: '/land.jpg', width: 1680, height: 1027);
      const portrait = PhotoData(
        path: '/portrait.png',
        width: 640,
        height: 853,
      );
      const plain = FrameStyle(border: false, watermark: false);
      for (final a in CanvasAspect.values.skip(1)) {
        for (final photo in [land, portrait]) {
          final g = FrameGeometry.resolve(
            photo,
            plain.copyWith(canvasAspect: a),
          );
          expect(g.size.width * a.unitsY, g.size.height * a.unitsX);
          expect(
            g.photo.size,
            Size(photo.width.toDouble(), photo.height.toDouble()),
          );
          expect((Offset.zero & g.size).contains(g.photo.topLeft), isTrue);
          expect(g.photo.right, lessThanOrEqualTo(g.size.width));
          expect(g.photo.bottom, lessThanOrEqualTo(g.size.height));
        }
      }
      final tall = plain.copyWith(canvasAspect: CanvasAspect.social);
      expect(
        FrameGeometry.resolve(land, tall.copyWith(canvasTop: 0)).photo.top,
        0,
      );
      expect(
        FrameGeometry.resolve(land, tall.copyWith(canvasTop: 1)).photo.bottom,
        2100,
      );
      expect(tall.active, isTrue);
      expect(plain.active, isFalse);
      final old = FrameStyle.fromJson({'version': 1, 'template': '07'});
      expect(old.canvasAspect, CanvasAspect.natural);
      expect(old.markLayout, isNull);
      final saved = FrameStyle.fromJson(
        tall
            .copyWith(
              markLayout: const MarkLayout(
                point: MarkPoint(.3, .8),
                darkInk: true,
              ),
            )
            .toJson(),
      );
      expect(saved.canvasAspect, CanvasAspect.social);
      expect(saved.markLayout!.point.x, .3);
      expect(saved.markLayout!.darkInk, isTrue);
      const large = PhotoData(path: '/large.jpg', width: 11000, height: 5000);
      expect(FrameGeometry.resolve(large, tall).supported, isFalse);
    },
  );

  test('Folio caption follows orientation and leaves no empty sidebar', () {
    const p = PhotoData(path: '/portrait.jpg', width: 640, height: 853);
    const l = PhotoData(path: '/land.jpg', width: 1680, height: 1027);
    const bare = FrameStyle(templateId: '15');
    final caption = bare.copyWith(signature: '画册');
    final small = FrameGeometry.resolve(p, bare);
    final side = FrameGeometry.resolve(p, caption);
    expect(side.size.width, greaterThan(small.size.width));
    expect(side.size.height, small.size.height);
    final wide = FrameGeometry.resolve(l, caption);
    expect(
      wide.size.height,
      greaterThan(FrameGeometry.resolve(l, bare).size.height),
    );
    expect(wide.size.width - wide.photo.right, wide.photo.left);
  });

  testWidgets('Watermark drag, keyboard, single-photo override and original', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(980, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final work = Workspace(TestPhotos());
    await tester.pumpWidget(LuokuanApp(work: work, systemIntegration: false));
    await tester.runAsync(work.chooseAndImport);
    work.setStyle(
      const FrameStyle(
        templateId: '07',
        signature: '署名',
        canvasAspect: CanvasAspect.social,
        markLayout: MarkLayout(),
      ),
    );
    await tester.pumpAndSettle();
    final handle = find.byKey(const Key('watermark-drag'));
    expect(handle, findsOneWidget);
    final bounds1 = tester.getCenter(handle);
    await tester.drag(handle, const Offset(-55, -72));
    await tester.pumpAndSettle();
    expect(tester.getCenter(handle).dy, lessThan(bounds1.dy - 30));
    final group = work.style.markLayout!.point;
    expect(group.y, lessThan(1));
    work.setCurrentMarkException(true);
    await tester.pumpAndSettle();
    await tester.tap(handle);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(work.current!.markPoint!.y, lessThan(group.y));
    expect(work.style.markLayout!.point, same(group));
    await tester.runAsync(() async => work.select(1));
    await tester.pumpAndSettle();
    expect(work.styleFor(work.current!).markLayout!.point, same(group));
    await tester.tap(find.text('原图'));
    await tester.pumpAndSettle();
    expect(handle, findsNothing);
    expect(work.style.canvasAspect, CanvasAspect.social);
    await tester.tap(find.text('成片'));
    await tester.pumpAndSettle();
    work.select(0);
    work.setCurrentMarkException(false);
    await tester.pumpAndSettle();
    expect(work.styleFor(work.current!).markLayout!.point, same(group));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    work.dispose();
  });

  test(
    'Unused caption space is not reserved; in-image signature keeps size',
    () {
      const empty = PhotoData(path: '/empty.png', width: 1200, height: 800);
      const full = PhotoData(
        path: '/full.jpg',
        width: 1200,
        height: 800,
        fields: {PhotoField.camera: 'Camera'},
      );
      for (final id in ['01', '03']) {
        final style = FrameStyle(templateId: id);
        final bare = FrameGeometry.resolve(empty, style);
        final captioned = FrameGeometry.resolve(full, style);
        expect(captioned.size.height, greaterThan(bare.size.height));
        expect(bare.size.height - bare.photo.bottom, bare.photo.top);
      }
      expect(
        FrameGeometry.resolve(empty, const FrameStyle(templateId: '07')).size,
        const Size(1200, 800),
      );
    },
  );

  testWidgets('Preview skips stale queued selections', (tester) async {
    final store = TestPhotos();
    final work = Workspace(store);
    await tester.pumpWidget(LuokuanApp(work: work, systemIntegration: false));
    await tester.runAsync(() async {
      store.holdFirstPreview = Completer<void>();
      await work.import([
        '/photos/land.jpg',
        '/photos/middle.jpg',
        '/photos/portrait.jpg',
      ]);
      work.select(1);
      work.select(2);
      expect(store.previewReads, ['/photos/land.jpg']);
      final ready = Completer<void>();
      void check() {
        if (work.current?.preview != null && !ready.isCompleted) {
          ready.complete();
        }
      }

      work.addListener(check);
      store.holdFirstPreview!.complete();
      await ready.future.timeout(const Duration(seconds: 5));
      work.removeListener(check);
      expect(store.previewReads, ['/photos/land.jpg', '/photos/portrait.jpg']);
    });
    await tester.pumpWidget(const SizedBox());
    work.dispose();
  });

  testWidgets('Favorites filter persists without selecting a template', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(980, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = TestPhotos();
    final work = Workspace(store);
    await tester.pumpWidget(LuokuanApp(work: work, systemIntegration: false));
    await tester.tap(find.byKey(const ValueKey('favorite-02')));
    await tester.pumpAndSettle();
    expect(work.favoriteTemplates, {'02'});
    expect(work.style.templateId, '01');
    await tester.tap(find.widgetWithText(TextButton, '收藏'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('favorite-01')), findsNothing);
    expect(find.byKey(const ValueKey('favorite-02')), findsOneWidget);
    final restored = Workspace(store);
    await restored.restore();
    expect(restored.favoriteTemplates, {'02'});
    await tester.tap(find.byKey(const ValueKey('favorite-02')));
    await tester.pumpAndSettle();
    expect(find.text('点模板卡片上的星标添加收藏'), findsOneWidget);
    work.useTemplate('01');
    work.useTemplate('02');
    work.useTemplate('01');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '最近'));
    await tester.pumpAndSettle();
    expect(work.recentTemplates, ['01', '02']);
    expect(find.byKey(const ValueKey('favorite-03')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    work.dispose();
    restored.dispose();
  });

  testWidgets(
    'Only the current photo overrides watermark text and presets remain global',
    (tester) async {
      final store = TestPhotos();
      final work = Workspace(store);
      await tester.pumpWidget(LuokuanApp(work: work, systemIntegration: false));
      await tester.runAsync(work.chooseAndImport);
      work.setWatermarkText(signature: '整组署名');
      work.setCurrentTextException(true);
      work.setWatermarkText(signature: '只有横图', subtitle: '说明文字');
      await tester.pumpAndSettle();
      final first = work.photos.first, second = work.photos.last;
      expect(work.styleFor(first).signature, '只有横图');
      expect(work.styleFor(second).signature, '整组署名');
      expect(work.styleFor(second).subtitle, isEmpty);
      await work.savePreset('全局模板');
      expect(work.presets.single.style.signature, '整组署名');
      expect(store.preferences, isNot(contains('只有横图')));
      work.setCurrentTextException(false);
      await tester.pumpAndSettle();
      expect(work.styleFor(first).signature, '整组署名');
      await tester.pumpWidget(const SizedBox());
      work.dispose();
    },
  );

  testWidgets('Shows output dimensions and batch actions keep the style', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(980, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final work = Workspace(TestPhotos());
    await tester.pumpWidget(LuokuanApp(work: work, systemIntegration: false));
    await tester.runAsync(() => work.chooseAndImport());
    work.setStyle(
      const FrameStyle(templateId: '07', border: false, signature: '署名'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('导出 2 张'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('jpeg-quality')), findsOneWidget);
    await tester.tap(find.text('PNG'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('jpeg-quality')), findsNothing);
    expect(find.text('成片尺寸 40–100 × 60 px · 按每张构图'), findsOneWidget);
    await tester.tap(find.text('当前照片'));
    await tester.pumpAndSettle();
    expect(find.text('成片尺寸 100 × 60 px'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    Future<void> pickAction(String label) async {
      await tester.tap(find.byKey(const Key('batch-actions')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await pickAction('移出当前照片');
    expect(work.current?.source.filename, 'portrait.jpg');
    expect(work.photos, hasLength(1));
    await pickAction('清空批次…');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(work.photos, hasLength(1));
    await pickAction('清空批次…');
    await tester.tap(find.text('清空批次'));
    await tester.pumpAndSettle();
    expect(work.photos, isEmpty);
    expect(work.style.signature, '署名');
    expect(find.text('将照片拖到这里'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    work.dispose();
  });

  testWidgets(
    'Two themes share state at desktop minimum size',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(980, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = TestPhotos();
      final work = Workspace(store);
      await tester.pumpWidget(LuokuanApp(work: work, systemIntegration: false));
      expect(find.text('Mat'), findsOneWidget);
      expect(find.text('将照片拖到这里'), findsOneWidget);
      await tester.runAsync(() => work.chooseAndImport());
      await tester.pumpAndSettle();
      expect(work.photos.length, 2);
      work.select(1);
      work.setStyle(work.style.copyWith(signature: '山野手记', border: false));
      work.editCurrent(PhotoField.iso, 'ISO 500');
      work.setOriginal(true);
      await tester.pumpAndSettle();
      for (final theme in ['亮色', '暗色']) {
        await tester.tap(find.text(theme));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: theme);
        expect(work.current!.source.filename, 'portrait.jpg');
        expect(work.current!.displayed.fields[PhotoField.iso], 'ISO 500');
        expect(work.style.signature, '山野手记');
        expect(work.style.border, isFalse);
        expect(work.original, isTrue);
      }
      await work.savePreset(' 我的签名 ');
      await tester.pumpAndSettle();
      expect(work.presets.single.style.signature, '山野手记');
      expect(store.preferences, isNot(contains('ISO 500')));
      expect(store.preferences, isNot(contains('portrait.jpg')));
      final restored = Workspace(store);
      await restored.restore();
      expect(restored.presets.single.name, '我的签名');
      expect(restored.photos, isEmpty);
      expect(restored.appearance, Appearance.dark);
      expect(restored.view, WorkspaceView.list);
      await tester.pumpWidget(const SizedBox());
      work.dispose();
      restored.dispose();
    },
  );
}
