import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';

import 'glass.dart';
import 'package:flutter/services.dart';

import '../core/frame_renderer.dart';
import '../core/models.dart';
import '../core/workspace.dart';
import '../platform/photo_platform.dart';
import 'collage_dialog.dart';
import 'desk_theme.dart';
import 'export_variants_dialog.dart';
import 'inspector.dart';
import 'preset_library.dart';
import 'proof.dart';

class Workbench extends StatefulWidget {
  const Workbench({
    super.key,
    required this.work,
    this.systemIntegration = true,
  });
  final Workspace work;
  final bool systemIntegration;
  @override
  State<Workbench> createState() => _WorkbenchState();
}

class _WorkbenchState extends State<Workbench> {
  bool _panelOpen = true;
  bool _photosOpen = false;
  Workspace get w => widget.work;
  bool _hoverDrop = false;
  final Map<String, Uint8List> _dropScopes = {};
  bool _exportDialogOpen = false;
  bool _collageOpen = false;
  MacPhotoPlatform? _finderPlatform;
  final Set<String> _finderPending = {};
  bool _finderScheduled = false;
  bool _finderAccepting = false;
  bool _syncOpen = false;
  bool _presetsOpen = false;
  // Mobile bottom sheet: 0 photos, 1 templates, 2 inspector, null collapsed.
  int? _mobileTab = 1;

  @override
  void initState() {
    super.initState();
    final platform = w.platform;
    if (widget.systemIntegration &&
        Platform.isMacOS &&
        platform is MacPhotoPlatform) {
      _finderPlatform = platform;
      w.addListener(_scheduleFinderImports);
      commandsChannel.setMethodCallHandler((call) async {
        if (call.method == 'openFilesAvailable') await _takeFinderFiles();
      });
      unawaited(_takeFinderFiles());
    }
  }

  Future<void> _takeFinderFiles() async {
    final platform = _finderPlatform;
    if (platform == null || !mounted) return;
    try {
      final paths = await platform.takePendingOpenFiles();
      if (!mounted) {
        await platform.releaseFinderOpenFiles(paths);
        return;
      }
      _finderPending.addAll(paths);
      _scheduleFinderImports();
    } on MissingPluginException {
      // AppKit may be unavailable when the workbench is embedded.
    } catch (e) {
      if (mounted) w.note('Finder 导入失败：${stringifyError(e)}');
    }
  }

  void _scheduleFinderImports() {
    if (_finderPending.isEmpty ||
        !mounted ||
        w.busy ||
        _finderAccepting ||
        _finderScheduled ||
        _exportDialogOpen ||
        _collageOpen ||
        _syncOpen ||
        _presetsOpen) {
      return;
    }
    _finderScheduled = true;
    scheduleMicrotask(() async {
      _finderScheduled = false;
      if (!mounted ||
          w.busy ||
          _finderAccepting ||
          _finderPending.isEmpty ||
          _exportDialogOpen ||
          _collageOpen ||
          _syncOpen ||
          _presetsOpen) {
        return;
      }
      final batch = _finderPending.toList();
      _finderPending.clear();
      _finderAccepting = true;
      try {
        await w.importFiles(batch);
      } finally {
        final retained = mounted
            ? w.photos.map((p) => p.source.path).toSet()
            : <String>{};
        _releaseFinderScopes(
          batch.where((p) => !retained.contains(p)).toList(),
        );
        _finderAccepting = false;
        _scheduleFinderImports();
      }
    });
  }

  void _releaseFinderScopes(List<String> paths) {
    final platform = _finderPlatform;
    if (platform != null && paths.isNotEmpty) {
      unawaited(
        platform.releaseFinderOpenFiles(paths).catchError((Object _) {}),
      );
    }
  }

  Future<void> _openPresets() async {
    if (_presetsOpen ||
        _collageOpen ||
        _syncOpen ||
        _exportDialogOpen ||
        w.busy) {
      return;
    }
    _presetsOpen = true;
    try {
      await showPresetLibrary(context, w);
    } finally {
      _presetsOpen = false;
      _scheduleFinderImports();
    }
  }

  void _releaseDropScope(String path) {
    final mark = _dropScopes.remove(path);
    if (mark == null) return;
    unawaited(
      DesktopDrop.instance
          .stopAccessingSecurityScopedResource(bookmark: mark)
          .then<void>((_) {}, onError: (_) {}),
    );
  }

  Future<void> _batchAction(_BatchAction action) async {
    if (w.busy || w.current == null) return;
    if (action == _BatchAction.collage) {
      await _openCollage();
      return;
    }
    if (action == _BatchAction.synchronize) {
      await _syncDialog();
      return;
    }
    if (action == _BatchAction.markCurrent) {
      w.toggleMarked(w.current!);
      return;
    }
    if (action == _BatchAction.markAll || action == _BatchAction.clearMarks) {
      w.markBatch(action == _BatchAction.markAll);
      return;
    }
    if (action == _BatchAction.remove) {
      final path = w.current!.source.path;
      w.removeCurrent();
      _releaseDropScope(path);
      _releaseFinderScopes([path]);
      return;
    }
    final confirmed = await showGlassDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空批次？'),
        content: const Text('只移出列表，不删除原图。当前样式会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空批次'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || w.busy) return;
    final cleared = w.photos.map((p) => p.source.path).toList();
    w.clearBatch();
    _releaseFinderScopes(cleared);
    for (final path in _dropScopes.keys.toList()) {
      _releaseDropScope(path);
    }
  }

  Future<void> _openCollage() async {
    if (w.busy ||
        w.photos.length < 2 ||
        _exportDialogOpen ||
        _collageOpen ||
        _syncOpen ||
        _presetsOpen) {
      return;
    }
    _collageOpen = true;
    try {
      await showCollageDialog(context, w);
    } finally {
      _collageOpen = false;
      _scheduleFinderImports();
    }
  }

