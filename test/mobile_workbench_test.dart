import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/workspace.dart';
import 'package:hx_water_mark/main.dart';
import 'package:hx_water_mark/ui/proof.dart';

import 'widget_test.dart' show TestPhotos;

Future<Workspace> start(WidgetTester t, {double width = 390}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 820);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final w = Workspace(TestPhotos())..setAppearance(Appearance.dark);
  await t.pumpWidget(LuokuanApp(work: w, systemIntegration: false));
  await t.runAsync(w.chooseAndImport);
  await t.pumpAndSettle();
  addTearDown(w.dispose);
  return w;
}

Future<void> press(WidgetTester t, Finder f) async {
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Phone: separate brand and text controls', (t) async {
    await start(t);
    await press(t, find.textContaining('继续编辑').first);
    await press(t, find.text('标识'));
    expect(
      find.byKey(const ValueKey('brand-logo-mode-template')),
      findsOneWidget,
    );
    expect(find.text('导入 PNG 标识'), findsOneWidget);
    expect(find.text('添加个人署名'), findsNothing);
    await press(t, find.text('文字'));
    expect(find.text('添加个人署名'), findsOneWidget);
    expect(find.text('导入 PNG 标识'), findsNothing);
    await press(t, find.text('细节'));
    expect(find.text('边框'), findsOneWidget);
    expect(find.text('仅本张模板'), findsOneWidget);
  });

  testWidgets('Phone: favorites never change selection or batch', (t) async {
    final w = await start(t);
    w.toggleMarked(w.photos.last);
    await t.pumpAndSettle();
    await press(t, find.text('全部'));
    await press(t, find.byTooltip('收藏 黑底双列').first);
    expect(w.favoriteTemplates, {'02'});
    expect(w.style.templateId, '01');
    await press(t, find.byTooltip('我的收藏'));
    expect(find.byTooltip('收藏 白底双列'), findsNothing);
    await press(t, find.byTooltip('取消收藏 黑底双列').first);
    expect(find.text('还没有收藏的模板'), findsOneWidget);
    expect(w.markedPhotos, [w.photos.last]);
  });

  testWidgets('Phone: review, compare and export only the picked photo', (
    t,
  ) async {
    final w = await start(t);
    w.toggleMarked(w.photos.last);
    await t.pumpAndSettle();
    await press(t, find.textContaining('继续编辑').first);
    expect(w.current, same(w.photos.last));
    final style = w.style;
    await press(t, find.byTooltip('查看原图'));
    expect(
      t
          .widget<Proof>(find.byWidgetPredicate((x) => x is Proof && x.onStage))
          .original,
      isTrue,
    );
    expect(w.style, same(style));
    await press(t, find.byTooltip('查看成片'));
    expect(w.original, isFalse);
    await press(t, find.text('导出'));
    expect(find.text('导出 1 张'), findsOneWidget);
    await press(t, find.text('取消'));
    await press(t, find.byTooltip('返回选择'));
    await press(t, find.byTooltip('批次操作'));
    await press(t, find.text('清空当前批次'));
    expect(w.photos.length, 2);
    await press(t, find.text('取消'));
    expect(w.markedCount, 1);
    await press(t, find.byTooltip('批次操作'));
    await press(t, find.text('清空当前批次'));
    await press(t, find.text('清空批次'));
    expect(w.photos, isEmpty);
  });

  testWidgets('Phone: live template proofs, look strength and retained batch', (
    t,
  ) async {
    final w = await start(t, width: 360);
    await press(t, find.textContaining('继续编辑').first);
    expect(find.byType(TemplateProof), findsWidgets);
    expect(
      t
          .widgetList<Proof>(find.byType(Proof))
          .where((p) => p.thumb)
          .every((p) => p.entry == w.current),
      isTrue,
    );
    await press(t, find.text('滤镜'));
    await press(t, find.byKey(const ValueKey('look-amber')));
    expect(w.style.look, PhotoLook.amber);
    final slider = find.byKey(const Key('look-strength'));
    await t.tapAt(t.getCenter(slider));
    await t.pumpAndSettle();
    expect(w.style.lookStrength, closeTo(.5, .04));
    await press(t, find.text('模板'));
    expect(
      t
          .widgetList<Proof>(find.byType(Proof))
          .every((p) => p.style.look == PhotoLook.amber),
      isTrue,
    );
    await press(t, find.byTooltip('收藏 白底双列'));
    expect(w.favoriteTemplates, {'01'});
    await press(t, find.text('滤镜'));
    await press(t, find.byKey(const ValueKey('look-none')));
    expect(w.style.look, PhotoLook.none);
    expect(w.photos.length, 2);
  });
  testWidgets('Phone: system back, picker, narrow export and collage layouts', (
    t,
  ) async {
    final w = await start(t, width: 360);
    w.markBatch(true);
    await t.pumpAndSettle();
    await press(t, find.textContaining('继续编辑').first);
    await press(t, find.text('导出'));
    expect(find.text('导出 2 张'), findsOneWidget);
    await press(t, find.text('取消'));
    await press(t, find.byTooltip('更多操作'));
    await press(t, find.text('拼图'));
    expect(find.text('拼图水印'), findsOneWidget);
    await press(t, find.text('关闭'));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('编辑已选 · 2 张'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byTooltip('我的收藏'), findsOneWidget);
  });

  testWidgets(
    'New imports preserve prior selection, swipe uses the selected sequence',
    (t) async {
      final w = await start(t, width: 375);
      w.toggleMarked(w.photos.first);
      await t.runAsync(() => w.import(['/photos/third.jpg'], markNew: true));
      await t.pumpAndSettle();
      expect(w.markedPhotos, [w.photos.first, w.photos.last]);
      await press(t, find.textContaining('继续编辑').first);
      final stage = find.byWidgetPredicate((x) => x is Proof && x.onStage);
      await t.fling(stage, const Offset(-255, 0), 1000);
      await t.pumpAndSettle();
      expect(w.current, same(w.photos.last));
      expect(w.markedCount, 2);
      await press(t, find.text('文字'));
      t.view.viewInsets = const FakeViewPadding(bottom: 305);
      addTearDown(t.view.resetViewInsets);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Gallery searches the full catalogue and preserves a choice on entering the darkroom',
    (t) async {
      final w = await start(t, width: 320);
      expect(find.text('导入照片'), findsOneWidget);
      await press(t, find.byTooltip('搜索模板'));
      await t.enterText(find.byType(TextField), '黑底双列');
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('template-14')), findsNothing);
      await press(t, find.byKey(const ValueKey('template-02')));
      expect(w.style.templateId, '02');
      expect(find.byTooltip('收藏 黑底双列'), findsOneWidget);
      expect(find.byType(TemplateProof), findsWidgets);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Comparison uses the marked sequence, renders the new photo, and preserves per-photo exceptions',
    (t) async {
      final w = await start(t, width: 360);
      w.toggleMarked(w.photos.first);
      await t.runAsync(() => w.import(['/photos/third.jpg'], markNew: true));
      w.setCurrentTemplateException(true);
      await t.pumpAndSettle();
      await press(t, find.text('继续编辑'));
      await press(t, find.text('同图对比'));
      expect(find.byKey(const ValueKey('proof-photo-2')), findsNothing);
      await press(t, find.byKey(const ValueKey('template-02')));
      expect(w.style.templateId, '01');
      expect(w.photos.first.templateOverride, '02');
      await press(t, find.byKey(const ValueKey('proof-photo-1')));
      expect(w.current, same(w.photos.last));
      final previews = t.widgetList<Proof>(find.byType(Proof));
      expect(previews.length, greaterThan(1));
      expect(previews.every((p) => p.thumb && p.entry == w.current), isTrue);
      await press(t, find.byTooltip('收藏 白底双列').first);
      await press(t, find.text('完成'));
      expect(w.markedPhotos, [w.photos.first, w.photos.last]);
      expect(w.favoriteTemplates, {'01'});
      expect(find.byTooltip('返回选择'), findsOneWidget);
      await press(t, find.text('同图对比'));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byTooltip('返回选择'), findsOneWidget);
    },
  );

  testWidgets(
    'Desktop proofing uses actual per-photo styles and the six tools keep the same batch',
    (t) async {
      final w = await start(t, width: 980);
      w.setCurrentTemplateException(true);
      w.useTemplate('10');
      await t.pumpAndSettle();
      expect(find.text('整组校样'), findsOneWidget);
      for (var i = 0; i < 2; i++) {
        final cell = find.byKey(ValueKey('proof-photo-$i'));
        final proof = t.widget<Proof>(
          find.descendant(of: cell, matching: find.byType(Proof)),
        );
        expect(proof.entry, same(w.photos[i]));
        expect(proof.style.templateId, i == 0 ? '10' : '01');
        expect(proof.thumb, isTrue);
      }
      await press(t, find.byKey(const ValueKey('proof-photo-1')));
      expect(w.current, same(w.photos.last));
      for (final name in ['滤镜', '标识', '文字', '细节', '参数', '模板']) {
        await press(t, find.text(name).first);
        expect(t.takeException(), isNull, reason: name);
      }
      expect(w.photos.first.templateOverride, '10');
      expect(w.style.templateId, '01');
      expect(w.markedCount, 0);
      t.view.physicalSize = const Size(720, 540);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('同图对比'), findsOneWidget);
    },
  );
}
