import 'dart:convert';
import 'dart:io';

import 'models.dart';

const _kind = 'mat-photo-frame-template';
const _format = 1;
const _extension = '.mat-template.json';
const _limit = 1500000;

/// Largest template envelope Mat will read or write.
const int templateContentLimit = _limit;

/// The exchange envelope contains only the chosen style and its own logo.
Future<SavedStyle> readTemplateFile(String path) async {
  final file = File(path);
  if (!path.toLowerCase().endsWith('.json')) {
    throw const FormatException('请选择 Mat 模板 JSON 文件');
  }
  if (await file.length() > _limit) {
    throw const FormatException('模板超过 1.5 MB');
  }
  final reader = await file.open();
  final List<int> bytes;
  try {
    bytes = await reader.read(_limit + 1);
  } finally {
    await reader.close();
  }
  if (bytes.length > _limit) {
    throw const FormatException('模板超过 1.5 MB');
  }
  return decodeTemplate(utf8.decode(bytes));
}

/// Parse an already loaded envelope (mobile bridges hand over cached copies).
SavedStyle decodeTemplate(String source) {
  final root = jsonDecode(source);
  if (root is! Map || root['kind'] != _kind || root['format'] != _format) {
    throw const FormatException('不是受支持的 Mat 模板格式');
  }
  final rawName = root['name'];
  final rawStyle = root['style'];
  if (rawName is! String ||
      rawName.trim().isEmpty ||
      rawName.length > 40 ||
      rawStyle is! Map) {
    throw const FormatException('模板名称或样式无效');
  }
  final id = rawStyle['template'];
  if (id is! String || !FrameTemplate.all.any((item) => item.id == id)) {
    throw const FormatException('此模板所需的内置样式在当前 Mat 中不存在');
  }
  final styleVersion = rawStyle['version'];
  if (styleVersion is! int ||
      styleVersion < 1 ||
      styleVersion > FrameStyle.currentSchema) {
    throw const FormatException('模板样式版本不兼容');
  }
  final logo = rawStyle['logo'];
  if (logo != null) {
    SavedLogo.fromJson({'name': rawName.trim(), 'png': logo});
  }
  // Read only the explicitly supported style fields; unknown or path-like
  // fields in the envelope never trigger I/O or become workspace entries.
  return SavedStyle(rawName.trim(), FrameStyle.fromJson(rawStyle.cast()));
}

String encodeTemplate(SavedStyle preset) => const JsonEncoder.withIndent(
  '  ',
).convert({
  'kind': _kind,
  'format': _format,
  'name': preset.name,
  'style': preset.style.toJson(),
});

String templateStem(String name) {
  var stem = name
      .replaceAll(RegExp(r'[<>:"/\\|?*\u0000-\u001f]'), '-')
      .trim()
      .replaceFirst(RegExp(r'^\.+'), '');
  if (stem.isEmpty) stem = 'Mat 模板';
  return stem;
}

/// Use exclusive creation: if the name exists, keep it and append a suffix.
Future<String> writeTextFileUnique(
  String folder,
  String name,
  String content,
) async {
  final raw = utf8.encode(content);
  if (raw.length > _limit) {
    throw const FormatException('模板超过 1.5 MB');
  }
  final stem = templateStem(name);
  final join = folder.endsWith(Platform.pathSeparator)
      ? ''
      : Platform.pathSeparator;
  for (var n = 1; n <= 999; n++) {
    final path = '$folder$join$stem${n == 1 ? '' : ' ($n)'}$_extension';
    final file = File(path);
    try {
      await file.create(exclusive: true);
    } on PathExistsException {
      continue;
    }
    try {
      await file.writeAsBytes(raw, flush: true);
      return path;
    } catch (_) {
      try {
        await file.delete();
      } catch (_) {}
      rethrow;
    }
  }
  throw const FileSystemException('同名模板文件过多');
}

Future<String> writeTemplateFile(String folder, SavedStyle preset) =>
    writeTextFileUnique(folder, preset.name, encodeTemplate(preset));