  Future<void> _syncDialog() async {
    final photo = w.current;
    if (photo == null ||
        w.busy ||
        w.photos.length < 2 ||
        _syncOpen ||
        _collageOpen ||
        _exportDialogOpen ||
        _presetsOpen) {
      return;
    }
    _syncOpen = true;
    try {
      bool text = false, position = false, fields = false, template = false;
      bool markedOnly = w.markedCount > 0 && w.markedCount < w.photos.length;
      final allowPosition = w.editableStyleFor(photo).markLayout != null;
      final count = photo.manualFields.length;
      final result =
          await showGlassDialog<
            ({
              bool text,
              bool position,
              bool fields,
              bool template,
              bool markedOnly,
            })
          >(
            context: context,
            builder: (context) => StatefulBuilder(
              builder: (context, update) => AlertDialog(
                title: const Text('批量应用当前照片设置'),
                scrollable: true,
                content: SizedBox(
                  width: dialogWidth(context, 365),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('只复制选中的设置，不复制别张照片的原始拍摄数据。'),
                      if (w.markedCount > 0) ...[
                        const SizedBox(height: 8),
                        DeskSegments(
                          value: markedOnly,
                          choices: [
                            DeskSegment(false, '整组 · ${w.photos.length} 张'),
                            DeskSegment(true, '勾选 · ${w.markedCount} 张'),
                          ],
                          onChanged: (v) => update(() => markedOnly = v),
                        ),
                      ],
                      CheckboxListTile(
                        title: const Text('当前模板'),
                        contentPadding: EdgeInsets.zero,
                        value: template,
                        onChanged: (v) => update(() => template = v == true),
                      ),
                      CheckboxListTile(
                        title: const Text('署名和副标题'),
                        contentPadding: EdgeInsets.zero,
                        value: text,
                        onChanged: (v) => update(() => text = v == true),
                      ),
                      CheckboxListTile(
                        title: const Text('图内水印位置'),
                        contentPadding: EdgeInsets.zero,
                        value: position,
                        onChanged: allowPosition
                            ? (v) => update(() => position = v == true)
                            : null,
                      ),
                      CheckboxListTile(
                        title: Text('手动填写的拍摄字段（$count 项）'),
                        contentPadding: EdgeInsets.zero,
                        value: fields,
                        onChanged: count > 0
                            ? (v) => update(() => fields = v == true)
                            : null,
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  FilledButton(
                    onPressed: text || position || fields || template
                        ? () => Navigator.pop(context, (
                            text: text,
                            position: position,
                            fields: fields,
                            template: template,
                            markedOnly: markedOnly,
                          ))
                        : null,
                    child: Text(
                      '应用到 ${markedOnly ? w.markedCount : w.photos.length} 张',
                    ),
                  ),
                ],
              ),
            ),
          );
      if (!mounted || result == null || w.current != photo) return;
      w.syncCurrent(
        text: result.text,
        position: result.position,
        fields: result.fields,
        template: result.template,
        markedOnly: result.markedOnly,
      );
    } finally {
      _syncOpen = false;
      _scheduleFinderImports();
    }
  }

  Future<void> _acceptDrop(DropDoneDetails event) async {
    if (w.busy ||
        _exportDialogOpen ||
        _collageOpen ||
        _syncOpen ||
        _presetsOpen) {
      return;
    }
    final paths = <String>[];
    for (final item in event.files) {
      final mark = item.extraAppleBookmark;
      if (Platform.isMacOS &&
          mark != null &&
          mark.isNotEmpty &&
          !_dropScopes.containsKey(item.path)) {
        try {
          if (await DesktopDrop.instance.startAccessingSecurityScopedResource(
            bookmark: mark,
          )) {
            if (mounted) {
              _dropScopes[item.path] = mark;
            } else {
              await DesktopDrop.instance.stopAccessingSecurityScopedResource(
                bookmark: mark,
              );
              return;
            }
          }
        } catch (_) {
          // A file already readable via the system may not need a scope.
          // The platform adapter reports a real read error per file.
        }
      }
      paths.add(item.path);
    }
    if (mounted) await w.importFiles(paths);
  }

  @override
  void dispose() {
    if (_finderPlatform != null) {
      _releaseFinderScopes(
        {..._finderPending, ...w.photos.map((p) => p.source.path)}.toList(),
      );
      _finderPending.clear();
      w.removeListener(_scheduleFinderImports);
      commandsChannel.setMethodCallHandler(null);
    }
    for (final mark in _dropScopes.values) {
      unawaited(
        DesktopDrop.instance
            .stopAccessingSecurityScopedResource(bookmark: mark)
            .then<void>((_) {}, onError: (_) {}),
      );
    }
    super.dispose();
  }

  bool get _mobile => Platform.isAndroid || Platform.isIOS;

  Widget _mobileBody(BuildContext context, DeskColors c, BoxConstraints box) {
    final tab = _mobileTab;
    final wide = box.maxWidth;
    final panelHeight = switch (tab) {
      1 => 152.0,
      2 => (box.maxHeight * .46).clamp(220.0, 460.0),
      0 => (box.maxHeight * .38).clamp(180.0, 360.0),
      _ => 0.0,
    };
    return SafeArea(
      child: Column(
        children: [
          _MobileTop(
            work: w,
            onImport: w.busy ? null : w.chooseAndImport,
            onExport: w.canExport && !w.importing ? _exportDialog : null,
            onPresets: w.busy ? null : _openPresets,
            onCollage: w.busy || w.photos.length < 2 ? null : _openCollage,
          ),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: _Stage(
                    work: w,
                    compact: true,
                    dragOn: false,
                    onBatchAction: _batchAction,
                  ),
                ),
                Positioned(
                  top: 4,
                  left: 0,
                  right: 0,
                  child: _StatusPill(
                    work: w,
                    onReport: _showReport,
                    onImportErrors: _importErrors,
                  ),
                ),
              ],
            ),
          ),
          if (tab != null)
            SizedBox(
              height: panelHeight,
              width: wide,
              child: switch (tab) {
                0 => _PhotoRail(work: w, width: wide),
                2 => Inspector(
                  work: w,
                  width: wide,
                  onPresetLibrary: _openPresets,
                ),
                _ => _TemplateStrip(work: w),
              },
            ),
          _MobileTabs(
            value: tab,
            onChanged: (next) =>
                setState(() => _mobileTab = _mobileTab == next ? null : next),
          ),
        ],
      ),
    );
  }

  static const _themes = [
    DeskSegment(Appearance.light, '亮色', Icons.light_mode_outlined),
    DeskSegment(Appearance.dark, '暗色', Icons.dark_mode_outlined),
  ];

  String _outputSize(List<PhotoEntry> targets, int? maxLongEdge) {
    if (targets.isEmpty) return '没有可导出的照片';
    final sizes = targets.map(
      (p) => FrameGeometry.resolve(
        p.displayed,
        w.styleFor(p),
        secondaryPhoto: w.brandSecondaryFor(p)?.displayed,
        thirdPhoto: w.brandThirdFor(p)?.displayed,
      ).outputSize(maxLongEdge),
    );
    final widths = sizes.map((s) => s.width.round()).toList()..sort();
    final heights = sizes.map((s) => s.height.round()).toList()..sort();
    String extent(List<int> values) => values.first == values.last
        ? '${values.first}'
        : '${values.first}–${values.last}';
    final mixed = widths.first != widths.last || heights.first != heights.last;
    return '成片尺寸 ${extent(widths)} × ${extent(heights)} px${mixed ? ' · 按每张构图' : ''}';
  }

  Future<void> _exportDialog() async {
    if (!w.canExport ||
        w.importing ||
        _exportDialogOpen ||
        _collageOpen ||
        _syncOpen ||
        _presetsOpen) {
      return;
    }
    setState(() => _exportDialogOpen = true);
    final currentTemplate = w.current == null
        ? w.style.template
        : w.editableStyleFor(w.current!).template;
    var scope =
        currentTemplate is BrandWatermarkTemplate &&
            currentTemplate.requiresSecondPhoto &&
            w.style.border
        ? _ExportScope.current
        : _ExportScope.all;
    final triptych = w.currentNeedsThirdPhoto;
    bool metadata = true;
    OutputFormat format = OutputFormat.jpeg;
    int jpegQuality = 95;
    int boundedEdge = 0;
    String customEdge = '';
    String filename = '';
    String? folder;
    String? error;
    bool choosing = false;
    if (_mobile) {
      try {
        folder = await w.platform.suggestedExportDirectory();
      } catch (_) {
        // The picker stays available when the default folder is unknown.
      }
      if (!mounted) return;
    }
    final config = await showGlassDialog<_ExportRequest>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final c = DeskColors.of(context);
          final targets = switch (scope) {
            _ExportScope.all => w.photos,
            _ExportScope.marked => w.markedPhotos,
            _ExportScope.current => <PhotoEntry>[?w.current],
          };
          final containsTriptych = targets.any(w.triptychFor);
          final inputsInvalid =
              (containsTriptych && targets.length != 1) ||
              targets.any(
                (entry) => w.triptychFor(entry) && !w.brandInputsReady(entry),
              );
          final containsPair = targets.any((entry) {
            final candidate = w.editableStyleFor(entry);
            return candidate.border &&
                candidate.template is BrandWatermarkTemplate &&
                (candidate.template as BrandWatermarkTemplate)
                    .requiresSecondPhoto;
          });
          final hdr = targets.any((p) => p.source.hdr);
          final maxLongEdge = boundedEdge == 0
              ? null
              : (boundedEdge == -1
                    ? int.tryParse(customEdge.trim())
                    : boundedEdge);
          final edgeInvalid =
              boundedEdge == -1 &&
              (maxLongEdge == null || maxLongEdge < 256 || maxLongEdge > 12000);
          final oversized = targets
              .where(
                (p) => !FrameGeometry.resolve(
                  p.displayed,
                  w.styleFor(p),
                  secondaryPhoto: w.brandSecondaryFor(p)?.displayed,
                  thirdPhoto: w.brandThirdFor(p)?.displayed,
                ).supportsOutput(edgeInvalid ? null : maxLongEdge),
              )
              .length;
          return AlertDialog(
            title: const Text('导出成片'),
            scrollable: true,
            content: SizedBox(
              width: dialogWidth(context, 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (inputsInvalid)
                    Text('多照片模板需要不同的完整输入；索尼三片页请只导出当前组合。', style: c.meta(11)),
                  Text('导出范围', style: c.label(12, FontWeight.w600)),
                  const SizedBox(height: 7),
                  DeskSegments(
                    choices: [
                      if (!triptych)
                        DeskSegment(
                          _ExportScope.all,
                          '整组 · ${w.photos.length} 张',
                        ),
                      if (!triptych &&
                          (w.markedCount > 0 || scope == _ExportScope.marked))
                        DeskSegment(
                          _ExportScope.marked,
                          '已勾选 · ${w.markedCount} 张',
                        ),
                      DeskSegment(
                        _ExportScope.current,
                        triptych ? '当前三片组合' : '当前照片',
                      ),
                    ],
                    value: scope,
                    onChanged: (v) => update(() => scope = v),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    _outputSize(targets, edgeInvalid ? null : maxLongEdge),
                    key: const Key('export-size'),
                    style: c.meta(12),
                  ),
                  if (oversized > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Text(
                        '$oversized 张超出尺寸上限，可限制最长边或减小边框。',
                        style: TextStyle(color: c.danger, fontSize: 12),
                      ),
                    ),
                  const SizedBox(height: 17),
                  Text('文件格式', style: c.label(12, FontWeight.w600)),
                  const SizedBox(height: 7),
                  DeskSegments(
                    choices: [
                      for (final f in OutputFormat.values)
                        DeskSegment(f, f.label),
                    ],
                    value: format,
                    onChanged: (v) => update(() => format = v),
                  ),
                  if (format.lossy) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${format.label} 画质',
                            style: c.label(12, FontWeight.w600),
                          ),
                        ),
                        Text('$jpegQuality%', style: c.meta()),
                      ],
                    ),
                    SizedBox(
                      height: 25,
                      child: Slider(
                        key: const Key('jpeg-quality'),
                        min: 55,
                        max: 100,
                        divisions: 9,
                        value: jpegQuality.toDouble(),
                        semanticFormatterCallback: (value) =>
                            '${value.round()}%',
                        onChanged: (value) =>
                            update(() => jpegQuality = value.round()),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  GlassDropdown(
                    value: boundedEdge,
                    label: '导出尺寸',
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('原尺寸（不缩放）')),
                      DropdownMenuItem(
                        value: 1024,
                        child: Text('最长边 ≤ 1024 px'),
                      ),
                      DropdownMenuItem(
                        value: 2048,
                        child: Text('最长边 ≤ 2048 px'),
                      ),
                      DropdownMenuItem(
                        value: 4096,
                        child: Text('最长边 ≤ 4096 px'),
                      ),
                      DropdownMenuItem(value: -1, child: Text('自定义最长边')),
                    ],
                    onChanged: (v) => update(() => boundedEdge = v ?? 0),
                  ),
                  if (boundedEdge == -1)
                    TextFormField(
                      initialValue: customEdge,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: '256–12000 px',
                        errorText: edgeInvalid && customEdge.isNotEmpty
                            ? '请输入有效尺寸'
                            : null,
                      ),
                      onChanged: (v) => update(() => customEdge = v),
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    decoration: const InputDecoration(
                      labelText: '自定义文件名（可选）',
                      hintText: '默认用原文件名，批量自动编号',
                      counterText: '',
                    ),
                    maxLength: 60,
                    onChanged: (v) => update(() => filename = v),
                  ),
                  const SizedBox(height: 15),
                  Row(
                    children: [
                      Checkbox(
                        value: metadata && !containsPair,
                        onChanged: containsPair
                            ? null
                            : (v) => update(() => metadata = v ?? false),
                      ),
                      Expanded(
                        child: Text(
                          containsTriptych
                              ? '三照片成片不继承单张拍摄信息'
                              : containsPair
                              ? '双照片成片不继承单张拍摄信息'
                              : '保留基础拍摄信息（不包含 GPS）',
                        ),
                      ),
                    ],
                  ),
                  if (hdr)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        '所选照片可能含 HDR，本版按 SDR 导出。',
                        style: TextStyle(color: c.danger, fontSize: 12),
                      ),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      DeskButton(
                        '选择文件夹',
                        icon: Icons.folder_open_outlined,
                        onTap: choosing
                            ? null
                            : () async {
                                update(() {
                                  choosing = true;
                                  error = null;
                                });
                                try {
                                  final selected = await w.platform
                                      .chooseDirectory();
                                  if (context.mounted) {
                                    update(() {
                                      choosing = false;
                                      if (selected != null) folder = selected;
                                    });
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    update(() {
                                      choosing = false;
                                      error = stringifyError(e);
                                    });
                                  }
                                }
                              },
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Tooltip(
                          message: folder ?? '尚未选择文件夹',
                          child: Text(
                            folder == null
                                ? '尚未选择文件夹'
                                : folder!.split(Platform.pathSeparator).last,
                            style: c.meta(12),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(color: c.danger, fontSize: 12),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: choosing ? null : () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: choosing || targets.isEmpty || inputsInvalid
                    ? null
                    : () async {
                        final snapshot = targets.toList(growable: false);
                        final multiple = await showExportVariantsDialog(
                          context,
                          work: w,
                          photos: snapshot,
                          folder: folder,
                          filenameStem: filename,
                        );
                        if (context.mounted && multiple != null) {
                          Navigator.pop(context, (
                            selection: snapshot,
                            single: null,
                            multiple: multiple,
                          ));
                        }
                      },
                child: const Text('多规格…'),
              ),
              DeskButton(
                '导出 ${targets.length} 张',
                icon: Icons.ios_share,
                primary: true,
                onTap:
                    folder == null ||
                        choosing ||
                        targets.isEmpty ||
                        edgeInvalid ||
                        inputsInvalid
                    ? null
                    : () => Navigator.pop(context, (
                        selection: targets.toList(growable: false),
                        multiple: null,
                        single: ExportOptions(
                          directory: folder!,
                          format: format,
                          preserve: metadata && !containsPair,
                          jpegQuality: jpegQuality,
                          maxLongEdge: maxLongEdge,
                          filenameStem: filename.trim().isEmpty
                              ? null
                              : filename.trim(),
                        ),
                      )),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted) return;
    setState(() => _exportDialogOpen = false);
    if (config == null) {
      _scheduleFinderImports();
      return;
    }
    try {
      final multiple = config.multiple;
      final report = await (multiple == null
          ? w.export(config.selection, config.single!)
          : w.exportMultiple(
              config.selection,
              variants: multiple.variants,
              directory: multiple.directory,
              filenameStem: multiple.filenameStem,
            ));
      if (mounted) await _showReport(report);
    } catch (e) {
      if (mounted) w.note('导出失败：${stringifyError(e)}');
    } finally {
      _scheduleFinderImports();
    }
  }

  Future<void> _showReport(ExportReport report) async {
    await showGlassDialog<void>(
      context: context,
      builder: (context) {
        final c = DeskColors.of(context);
        final multi = report.variants.length > 1;
        final unit = multi ? '个文件' : '张';
        return AlertDialog(
          title: Text(
            report.cancelled
                ? '已取消导出'
                : (report.failures.isEmpty ? '成片已保存' : '导出结果'),
          ),
          content: SizedBox(
            width: dialogWidth(context, 430),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '成功 ${report.files.length} $unit · 失败 ${report.failures.length} $unit',
                  style: c.label(14, FontWeight.w600),
                ),
                const SizedBox(height: 7),
                Text(report.directory, style: c.meta(12)),
                if (multi) ...[
                  const SizedBox(height: 9),
                  for (final variant in report.variants)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        '${variant.label}  ·  成功 ${variant.succeeded}  失败 ${variant.failed}  未处理 ${variant.remaining}',
                        style: c.meta(12),
                      ),
                    ),
                ],
                if (report.failures.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final e in report.failures.entries)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 7),
                              child: Text(
                                '${e.key.split(Platform.pathSeparator).last}：${e.value}',
                                style: TextStyle(color: c.danger, fontSize: 12),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            DeskButton(
              Platform.isAndroid || Platform.isIOS ? '在相册中查看' : '在 Finder 中显示',
              icon: Icons.folder_open_outlined,
              onTap: report.files.isEmpty
                  ? null
                  : () => w.platform.reveal(report.directory),
            ),
            DeskButton(
              '完成',
              primary: true,
              onTap: () => Navigator.pop(context),
            ),
          ],
        );
      },
    );
  }

  Future<void> _importErrors() => showGlassDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('导入详情'),
      content: SizedBox(
        width: dialogWidth(context, 400),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final item in w.importFailures.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    '${item.key.split(Platform.pathSeparator).last}：${item.value}',
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final work = LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 720) return _mobileBody(context, c, box);
        final wide = box.maxWidth >= 900;
        // Every child is positioned, so the stack must be told to fill its
        // box; otherwise it collapses to zero and the stage renders nothing.
        return SizedBox.expand(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                top: 52,
                bottom: 142,
                left: 0,
                right: _panelOpen ? 316 : 0,
                child: _Stage(
                  work: w,
                  compact: !wide,
                  dragOn: _hoverDrop,
                  onBatchAction: _batchAction,
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _FloatingTop(
                  work: w,
                  systemIntegration: widget.systemIntegration,
                  photosOpen: _photosOpen,
                  panelOpen: _panelOpen,
                  onTogglePhotos: () =>
                      setState(() => _photosOpen = !_photosOpen),
                  onTogglePanel: () => setState(() => _panelOpen = !_panelOpen),
                  onImport: w.busy ? null : w.chooseAndImport,
                  onExport: w.canExport && !w.importing ? _exportDialog : null,
                  onCollage: w.busy || w.photos.length < 2
                      ? null
                      : _openCollage,
                  onPresets: w.busy ? null : _openPresets,
                ),
              ),
              if (_photosOpen)
                Positioned(
                  left: 16,
                  top: 76,
                  bottom: 172,
                  width: 232,
                  child: _FloatingCard(
                    padding: EdgeInsets.zero,
                    child: _PhotoRail(work: w, width: 232),
                  ),
                ),
              Positioned(
                left: 0,
                right: _panelOpen ? 316 : 0,
                bottom: 0,
                child: _TemplateStrip(work: w),
              ),
              if (_panelOpen)
                Positioned(
                  right: 16,
                  top: 76,
                  bottom: 16,
                  width: 288,
                  child: _FloatingCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 10, 6, 6),
                          child: Row(
                            children: [
                              Text('调整', style: c.label(12, FontWeight.w600)),
                              const Spacer(),
                              IconButton(
                                tooltip: '收起面板',
                                iconSize: 15,
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    setState(() => _panelOpen = false),
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Inspector(
                            work: w,
                            width: 288,
                            onPresetLibrary: _openPresets,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Positioned(
                top: 62,
                left: 0,
                right: 0,
                child: _StatusPill(
                  work: w,
                  onReport: _showReport,
                  onImportErrors: _importErrors,
                ),
              ),
            ],
          ),
        );
      },
    );
    Widget root = Scaffold(
      body: !widget.systemIntegration || _mobile
          ? work
          : DropTarget(
              enable: !w.busy && !_exportDialogOpen,
              onDragEntered: (_) => setState(() => _hoverDrop = true),
              onDragExited: (_) => setState(() => _hoverDrop = false),
              onDragDone: (event) {
                setState(() => _hoverDrop = false);
                unawaited(_acceptDrop(event));
              },
              child: work,
            ),
    );
    if (widget.systemIntegration && Platform.isMacOS) {
      root = PlatformMenuBar(
        menus: [
          const PlatformMenu(
            label: 'Mat',
            menus: [
              PlatformProvidedMenuItem(
                type: PlatformProvidedMenuItemType.about,
              ),
              PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hide),
              PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.quit),
            ],
          ),
          PlatformMenu(
            label: '文件',
            menus: [
              PlatformMenuItem(
                label: '导入照片…',
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyO,
                  meta: true,
                ),
                onSelected: w.busy ? null : w.chooseAndImport,
              ),
              PlatformMenuItem(
                label: '拼图水印…',
                onSelected: w.busy || w.photos.length < 2 ? null : _openCollage,
              ),
              PlatformMenuItem(
                label: '批量应用当前照片设置…',
                onSelected: w.busy || w.photos.length < 2 ? null : _syncDialog,
              ),
              PlatformMenuItem(
                label: '我的模板…',
                onSelected: w.busy ? null : _openPresets,
              ),
              PlatformMenuItem(
                label: '勾选全部照片',
                onSelected: w.busy || w.photos.isEmpty
                    ? null
                    : () => _batchAction(_BatchAction.markAll),
              ),
              PlatformMenuItem(
                label: '清除勾选',
                onSelected: w.busy || w.markedCount == 0
                    ? null
                    : () => _batchAction(_BatchAction.clearMarks),
              ),
              PlatformMenuItem(
                label: '导出…',
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyE,
                  meta: true,
                ),
                onSelected: w.canExport && !w.importing ? _exportDialog : null,
              ),
            ],
          ),
          PlatformMenu(
            label: '视图',
            menus: [
              PlatformMenuItem(
                label: '照片列表',
                onSelected: () => setState(() => _photosOpen = !_photosOpen),
              ),
              PlatformMenuItem(
                label: '调整面板',
                onSelected: () => setState(() => _panelOpen = !_panelOpen),
              ),
              PlatformMenuItemGroup(
                members: [
                  PlatformMenuItem(
                    label: '跟随系统外观',
                    onSelected: () => w.setAppearance(Appearance.system),
                  ),
                  for (final option in _themes)
                    PlatformMenuItem(
                      label: option.label,
                      onSelected: () => w.setAppearance(option.value),
                    ),
                ],
              ),
              const PlatformProvidedMenuItem(
                type: PlatformProvidedMenuItemType.toggleFullScreen,
              ),
            ],
          ),
          const PlatformMenu(
            label: '窗口',
            menus: [
              PlatformProvidedMenuItem(
                type: PlatformProvidedMenuItemType.minimizeWindow,
              ),
              PlatformProvidedMenuItem(
                type: PlatformProvidedMenuItemType.zoomWindow,
              ),
            ],
          ),
        ],
        child: root,
      );
    }
    return root;
  }
}

