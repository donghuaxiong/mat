import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/models.dart';
import 'package:hx_water_mark/core/brand_camera_pages.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const p = PhotoData(path: '/primary', width: 2700, height: 1800);
  const ricoh = BrandWatermarkTemplate(
    'ricoh-test',
    'Ricoh page',
    'ricoh',
    'ricoh-griv',
    BrandWatermarkLayout.ricohCameraPage,
    '273-1',
    cameraBodyTemplateId: '53',
  );
  const hybrid = BrandWatermarkTemplate(
    'hybrid-test',
    '907X × Fuji',
    'fujifilm',
    'fujifilm',
    BrandWatermarkLayout.hybridCameraPage,
    '248-1',
    cameraBodyTemplateId: '39',
  );
  const diptych = BrandWatermarkTemplate(
    'diptych-test',
    'RICON two photos',
    'ricoh',
    'ricoh-griv',
    BrandWatermarkLayout.ricohMonochromeDiptych,
    '275-1',
    requiresSecondPhoto: true,
  );
  test('Reference camera-page geometry and every aspect remain complete', () {
    final g = BrandCameraPages.geometry(p, const FrameStyle(), ricoh);
    expect(g.size, const ui.Size(2700, 3600));
    expect(g.primaryPhoto.top, closeTo(2700 * 2442 / 3665, .01));
    expect(g.primaryPhoto.size, const ui.Size(2700, 1800));
    expect(g.body!.left, closeTo(2700 * 439 / 3665, .01));
    expect(g.body!.top, closeTo(2700 * 382 / 3665, .01));
    const source = PhotoData(path: '/source', width: 603, height: 453);
    final h = BrandCameraPages.geometry(source, const FrameStyle(), hybrid);
    expect(h.size.width, closeTo(1026, 1));
    expect(h.size.height, closeTo(1368, 1));
    expect(
      h.primaryPhoto.width / h.primaryPhoto.height,
      closeTo(603 / 453, 1e-10),
    );
    for (final size in [(600, 900), (900, 600), (6000, 4000), (12000, 16000)]) {
      final data = PhotoData(path: '/p', width: size.$1, height: size.$2);
      for (final t in [ricoh, hybrid, diptych]) {
        final g = BrandCameraPages.geometry(data, const FrameStyle(), t);
        expect(g.size.longestSide, lessThanOrEqualTo(8193));
        expect(g.size.width * g.size.height, lessThan(36020000));
        expect(
          g.primaryPhoto.width / g.primaryPhoto.height,
          closeTo(data.width / data.height, 1e-8),
        );
        final plain = BrandCameraPages.geometry(
          data,
          const FrameStyle(border: false),
          t,
        );
        expect(
          plain.size,
          ui.Size(data.width.toDouble(), data.height.toDouble()),
        );
      }
    }
  });
  test('273-1 matches the native canvas and confines the crop to the LCD', () {
    const reference = PhotoData(
      path: '/reference.jpg',
      width: 3665,
      height: 2443,
    );
    const portrait = PhotoData(path: '/portrait.jpg', width: 600, height: 900);
    const style = FrameStyle(templateId: '222');
    final g = BrandCameraPages.geometry(reference, style, ricoh);
    expect(g.size, const ui.Size(3665, 4885));
    expect(g.primaryPhoto, const ui.Rect.fromLTWH(0, 2442, 3665, 2443));
    expect(g.body!.topLeft, const ui.Offset(439, 382));
    expect(g.body!.width, 2787);
    expect(g.screenPhoto?.topLeft, g.screen?.topLeft);
    expect(g.screenPhoto?.width, g.screen?.width);
    expect(g.screenPhoto!.height, greaterThan(g.screen!.height));
    expect(
      g.screenPhoto!.width / g.screenPhoto!.height,
      closeTo(3665 / 2443, 1e-9),
    );
    final other = BrandCameraPages.geometry(portrait, style, ricoh);
    expect(other.screenPhoto, isNull);
    expect(other.primaryPhoto.size, const ui.Size(600, 900));
    final color = BrandCameraPages.geometry(
      p,
      const FrameStyle(templateId: '223'),
      FrameTemplate.byId('223') as BrandWatermarkTemplate,
    );
    expect(color.primaryPhoto, const ui.Rect.fromLTWH(0, 1800, 2700, 1800));
    expect(color.body?.topLeft, const ui.Offset(321, 276));
    expect(color.screenPhoto, isNull);
  });
  test(
    'Double photo paint rejects missing/same source and uses two real colors',
    () async {
      Future<ui.Image> make(int w, int h, ui.Color color) async {
        final rec = ui.PictureRecorder();
        ui.Canvas(rec).drawColor(color, ui.BlendMode.src);
        final pic = rec.endRecording();
        final image = await pic.toImage(w, h);
        pic.dispose();
        return image;
      }

      final a = await make(300, 200, const ui.Color(0xffff0000));
      final b = await make(200, 300, const ui.Color(0xff0000ff));
      const p = PhotoData(path: '/primary', width: 300, height: 200);
      const secondary = PhotoData(path: '/secondary', width: 200, height: 300);
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec);
      try {
        expect(
          () => BrandCameraPages.paint(c, a, p, const FrameStyle(), diptych),
          throwsStateError,
        );
        expect(
          () => BrandCameraPages.paint(
            c,
            a,
            p,
            const FrameStyle(),
            diptych,
            secondary: b,
            secondaryPhoto: p,
          ),
          throwsStateError,
        );
        BrandCameraPages.paint(
          c,
          a,
          p,
          const FrameStyle(watermark: false),
          diptych,
          secondary: b,
          secondaryPhoto: secondary,
        );
        final pic = rec.endRecording();
        final image = await pic.toImage(300, 650);
        pic.dispose();
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        int channel(int x, int y, int channel) =>
            bytes.getUint8((y * 300 + x) * 4 + channel);
        expect(channel(150, 100, 0), 255);
        expect(channel(150, 100, 2), 0);
        expect(channel(150, 400, 0), 0);
        expect(channel(150, 400, 2), 255);
        image.dispose();
      } finally {
        a.dispose();
        b.dispose();
      }
    },
  );
}
