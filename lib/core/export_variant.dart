import 'models.dart';

/// A reusable output configuration, not a saved folder or an input file.
class ExportVariant {
  const ExportVariant({
    required this.suffix,
    this.format = OutputFormat.jpeg,
    this.maxLongEdge,
    this.quality = 95,
    this.preserve = true,
  });

  static const limit = 4;
  static const defaults = [
    ExportVariant(suffix: 'full'),
    ExportVariant(
      suffix: 'share',
      maxLongEdge: 2048,
      quality: 85,
      preserve: false,
    ),
  ];
  static final _suffix = RegExp(r'^[A-Za-z0-9_-]{1,20}$');

  final String suffix;
  final OutputFormat format;
  final int? maxLongEdge;
  final int quality;
  final bool preserve;

  bool get valid =>
      _suffix.hasMatch(suffix) &&
      (maxLongEdge == null || (maxLongEdge! >= 256 && maxLongEdge! <= 12000)) &&
      quality >= 55 &&
      quality <= 100;

  static bool acceptable(List<ExportVariant> variants) =>
      variants.length >= 2 &&
      variants.length <= limit &&
      variants.every((v) => v.valid) &&
      variants.map((v) => v.suffix.toLowerCase()).toSet().length ==
          variants.length;

  ExportOptions at(String directory, {String? filenameStem}) => ExportOptions(
    directory: directory,
    format: format,
    maxLongEdge: maxLongEdge,
    jpegQuality: quality,
    preserve: preserve,
    filenameStem: filenameStem,
    filenameSuffix: suffix,
  );

  Map<String, Object?> toJson() => {
    'suffix': suffix,
    'format': format.name,
    if (maxLongEdge != null) 'edge': maxLongEdge,
    'quality': quality,
    'preserve': preserve,
  };

  factory ExportVariant.fromJson(Map<Object?, Object?> json) => ExportVariant(
    suffix: json['suffix'] as String,
    format: OutputFormat.values.byName(json['format'] as String),
    maxLongEdge: json['edge'] as int?,
    quality: json['quality'] as int,
    preserve: json['preserve'] as bool,
  );
}