typedef _ExportRequest = ({
  List<PhotoEntry> selection,
  ExportOptions? single,
  MultiExportSelection? multiple,
});

enum _ExportScope { all, marked, current }

enum _BatchAction {
  remove,
  clear,
  synchronize,
  collage,
  markCurrent,
  markAll,
  clearMarks,
}

String _markedLabel(Workspace w) => w.markedCount == 0
    ? '${w.photos.length} 张'
    : '${w.photos.length} 张 · 勾 ${w.markedCount}';

class _Stage extends StatelessWidget {
  const _Stage({
    required this.work,
    required this.compact,
    required this.dragOn,
    required this.onBatchAction,
  });
  final Workspace work;
  final bool compact;
  final bool dragOn;
  final ValueChanged<_BatchAction> onBatchAction;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final entry = work.current;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -.16),
          radius: .87,
          colors: [c.stageLight, c.stage],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (entry == null)
            _Empty(work: work)
          else
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(13, 10, 13, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.source.filename,
                              key: const Key('current-file'),
                              style: c.label(13, FontWeight.w600),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${entry.source.width} × ${entry.source.height}${entry.source.hdr ? '  ·  HDR／高位深' : ''}',
                              style: c.meta(),
                            ),
                          ],
                        ),
                      ),
                      DeskSegments(
                        choices: const [
                          DeskSegment(false, '成片'),
                          DeskSegment(true, '原图'),
                        ],
                        value: work.original,
                        onChanged: work.setOriginal,
                        compact: true,
                      ),
                      const SizedBox(width: 4),
                      GlassPopupMenuButton<_BatchAction>(
                        key: const Key('batch-actions'),
                        tooltip: '批次操作',
                        enabled: !work.busy,
                        padding: EdgeInsets.zero,
                        onSelected: onBatchAction,
                        itemBuilder: (_) => [
                          if (work.photos.length > 1) ...const [
                            PopupMenuItem(
                              value: _BatchAction.synchronize,
                              child: Text('批量应用当前照片设置…'),
                            ),
                            PopupMenuItem(
                              value: _BatchAction.collage,
                              child: Text('拼图水印…'),
                            ),
                          ],
                          PopupMenuItem(
                            value: _BatchAction.markCurrent,
                            child: Text(
                              work.isMarked(entry) ? '取消当前照片勾选' : '勾选当前照片',
                            ),
                          ),
                          if (work.photos.length > 1)
                            const PopupMenuItem(
                              value: _BatchAction.markAll,
                              child: Text('勾选全部照片'),
                            ),
                          if (work.markedCount > 0)
                            PopupMenuItem(
                              value: _BatchAction.clearMarks,
                              child: Text('清除勾选（${work.markedCount} 张）'),
                            ),
                          const PopupMenuItem(
                            value: _BatchAction.remove,
                            child: Text('移出当前照片'),
                          ),
                          PopupMenuItem(
                            value: _BatchAction.clear,
                            child: Text('清空批次…'),
                          ),
                        ],
                        child: const SizedBox(
                          width: 30,
                          height: 28,
                          child: Icon(Icons.more_horiz, size: 18),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 12 : 20,
                      vertical: work.view == WorkspaceView.gallery ? 4 : 10,
                    ),
                    child: Proof(
                      key: ObjectKey(entry),
                      entry: entry,
                      secondaryEntry: work.brandSecondaryFor(entry),
                      thirdEntry: work.brandThirdFor(entry),
                      style: work.styleFor(entry),
                      logo: work.logo,
                      original: work.original,
                      onStage: true,
                      onMoveWatermark: work.busy ? null : work.moveCurrentMark,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 5, 12, 8),
                  child: Row(
                    children: [
                      if (work.view == WorkspaceView.templates)
                        _arrow(
                          c,
                          '上一张',
                          Icons.chevron_left,
                          work.selection > 0 ? () => work.step(-1) : null,
                        ),
                      Text(
                        '${(work.selection + 1).toString().padLeft(2, '0')} / ${work.photos.length.toString().padLeft(2, '0')}',
                        style: c.meta(),
                      ),
                      if (work.view == WorkspaceView.templates)
                        _arrow(
                          c,
                          '下一张',
                          Icons.chevron_right,
                          work.selection < work.photos.length - 1
                              ? () => work.step(1)
                              : null,
                        ),
                      const Spacer(),
                      Text(
                        work.original
                            ? '原图预览'
                            : work.editableStyleFor(entry).template.name,
                        key: const Key('proof-template'),
                        style: c.meta(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          if (dragOn)
            IgnorePointer(
              child: Container(
                margin: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: c.selected.withValues(alpha: .89),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.accent, width: 2),
                ),
                child: Center(
                  child: Text('松开以添加照片', style: c.label(18, FontWeight.w600)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _arrow(
    DeskColors c,
    String tip,
    IconData icon,
    VoidCallback? action,
  ) => IconButton(
    onPressed: action,
    icon: Icon(icon, size: 16),
    tooltip: tip,
    constraints: const BoxConstraints.tightFor(width: 26, height: 24),
    padding: EdgeInsets.zero,
  );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.work});
  final Workspace work;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    return Center(
      child: SizedBox(
        width: 310,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.window.withValues(alpha: .52),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.line),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.selected,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(11),
                    child: Icon(
                      Icons.filter_frames_outlined,
                      size: 25,
                      color: c.accent,
                    ),
                  ),
                ),
                const SizedBox(height: 13),
                Text(
                  Platform.isAndroid || Platform.isIOS ? '选择照片开始' : '将照片拖到这里',
                  style: c.label(19, FontWeight.w600),
                ),
                const SizedBox(height: 7),
                Text('为修好的照片加边框和水印', style: c.meta(13)),
                const SizedBox(height: 15),
                DeskButton(
                  '选择照片',
                  icon: Icons.folder_open_outlined,
                  onTap: work.busy ? null : work.chooseAndImport,
                ),
                const SizedBox(height: 11),
                Text('JPEG · HEIC · PNG', style: c.meta()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PhotoRail extends StatelessWidget {
  const _PhotoRail({required this.work, required this.width});
  final Workspace work;
  final double width;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: c.sidebar,
        border: Border(right: BorderSide(color: c.line)),
      ),
      child: Column(
        children: [
          _RailHeader(
            '照片',
            _markedLabel(work),
            trailing: IconButton(
              tooltip: '追加照片',
              onPressed: work.busy ? null : work.chooseAndImport,
              icon: const Icon(Icons.add, size: 15),
              constraints: const BoxConstraints.tightFor(height: 26, width: 26),
              padding: EdgeInsets.zero,
            ),
          ),
          if (work.photos.isEmpty)
            Padding(
              padding: const EdgeInsets.all(13),
              child: Text('导入后在这里切换照片', style: c.meta(12)),
            ),
          Expanded(
            child: Focus(
              onKeyEvent: (_, event) {
                if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                  return KeyEventResult.ignored;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                  work.step(1);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  work.step(-1);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(7, 0, 7, 8),
                itemCount: work.photos.length,
                itemBuilder: (_, i) {
                  final p = work.photos[i];
                  return _Choice(
                    selected: work.selection == i,
                    label: p.source.filename,
                    onTap: () => work.select(i),
                    margin: const EdgeInsets.only(bottom: 4),
                    child: Padding(
                      padding: const EdgeInsets.all(5),
                      child: Row(
                        children: [
                          _Thumb(p, width: 43, height: 34),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.source.filename,
                                  style: c.label(11, FontWeight.w600),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${p.source.width} × ${p.source.height}',
                                  style: c.meta(),
                                  maxLines: 1,
                                ),
                              ],
                            ),
                          ),
                          _BatchMark(work: work, entry: p),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BatchMark extends StatelessWidget {
  const _BatchMark({required this.work, required this.entry});
  final Workspace work;
  final PhotoEntry entry;

  @override
  Widget build(BuildContext context) {
    final marked = work.isMarked(entry);
    final label = '${marked ? '取消勾选' : '勾选'} ${entry.source.filename}';
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: SizedBox.square(
        dimension: 24,
        child: Checkbox(
          value: marked,
          onChanged: work.busy ? null : (_) => work.toggleMarked(entry),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          semanticLabel: label,
        ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb(this.entry, {this.width, this.height});
  final PhotoEntry entry;
  final double? width;
  final double? height;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(4),
    child: RawImage(
      image: entry.thumb,
      width: width,
      height: height,
      fit: BoxFit.cover,
    ),
  );
}

class _RailHeader extends StatelessWidget {
  const _RailHeader(this.title, this.detail, {this.trailing});
  final String title;
  final String detail;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    return SizedBox(
      height: 40,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11),
        child: Row(
          children: [
            Expanded(child: Text(title, style: c.label(14, FontWeight.w600))),
            Text(detail, style: c.meta()),
            if (trailing != null) ...[const SizedBox(width: 3), trailing!],
          ],
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.selected,
    required this.label,
    required this.onTap,
    required this.child,
    this.margin,
  });
  final bool selected;
  final String label;
  final VoidCallback onTap;
  final Widget child;
  final EdgeInsets? margin;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(7),
      side: BorderSide(color: selected ? c.accent : c.line),
    );
    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: Tooltip(
        message: label,
        child: Semantics(
          button: true,
          selected: selected,
          child: Material(
            color: selected ? c.selected : Colors.transparent,
            shape: shape,
            child: InkWell(customBorder: shape, onTap: onTap, child: child),
          ),
        ),
      ),
    );
  }
}

class _FloatingCard extends StatelessWidget {
  const _FloatingCard({
    required this.child,
    this.padding = const EdgeInsets.all(12),
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) =>
      GlassSurface(radius: 20, padding: padding, child: child);
}

class _FloatingTop extends StatelessWidget {
  const _FloatingTop({
    required this.work,
    required this.systemIntegration,
    required this.photosOpen,
    required this.panelOpen,
    required this.onTogglePhotos,
    required this.onTogglePanel,
    required this.onImport,
    required this.onExport,
    required this.onCollage,
    required this.onPresets,
  });
  final Workspace work;
  final bool systemIntegration;
  final bool photosOpen;
  final bool panelOpen;
  final VoidCallback onTogglePhotos;
  final VoidCallback onTogglePanel;
  final VoidCallback? onImport;
  final VoidCallback? onExport;
  final VoidCallback? onCollage;
  final VoidCallback? onPresets;

  static const _themes = [
    DeskSegment(Appearance.light, '亮色', Icons.light_mode_outlined),
    DeskSegment(Appearance.dark, '暗色', Icons.dark_mode_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final t = work.style.template;
    return Padding(
      padding: EdgeInsets.only(
        left: systemIntegration ? 83 : 14,
        right: 14,
        top: 10,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 26,
            height: 26,
            child: Image.asset(
              'assets/app_icon.png',
              fit: BoxFit.contain,
              semanticLabel: 'Mat',
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Mat', style: c.label(14, FontWeight.w600)),
              Text(
                work.photos.isEmpty
                    ? '照片边框与水印'
                    : '${work.photos.length} 张 · ${t.id} ${t.name}',
                style: c.meta(11),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
          const Spacer(),
          DeskSegments(
            choices: _themes,
            value: c.dark ? Appearance.dark : Appearance.light,
            onChanged: work.setAppearance,
          ),
          const SizedBox(width: 8),
          DeskButton(
            '照片',
            icon: Icons.photo_library_outlined,
            onTap: onTogglePhotos,
            height: 30,
          ),
          const SizedBox(width: 6),
          DeskButton(
            '调整',
            icon: Icons.tune_rounded,
            onTap: onTogglePanel,
            height: 30,
          ),
          const SizedBox(width: 6),
          GlassPopupMenuButton<String>(
            tooltip: '更多',
            icon: const Icon(Icons.more_horiz_rounded, size: 18),
            onSelected: (value) {
              switch (value) {
                case 'import':
                  onImport?.call();
                case 'collage':
                  onCollage?.call();
                case 'presets':
                  onPresets?.call();
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'import',
                enabled: onImport != null,
                child: Text('导入照片…', style: c.label(13)),
              ),
              PopupMenuItem(
                value: 'collage',
                enabled: onCollage != null,
                child: Text('拼图水印…', style: c.label(13)),
              ),
              PopupMenuItem(
                value: 'presets',
                enabled: onPresets != null,
                child: Text('预设库…', style: c.label(13)),
              ),
            ],
          ),
          const SizedBox(width: 4),
          DeskButton(
            work.photos.isEmpty
                ? '导出'
                : '导出 ${work.currentNeedsSecondPhoto ? 1 : work.photos.length} 张',
            icon: Icons.ios_share,
            primary: true,
            height: 30,
            onTap: onExport,
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.work,
    required this.onReport,
    required this.onImportErrors,
  });
  final Workspace work;
  final ValueChanged<ExportReport> onReport;
  final VoidCallback onImportErrors;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final p = work.progress;
    final idle =
        p == null && work.lastReport == null && work.importFailures.isEmpty;
    if (idle) return const SizedBox.shrink();
    return Center(
      child: _FloatingCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (p != null) ...[
              SizedBox(
                width: 96,
                child: LinearProgressIndicator(
                  value: p.done / p.total,
                  minHeight: 3,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Text('${p.done} / ${p.total}', style: c.meta()),
              const SizedBox(width: 8),
              DeskButton(
                '取消',
                onTap: p.cancelRequested ? null : work.cancelExport,
                height: 22,
              ),
            ] else if (work.lastReport != null)
              DeskButton(
                '查看导出结果',
                onTap: () => onReport(work.lastReport!),
                height: 22,
              )
            else
              DeskButton('导入详情', onTap: onImportErrors, height: 22),
          ],
        ),
      ),
    );
  }
}

class _TemplateStrip extends StatefulWidget {
  const _TemplateStrip({required this.work});
  final Workspace work;
  @override
  State<_TemplateStrip> createState() => _TemplateStripState();
}

class _TemplateStripState extends State<_TemplateStrip> {
  String _category = '全部';
  String _brand = 'all';
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final work = widget.work;
    final entry = work.current;
    final categories = FrameTemplate.all
        .map((t) => t.category)
        .toSet()
        .toList();
    final templateBrandIds = FrameTemplate.all
        .expand((t) => t.associatedBrandIds)
        .toSet();
    final brands = BrandCatalog.brands
        .where((brand) => templateBrandIds.contains(brand.id))
        .toList();
    final selectedBrand =
        _brand == 'all' ||
            _brand == 'generic' ||
            brands.any((brand) => brand.id == _brand)
        ? _brand
        : 'all';
    final matching = _category == '最近'
        ? work.recentTemplates.map(FrameTemplate.byId).toList()
        : FrameTemplate.all
              .where(
                (t) => switch (_category) {
                  '全部' => true,
                  '收藏' => work.favoriteTemplates.contains(t.id),
                  _ => t.category == _category,
                },
              )
              .toList();
    final q = _query.trim().toLowerCase();
    final templates = matching.where((t) {
      final matchesBrand = switch (selectedBrand) {
        'all' => true,
        'generic' => t.associatedBrandIds.isEmpty,
        _ => t.associatedBrandIds.contains(selectedBrand),
      };
      return matchesBrand &&
          (q.isEmpty || t.searchText.toLowerCase().contains(q));
    }).toList();

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      decoration: BoxDecoration(
        color: c.window.withValues(alpha: .93),
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 30,
            // The filter row can outgrow a narrow window, so it scrolls instead
            // of overflowing the strip.
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final item in ['全部', '收藏', '最近'])
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: TextButton(
                        onPressed: () => setState(() => _category = item),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          minimumSize: const Size(0, 26),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          backgroundColor: _category == item
                              ? c.selected
                              : Colors.transparent,
                          foregroundColor: _category == item
                              ? c.ink
                              : c.secondary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        child: Text(item, style: c.label(11)),
                      ),
                    ),
                  const SizedBox(width: 6),
                  GlassDropdown(
                    value: categories.contains(_category) ? _category : null,
                    hint: Text('分类', style: c.meta(11)),
                    menuMaxHeight: 360,
                    items: [
                      for (final item in categories)
                        DropdownMenuItem(value: item, child: Text(item)),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _category = value);
                    },
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 132,
                    child: GlassDropdown(
                      key: ValueKey('template-brand-filter-$selectedBrand'),
                      value: selectedBrand,
                      expand: true,
                      menuMaxHeight: 360,
                      items: [
                        const DropdownMenuItem(
                          value: 'all',
                          child: Text('全部品牌'),
                        ),
                        const DropdownMenuItem(
                          value: 'generic',
                          child: Text('通用／未指定品牌'),
                        ),
                        for (final brand in brands)
                          DropdownMenuItem(
                            value: brand.id,
                            child: Text(brand.name),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) setState(() => _brand = value);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 168,
                    child: TextField(
                      key: const Key('template-search'),
                      onChanged: (value) => setState(() => _query = value),
                      style: c.label(11),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: '搜索品牌、机型、编号',
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text('匹配 ${templates.length} 款', style: c.meta(11)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 78,
            child: templates.isEmpty
                ? Center(
                    child: Text(
                      q.isNotEmpty || selectedBrand != 'all'
                          ? '没有匹配的模板，试试其他品牌或分类'
                          : (_category == '收藏'
                                ? '点模板卡片上的星标添加收藏'
                                : (_category == '最近'
                                      ? '选用模板后会显示在这里'
                                      : '这个分类暂时没有模板')),
                      style: c.meta(12),
                    ),
                  )
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: templates.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, i) {
                      final t = templates[i];
                      final favorite = work.favoriteTemplates.contains(t.id);
                      final selected =
                          (entry == null
                              ? work.style.templateId
                              : work.editableStyleFor(entry).templateId) ==
                          t.id;
                      return SizedBox(
                        width: 104,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: Tooltip(
                                message: '${t.id} ${t.name}',
                                child: Material(
                                  color: c.tile,
                                  borderRadius: BorderRadius.circular(9),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(9),
                                    onTap: () => work.useTemplate(t.id),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(9),
                                        border: Border.all(
                                          color: selected ? c.accent : c.line,
                                          width: selected ? 2 : 1,
                                        ),
                                      ),
                                      padding: const EdgeInsets.all(5),
                                      child: TemplateIllustration(template: t),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              top: 2,
                              right: 2,
                              child: IconButton(
                                key: ValueKey('favorite-${t.id}'),
                                isSelected: favorite,
                                tooltip: favorite
                                    ? '取消收藏 ${t.name}'
                                    : '收藏 ${t.name}',
                                constraints: const BoxConstraints.tightFor(
                                  width: 22,
                                  height: 20,
                                ),
                                style: IconButton.styleFrom(
                                  backgroundColor: c.window.withValues(
                                    alpha: .88,
                                  ),
                                  foregroundColor: favorite ? c.accent : c.ink,
                                ),
                                padding: EdgeInsets.zero,
                                iconSize: 12,
                                icon: const Icon(Icons.star_border_rounded),
                                selectedIcon: const Icon(Icons.star_rounded),
                                onPressed: () => work.toggleFavorite(t.id),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _MobileTop extends StatelessWidget {
  const _MobileTop({
    required this.work,
    required this.onImport,
    required this.onExport,
    required this.onPresets,
    required this.onCollage,
  });
  final Workspace work;
  final VoidCallback? onImport;
  final VoidCallback? onExport;
  final VoidCallback? onPresets;
  final VoidCallback? onCollage;

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 6),
      child: Row(
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: Image.asset('assets/app_icon.png', fit: BoxFit.contain),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              work.photos.isEmpty
                  ? 'Mat'
                  : '${work.photos.length} 张 · ${work.style.template.name}',
              style: c.label(13, FontWeight.w600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          GlassPopupMenuButton<String>(
            tooltip: '更多',
            icon: const Icon(Icons.more_horiz_rounded, size: 20),
            onSelected: (value) {
              switch (value) {
                case 'import':
                  onImport?.call();
                case 'collage':
                  onCollage?.call();
                case 'presets':
                  onPresets?.call();
                case 'light':
                  work.setAppearance(Appearance.light);
                case 'dark':
                  work.setAppearance(Appearance.dark);
                case 'system':
                  work.setAppearance(Appearance.system);
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'import',
                enabled: onImport != null,
                child: Text('导入照片…', style: c.label(13)),
              ),
              PopupMenuItem(
                value: 'collage',
                enabled: onCollage != null,
                child: Text('拼图水印…', style: c.label(13)),
              ),
              PopupMenuItem(
                value: 'presets',
                enabled: onPresets != null,
                child: Text('我的模板…', style: c.label(13)),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'system', child: Text('跟随系统外观')),
              const PopupMenuItem(value: 'light', child: Text('亮色')),
              const PopupMenuItem(value: 'dark', child: Text('暗色')),
            ],
          ),
          const SizedBox(width: 2),
          DeskButton(
            work.photos.isEmpty ? '导出' : '导出',
            icon: Icons.ios_share,
            primary: true,
            height: 32,
            onTap: onExport,
          ),
        ],
      ),
    );
  }
}

class _MobileTabs extends StatelessWidget {
  const _MobileTabs({required this.value, required this.onChanged});
  final int? value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    Widget item(int index, IconData icon, String label) {
      final selected = value == index;
      return Expanded(
        child: InkWell(
          onTap: () => onChanged(index),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 19, color: selected ? c.accent : c.secondary),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: c.label(11, selected ? FontWeight.w600 : FontWeight.w400)
                      .copyWith(color: selected ? c.accent : c.secondary),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: c.window,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          item(0, Icons.photo_library_outlined, '照片'),
          item(1, Icons.style_outlined, '模板'),
          item(2, Icons.tune_rounded, '调整'),
        ],
      ),
    );
  }
}
