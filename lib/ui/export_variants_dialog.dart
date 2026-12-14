import 'dart:io';

import 'package:flutter/material.dart';

import 'glass.dart';
import 'package:flutter/services.dart';

import '../core/export_variant.dart';
import '../core/frame_renderer.dart';
import '../core/models.dart';
import '../core/workspace.dart';
import '../platform/photo_platform.dart';
import 'desk_theme.dart';

typedef MultiExportSelection = ({
  List<ExportVariant> variants,
  String directory,
  String? filenameStem,
});

Future<MultiExportSelection?> showExportVariantsDialog(
  BuildContext context, {
  required Workspace work,
  required List<PhotoEntry> photos,
  String? folder,
  String? filenameStem,
}) {
  final geometries = [
    for (final photo in photos)
      FrameGeometry.resolve(
        photo.displayed,
        work.styleFor(photo),
        secondaryPhoto: work.brandSecondaryFor(photo)?.displayed,
        thirdPhoto: work.brandThirdFor(photo)?.displayed,
      ),
  ];
  return showGlassDialog<MultiExportSelection>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _VariantDialog(
      work: work,
      geometries: geometries,
      folder: folder,
      filenameStem: filenameStem,
      hdr: photos.any((p) => p.source.hdr),
      onlyComposite:
          photos.isNotEmpty &&
          photos.every((p) {
            final style = work.styleFor(p);
            final t = style.template;
            return style.border &&
                t is BrandWatermarkTemplate &&
                t.requiresSecondPhoto;
          }),
    ),
  );
}

class _VariantDraft {
  _VariantDraft(ExportVariant v)
    : suffix = v.suffix,
      format = v.format,
      edge = v.maxLongEdge?.toString() ?? '',
      quality = v.quality,
      preserve = v.preserve;

  String suffix, edge;
  OutputFormat format;
  int quality;
  bool preserve;

  ExportVariant get options => ExportVariant(
    suffix: suffix.trim(),
    format: format,
    maxLongEdge: edge.trim().isEmpty ? null : (int.tryParse(edge.trim()) ?? -1),
    quality: quality,
    preserve: preserve,
  );
}

class _VariantDialog extends StatefulWidget {
  const _VariantDialog({
    required this.work,
    required this.geometries,
    required this.folder,
    required this.filenameStem,
    required this.hdr,
    required this.onlyComposite,
  });

  final Workspace work;
  final List<FrameGeometry> geometries;
  final String? folder, filenameStem;
  final bool hdr, onlyComposite;

  @override
  State<_VariantDialog> createState() => _VariantDialogState();
}

class _VariantDialogState extends State<_VariantDialog> {
  late final List<_VariantDraft> _rows;
  String? _folder;
  String? _filenameStem;
  String? _error;
  bool _choosing = false;

  @override
  void initState() {
    super.initState();
    _rows = widget.work.exportVariants.map(_VariantDraft.new).toList();
    _folder = widget.folder;
    _filenameStem = widget.filenameStem;
    // The primary action is disabled until a folder is picked, and on a phone
    // the picker sits below the fold — seed it with the platform default.
    if (_folder == null) _primeFolder();
  }

  Future<void> _primeFolder() async {
    try {
      final suggested = await widget.work.platform.suggestedExportDirectory();
      if (mounted && _folder == null && suggested != null) {
        setState(() => _folder = suggested);
      }
    } catch (_) {
      // Leave it unset; the explicit picker still works.
    }
  }

  Future<void> _choose() async {
    if (_choosing) return;
    setState(() {
      _choosing = true;
      _error = null;
    });
    try {
      final folder = await widget.work.platform.chooseDirectory();
      if (mounted && folder != null) setState(() => _folder = folder);
    } catch (e) {
      if (mounted) setState(() => _error = stringifyError(e));
    } finally {
      if (mounted) setState(() => _choosing = false);
    }
  }

