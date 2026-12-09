import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/collage.dart';
import 'package:hx_water_mark/core/frame_renderer.dart';
import 'package:hx_water_mark/core/models.dart';

void main() {
  test('All registered frames preserve complete synthetic photo geometry', () {
    var fractionalEdges = 0;
    for (final size in [
      const Size(720, 480),
      const Size(320, 480),
      const Size(390, 390),
    ]) {
      final photo = PhotoData(
        path: '/synthetic.jpg',
        width: size.width.toInt(),
        height: size.height.toInt(),
      );
      for (final template in FrameTemplate.all) {
        final g = FrameGeometry.resolve(
          photo,
          FrameStyle(templateId: template.id, signature: '合成测试'),
        );
        final why =
            'template=${template.id}, width=${g.photo.width.toStringAsPrecision(17)}, height=${g.photo.height.toStringAsPrecision(17)}';
        if (g.photo.size != size && fractionalEdges++ < 6) {
          // Keep the observed IEEE-754 subtraction delta in the actual test log.
          // ignore: avoid_print
          print('MAT_GEOMETRY_FLOAT $why');
        }
        if (template is BrandWatermarkTemplate && template.cameraPage) {
          // New composite pages may contain-scale inside a physical screen;
          // legacy172 templates retain the strict pixel-dimension assertion.
          expect(
            g.photo.width / g.photo.height,
            closeTo(size.width / size.height, 1e-8),
            reason: why,
          );
        } else {
          expect(g.photo.width, closeTo(size.width, 1e-8), reason: why);
          expect(g.photo.height, closeTo(size.height, 1e-8), reason: why);
        }
        expect(g.photo.left, greaterThanOrEqualTo(0));
        expect(g.photo.top, greaterThanOrEqualTo(0));
        expect(g.photo.right, lessThanOrEqualTo(g.size.width + 1e-8));
        expect(g.photo.bottom, lessThanOrEqualTo(g.size.height + 1e-8));
      }
    }
  });

  test('Nonuniform collage cells are bounded, positive and nonoverlapping', () {
    for (var count = 2; count <= 12; count++) {
      for (final axis in CollageSplitAxis.values) {
        for (final aspect in CollageSplitAspect.values) {
          for (final bands in [2, 3, 4]) {
            final plan = CollagePlan.resolve(
              count: count,
              layout: CollageLayout.splitGrid,
              gap: .025,
              maxEdge: 1800,
              split: CollageSplit(
                axis: axis,
                aspect: aspect,
                bandCount: bands,
                leadingCount: 2,
                extraCounts: const [2],
                weights: const [.5, 2, 1.1, 3],
              ),
            );
            expect(plan.cells, hasLength(count));
            for (var i = 0; i < count; i++) {
              final r = plan.cells[i];
              expect(r.isEmpty, isFalse);
              expect(r.left, greaterThanOrEqualTo(-1e-8));
              expect(r.top, greaterThanOrEqualTo(-1e-8));
              expect(r.right, lessThanOrEqualTo(plan.size.width + 1e-8));
              expect(r.bottom, lessThanOrEqualTo(plan.size.height + 1e-8));
              for (var j = 0; j < i; j++) {
                expect(
                  r.overlaps(plan.cells[j]),
                  isFalse,
                  reason: '$count $axis $aspect $bands cells $i/$j',
                );
              }
            }
          }
        }
      }
    }
  });
}
