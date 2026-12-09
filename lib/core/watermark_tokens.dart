import 'models.dart';

enum WatermarkToken {
  make('设备品牌', 'make'),
  camera('机型', 'camera'),
  lens('镜头', 'lens'),
  focal('焦距', 'focal'),
  aperture('光圈', 'aperture'),
  shutter('快门', 'shutter'),
  iso('感光度', 'iso'),
  date('拍摄日期', 'date'),
  ev('曝光补偿', 'ev'),
  whiteBalance('白平衡', 'white_balance'),
  flash('闪光灯', 'flash'),
  filename('文件名', 'filename'),
  ordinal('序号', 'index'),
  size('照片尺寸', 'size');

  const WatermarkToken(this.label, this.key);
  final String label, key;
  String get placeholder => '{{$key}}';
}

final _placeholder = RegExp(r'\{\{([a-z_]+)\}\}');
final _separator = RegExp(r'\s*[·｜|]\s*');
final _exifDate = RegExp(r'^(\d{4})[:-](\d\d)[:-](\d\d)');

String _captureDate(PhotoData photo) {
  final raw = (photo.fields[PhotoField.captureDate] ?? photo.date ?? '').trim();
  final m = _exifDate.firstMatch(raw);
  return m == null ? raw : '${m[1]}-${m[2]}-${m[3]}';
}

String expandWatermarkText(String raw, PhotoData photo, int ordinal) {
  if (!raw.contains('{{')) return raw;
  String field(PhotoField f) => (photo.fields[f] ?? '').trim();
  final dot = photo.filename.lastIndexOf('.');
  final values = {
    'make': field(PhotoField.make),
    'camera': field(PhotoField.camera),
    'lens': field(PhotoField.lens),
    'focal': field(PhotoField.focal),
    'aperture': field(PhotoField.aperture),
    'shutter': field(PhotoField.shutter),
    'iso': field(PhotoField.iso),
    'date': _captureDate(photo),
    'ev': field(PhotoField.exposureBias),
    'white_balance': field(PhotoField.whiteBalance),
    'flash': field(PhotoField.flash),
    'filename': dot > 0 ? photo.filename.substring(0, dot) : photo.filename,
    'index': ordinal > 0 ? ordinal.toString().padLeft(2, '0') : '',
    'size': '${photo.width} × ${photo.height}',
  };
  return raw
      .split(_separator)
      .map((piece) {
        return piece
            .replaceAllMapped(_placeholder, (m) => values[m[1]] ?? m[0]!)
            .trim();
      })
      .where((part) => part.isNotEmpty)
      .join(' · ');
}

bool containsWatermarkTokens(FrameStyle style) =>
    style.signature.contains('{{') ||
    style.subtitle.contains('{{') ||
    style.textLayers.any((l) => l.text.contains('{{')) ||
    style.recipeOptions.finishing.leftText.contains('{{') ||
    style.recipeOptions.finishing.rightText.contains('{{') ||
    style.recipeOptions.finishing.stripText.contains('{{');

FrameStyle resolveWatermarkTokens(
  FrameStyle raw,
  PhotoData photo,
  int ordinal,
) {
  if (!containsWatermarkTokens(raw)) return raw;
  final fine = raw.recipeOptions.finishing;
  return raw.copyWith(
    recipeOptions: raw.recipeOptions.copyWith(
      finishing: fine.copyWith(
        leftText: expandWatermarkText(fine.leftText, photo, ordinal),
        rightText: expandWatermarkText(fine.rightText, photo, ordinal),
        stripText: expandWatermarkText(fine.stripText, photo, ordinal),
      ),
    ),
    signature: expandWatermarkText(raw.signature, photo, ordinal),
    subtitle: expandWatermarkText(raw.subtitle, photo, ordinal),
    textLayers: [
      for (final layer in raw.textLayers)
        layer.copyWith(text: expandWatermarkText(layer.text, photo, ordinal)),
    ],
  );
}