  String _summary(ExportVariant variant) {
    if (!variant.valid) return '请填写有效后缀、尺寸和画质。';
    var minWidth = 0, maxWidth = 0, minHeight = 0, maxHeight = 0, tooLarge = 0;
    for (final (i, g) in widget.geometries.indexed) {
      final size = g.outputSize(variant.maxLongEdge);
      final w = size.width.round(), h = size.height.round();
      if (i == 0 || w < minWidth) minWidth = w;
      if (i == 0 || h < minHeight) minHeight = h;
      if (w > maxWidth) maxWidth = w;
      if (h > maxHeight) maxHeight = h;
      if (!g.supportsOutput(variant.maxLongEdge)) tooLarge++;
    }
    String span(int min, int max) => min == max ? '$max' : '$min–$max';
    final dimensions =
        '${span(minWidth, maxWidth)} × ${span(minHeight, maxHeight)} px';
    return tooLarge == 0 ? dimensions : '$dimensions · $tooLarge 张超限，将跳过';
  }

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    // Under ~700dp the desktop rows no longer fit: labels truncate to "最…"
    // and the footer buttons crowd each other.
    final compact = isCompactScreen(context);
    final variants = [for (final row in _rows) row.options];
    final canExport = ExportVariant.acceptable(variants);
    final photoCount = widget.geometries.length;
    return PopScope(
      canPop: !_choosing,
      child: AlertDialog(
        insetPadding: compact ? EdgeInsets.zero : null,
        title: const Text('多规格导出'),
        scrollable: true,
        content: SizedBox(
          width: dialogWidth(context, 490),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '$photoCount 张照片 · 每张输出 ${_rows.length} 套。所有规格沿用当前成片样式。',
                style: c.meta(12),
              ),
              if (widget.hdr)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('所选照片可能含 HDR，本版按 SDR 导出。'),
                ),
              if (compact) ...[
                const SizedBox(height: 8),
                _folderBlock(c, compact),
                const SizedBox(height: 6),
              ],
              const SizedBox(height: 10),
              for (final (i, row) in _rows.indexed)
                Padding(
                  key: ObjectKey(row),
                  padding: const EdgeInsets.only(bottom: 9),
                  child: _variantCard(c, row, i, variants[i], compact: compact),
                ),
              if (compact) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: DeskButton(
                    '添加规格',
                    icon: Icons.add,
                    onTap: _rows.length >= ExportVariant.limit
                        ? null
                        : () => setState(_addVariant),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('后缀不可重复；用英文字母、数字、- 或 _。', style: c.meta(11)),
                ),
              ] else
                Row(
                  children: [
                    DeskButton(
                      '添加规格',
                      icon: Icons.add,
                      onTap: _rows.length >= ExportVariant.limit
                          ? null
                          : _addVariant,
                    ),
                    const SizedBox(width: 8),
                    const Flexible(child: Text('后缀不可重复；用英文字母、数字、- 或 _。')),
                  ],
                ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: _filenameStem,
                maxLength: 60,
                decoration: const InputDecoration(
                  labelText: '共同文件名前缀（可选）',
                  hintText: '留空使用原文件名；成片另加规格后缀',
                  counterText: '',
                ),
                onChanged: (value) => _filenameStem = value,
              ),
              if (!compact) ...[
                const SizedBox(height: 10),
                _folderBlock(c, compact),
              ],
              if (_error != null)
                Text(_error!, style: TextStyle(color: c.danger)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _choosing ? null : () => Navigator.pop(context),
            child: const Text('返回'),
          ),
          DeskButton(
            '导出 ${photoCount * _rows.length} 个文件',
            icon: Icons.ios_share,
            primary: true,
            onTap: _folder == null || _choosing || !canExport || photoCount == 0
                ? null
                : () => Navigator.pop(context, (
                    variants: List<ExportVariant>.unmodifiable(variants),
                    directory: _folder!,
                    filenameStem: _filenameStem?.trim(),
                  )),
          ),
        ],
      ),
    );
  }

  Widget _folderBlock(DeskColors c, bool compact) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          DeskButton(
            '选择文件夹',
            icon: Icons.folder_open_outlined,
            onTap: _choosing ? null : _choose,
          ),
          if (!compact) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Tooltip(
                message: _folder ?? '尚未选择文件夹',
                child: Text(
                  _folder?.split(Platform.pathSeparator).last ?? '尚未选择文件夹',
                  overflow: TextOverflow.ellipsis,
                  style: c.meta(12),
                ),
              ),
            ),
          ],
        ],
      ),
      if (compact)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            _folder?.split(Platform.pathSeparator).last ?? '尚未选择文件夹',
            overflow: TextOverflow.ellipsis,
            style: c.meta(11),
          ),
        ),
    ],
  );

  void _addVariant() {
    setState(() {
      final occupied = _rows
          .map((row) => row.suffix.trim().toLowerCase())
          .toSet();
      var n = _rows.length + 1;
      while (occupied.contains('out$n')) {
        n++;
      }
      _rows.add(
        _VariantDraft(ExportVariant(suffix: 'out$n', format: OutputFormat.png)),
      );
    });
  }

  Widget _variantCard(
    DeskColors c,
    _VariantDraft row,
    int index,
    ExportVariant variant, {
    required bool compact,
  }) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border.all(color: c.line),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(11, 5, 11, 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '规格 ${index + 1}',
                  style: c.label(12, FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: '移除规格 ${index + 1}',
                onPressed: _rows.length <= 2
                    ? null
                    : () => setState(() => _rows.remove(row)),
                icon: const Icon(Icons.remove_circle_outline, size: 17),
              ),
            ],
          ),
          // Three side-by-side fields collapse to "最…" on a phone, so the
          // suffix takes its own row once the dialog is narrow.
          if (compact) ...[
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: GlassDropdown(
                    value: row.format,
                    expand: true,
                    label: '格式',
                    items: [
                      for (final format in OutputFormat.values)
                        DropdownMenuItem(
                          value: format,
                          child: Text(format.label),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => row.format = value);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    initialValue: row.edge,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(5),
                    ],
                    decoration: const InputDecoration(
                      labelText: '最长边',
                      hintText: '原尺寸',
                    ),
                    onChanged: (value) => setState(() => row.edge = value),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextFormField(
              initialValue: row.suffix,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9_-]')),
                LengthLimitingTextInputFormatter(20),
              ],
              decoration: const InputDecoration(labelText: '文件名后缀'),
              onChanged: (value) => setState(() => row.suffix = value),
            ),
          ] else
            Row(
              children: [
                Expanded(
                  child: GlassDropdown(
                    value: row.format,
                    expand: true,
                    label: '格式',
                    items: [
                      for (final format in OutputFormat.values)
                        DropdownMenuItem(
                          value: format,
                          child: Text(format.label),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => row.format = value);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    initialValue: row.edge,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(5),
                    ],
                    decoration: const InputDecoration(
                      labelText: '最长边（px）',
                      hintText: '留空＝原尺寸',
                    ),
                    onChanged: (value) => setState(() => row.edge = value),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    initialValue: row.suffix,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                        RegExp(r'[A-Za-z0-9_-]'),
                      ),
                      LengthLimitingTextInputFormatter(20),
                    ],
                    decoration: const InputDecoration(labelText: '文件名后缀'),
                    onChanged: (value) => setState(() => row.suffix = value),
                  ),
                ),
              ],
            ),
          if (row.format.lossy) ...[
            const SizedBox(height: 7),
            Row(
              children: [
                Text('画质 ${row.quality}%', style: c.meta(12)),
                Expanded(
                  child: SizedBox(
                    height: 26,
                    child: Slider(
                      value: row.quality.toDouble(),
                      min: 55,
                      max: 100,
                      divisions: 9,
                      semanticFormatterCallback: (v) => '${v.round()}%',
                      onChanged: (v) => setState(() => row.quality = v.round()),
                    ),
                  ),
                ),
              ],
            ),
          ],
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(
              widget.onlyComposite
                  ? '多照片成片不继承单张拍摄信息'
                  : (compact ? '保留拍摄信息（无 GPS）' : '保留基础拍摄信息（不含 GPS）'),
            ),
            value: !widget.onlyComposite && row.preserve,
            onChanged: widget.onlyComposite
                ? null
                : (v) => setState(() => row.preserve = v == true),
          ),
          Text(_summary(variant), style: c.meta(12)),
        ],
      ),
    ),
  );
}
