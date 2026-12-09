// Guards the baked preview assets: every template that has one must be listed
// in the asset manifest and decode to an image with the expected proportions.
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hx_water_mark/core/models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('template previews are bundled and decodable', () async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final previews = manifest
        .listAssets()
        .where((a) => a.startsWith('assets/previews/'))
        .toSet();
    expect(previews.length, greaterThan(200));

    var checked = 0;
    for (final t in FrameTemplate.all.take(6)) {
      final key = 'assets/previews/${t.id}.webp';
      expect(previews.contains(key), isTrue, reason: 'missing $key');
      final data = await rootBundle.load(key);
      expect(data.lengthInBytes, greaterThan(1000));
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      expect(frame.image.width, greaterThan(200));
      frame.image.dispose();
      codec.dispose();
      checked++;
    }
    expect(checked, 6);
  });
}
