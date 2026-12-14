import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'glass.dart';

import '../core/collage.dart';
import '../core/models.dart';
import '../core/workspace.dart';
import '../platform/photo_platform.dart';
import 'desk_theme.dart';

typedef _CellSettings = ({CollageOverlay overlay, double weight});

const _defaultCellSettings = (overlay: CollageOverlay(), weight: 1.0);

Future<void> showCollageDialog(BuildContext context, Workspace work) async {
  if (work.photos.length < 2 || work.busy) return;
  await showGlassDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _CollageDialog(work: work),
  );
}

class _CollageDialog extends StatefulWidget {
  const _CollageDialog({required this.work});
  final Workspace work;

  @override
  State<_CollageDialog> createState() => _CollageDialogState();
}

class _CollageDialogState extends State<_CollageDialog> {
  static const renderer = CollageRenderer();
  late final List<PhotoEntry> _available;
  late final List<PhotoEntry> _selected;
  late final Map<PhotoEntry, CollagePhoto> _sources;
  late final Map<PhotoEntry, ui.Image> _thumbnails;
  late final FrameStyle _style;
  late final ui.Image? _logo;
  CollageLayout _layout = CollageLayout.grid;
  CollageScope _scope = CollageScope.canvas;
  CollagePaper _paper = CollagePaper.white;
  CollageLabel _label = CollageLabel.ordinal;
  CollagePage _page = CollagePage.plain;
  CollageSplit _split = const CollageSplit();
  final Map<PhotoEntry, _CellSettings> _cellSettings = {};
  CollageOverlay _boardTitle = const CollageOverlay(y: .5);
  bool _showBoardTitle = false;
  String _pageTitle = '';
  String _pageCaption = '';
  String? _layoutNotice;
  OutputFormat _format = OutputFormat.jpeg;
  double _gap = .035;
  String? _directory;
  String? _output;
  String? _error;
  String? _previewError;
  ui.Image? _preview;
  Timer? _previewDelay;
  bool _rendering = false;
  bool _previewDirty = false;
  bool _working = false;
  int _previewRequest = 0;

  @override
  void initState() {
    super.initState();
    final work = widget.work;
    _available = List.of(work.photos);
    final picked = work.markedPhotos;
    _selected = picked.length >= 2
        ? picked.take(12).toList()
        : _available.take(2).toList();
    if (picked.length > 12) _layoutNotice = '拼图最多 12 张，已选用前 12 张。';
    _sources = {
      for (final (index, entry) in _available.indexed)
        entry: CollagePhoto(
          photo: entry.displayed,
          style: work
              .styleFor(entry, ordinal: index + 1)
              .copyWith(look: PhotoLook.none),
          palette: entry.palette,
        ),
    };
    _thumbnails = {for (final photo in _available) photo: photo.thumb.clone()};
    _style = work.style.copyWith(look: PhotoLook.none);
    _logo = work.logo?.clone();
    _queuePreview();
  }

  @override
  void dispose() {
    _previewDelay?.cancel();
    _preview?.dispose();
    _logo?.dispose();
    for (final image in _thumbnails.values) {
      image.dispose();
    }
    super.dispose();
  }

  CollagePlan _plan() => CollagePlan.resolve(
    count: _selected.length,
    layout: _layout,
    gap: _gap,
    maxEdge: CollageRenderer.exportEdge,
    label: _label,
    page: _page,
    heading: _page == CollagePage.annual
        ? collageYearHeading(_selected.map((entry) => _sources[entry]!.photo))
        : _pageTitle,
    caption: _pageCaption,
    split: _split.copyWith(
      weights: [for (final entry in _selected) _settingsFor(entry).weight],
    ),
    cellOverlays: [for (final entry in _selected) _settingsFor(entry).overlay],
    boardTitle: _showBoardTitle ? _boardTitle : null,
  );

  _CellSettings _settingsFor(PhotoEntry entry) =>
      _cellSettings[entry] ?? _defaultCellSettings;

  Future<void> _editCell(PhotoEntry entry) async {
    final original = _settingsFor(entry);
    var overlay = original.overlay;
    var weight = original.weight;
    final result = await showGlassDialog<_CellSettings>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          final c = DeskColors.of(context);
          return AlertDialog(
            title: const Text('逐格文字与占比'),
            content: SizedBox(
              width: 320,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(entry.source.filename, style: c.meta(12)),
                    const SizedBox(height: 8),
                    ..._overlayControls(
                      c,
                      value: overlay,
                      textLabel: '图内文字（可选）',
                      limit: 80,
                      onChange: (value) => update(() => overlay = value),
                    ),
                    Text(
                      '可输入 {{index}}（拼图顺序）、{{filename}}、{{date}} 等已有文字变量。',
                      style: c.meta(11),
                    ),
                    const Divider(height: 16),
                    _valueSlider(
                      c,
                      '相对权重',
                      weight,
                      .5,
                      3,
                      '${weight.toStringAsFixed(2)}×',
                      (value) => update(() => weight = value),
                      divisions: 10,
                    ),
                    Text('权重仅用于非等分格网，与文字一起跟随照片。', style: c.meta(11)),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, _defaultCellSettings),
                child: const Text('清除设置'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
              DeskButton(
                '应用',
                primary: true,
                onTap: () => Navigator.pop(dialogContext, (
                  overlay: overlay,
                  weight: weight,
                )),
              ),
            ],
          );
        },
      ),
    );
    if (result != null && mounted && !_working) {
      _change(() {
        if (result == _defaultCellSettings) {
          _cellSettings.remove(entry);
        } else {
          _cellSettings[entry] = result;
        }
      });
    }
  }

  String get _dateNote {
    final photos = _selected.map((entry) => _sources[entry]!.photo).toList();
    final missing = photos
        .where((photo) => collageCaptureDate(photo) == null)
        .length;
    final heading = collageYearHeading(photos);
    if (heading.isEmpty) return '所选照片没有有效拍摄日期，年份标题留空。';
    return '年份：$heading${missing == 0 ? '' : ' · $missing 张缺少日期，未参与年份统计'}';
  }

  List<CollagePhoto> _photos() => [
    for (final entry in _selected) _sources[entry]!,
  ];

  void _change(VoidCallback update) {
    setState(() {
      update();
      _layoutNotice = null;
      if (_selected.length >= 2 && !_layout.accepts(_selected.length)) {
        final previous = _layout.label;
        _layout = CollageLayout.grid;
        _layoutNotice = '$previous 的张数不匹配，已切换普通网格。';
      }
      _output = null;
      _error = null;
      _previewError = null;
      _queuePreview();
    });
  }

  void _queuePreview() {
    _previewRequest++;
    _previewDirty = true;
    _previewDelay?.cancel();
    if (_selected.length < 2) return;
    _previewDelay = Timer(const Duration(milliseconds: 105), () {
      if (mounted && !_rendering && _previewDirty) unawaited(_renderPreview());
    });
  }

  Future<void> _renderPreview() async {
    final request = _previewRequest;
    if (_selected.length < 2) return;
    _rendering = true;
    _previewDirty = false;
    final layers = <ui.Image>[];
    ui.Image? logo;
    try {
      final plan = _plan();
      for (final entry in _selected) {
        layers.add(_thumbnails[entry]!.clone());
      }
      logo = _logo?.clone();
      final result = await renderer.preview(
        thumbnails: layers,
        photos: _photos(),
        plan: plan,
        paper: _paper,
        style: _style,
        scope: _scope,
        logo: logo,
        flatten: _format.flatten,
      );
      if (!mounted || request != _previewRequest) {
        result.dispose();
      } else {
        final old = _preview;
        setState(() => _preview = result);
        if (old != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
        }
      }
    } catch (error) {
      if (mounted && request == _previewRequest) {
        setState(() => _previewError = stringifyError(error));
      }
    } finally {
      for (final image in layers) {
        image.dispose();
      }
      logo?.dispose();
      _rendering = false;
      if (mounted && _previewDirty && _selected.length >= 2) {
        unawaited(_renderPreview());
      }
    }
  }

  Future<void> _export() async {
    if (_working || _selected.length < 2) return;
    setState(() {
      _working = true;
      _error = null;
      _output = null;
    });
    final work = widget.work;
    ui.Image? logo;
    try {
      final directory = _directory ?? await work.platform.chooseDirectory();
      if (!mounted || directory == null) return;
      setState(() => _directory = directory);
      logo = _logo?.clone();
      final file = await renderer.export(
        platform: work.platform,
        photos: _photos(),
        plan: _plan(),
        paper: _paper,
        style: _style,
        scope: _scope,
        options: ExportOptions(
          directory: directory,
          format: _format,
          preserve: false,
          filenameStem: 'mat-collage',
        ),
        logo: logo,
      );
      if (mounted) setState(() => _output = file);
    } catch (error) {
      if (mounted) setState(() => _error = stringifyError(error));
    } finally {
      logo?.dispose();
      if (mounted) setState(() => _working = false);
    }
  }

  String get _dimension {
    if (_selected.length < 2) return '至少选两张照片';
    final size = renderer.outputSize(_plan(), _style, _scope);
    return '成片 ${size.width.round()} × ${size.height.round()} px';
  }

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final canExport = !_working && _selected.length >= 2;
    final compact = isCompactScreen(context);
    return PopScope(
      canPop: !_working,
      child: Dialog(
        insetPadding: compact ? EdgeInsets.zero : null,
        child: SizedBox(
          width: compact ? double.infinity : dialogWidth(context, 760),
          height: dialogHeight(context, 528),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
                child: Row(
                  children: [
                    Text('拼图水印', style: c.label(16, FontWeight.w700)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _dimension,
                        style: c.meta(12),
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: Flex(
                  direction: compact ? Axis.vertical : Axis.horizontal,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 2,
                      child: Semantics(
                        container: true,
                        label: '拼图成片预览',
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: c.stage),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: _previewView(c),
                          ),
                        ),
                      ),
                    ),
                    if (compact) ...[
                      const Divider(height: 1),
                      Expanded(flex: 3, child: _settings(c)),
                    ] else ...[
                      const VerticalDivider(width: 1),
                      SizedBox(width: 282, child: _settings(c)),
                    ],
                  ],
                ),
              ),
              const Divider(height: 1),
              if (compact)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: _status(c),
                ),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 8 : 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    if (compact)
                      const Spacer()
                    else
                      Expanded(child: _status(c)),
                    if (_output != null && _directory != null)
                      TextButton(
                        onPressed: () =>
                            widget.work.platform.reveal(_directory!),
                        child: const Text('打开目录'),
                      ),
                    TextButton(
                      onPressed: _working ? null : () => Navigator.pop(context),
                      child: Text(_output == null ? '关闭' : '完成'),
                    ),
                    const SizedBox(width: 6),
                    DeskButton(
                      _working ? '正在导出…' : '导出拼图',
                      icon: Icons.ios_share,
                      primary: true,
                      onTap: canExport ? _export : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _previewView(DeskColors c) {
    if (_selected.length < 2) {
      return Center(child: Text('至少选两张照片', style: c.meta(13)));
    }
    final text = _previewError;
    if (text != null) {
      return Center(
        child: Text('预览失败：$text', style: TextStyle(color: c.danger)),
      );
    }
    final image = _preview;
    if (image == null) {
      return const Center(
        child: SizedBox.square(
          dimension: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return Center(
      child: RawImage(
        image: image,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
      ),
    );
  }

  Widget _valueSlider(
    DeskColors c,
    String label,
    double value,
    double min,
    double max,
    String readout,
    ValueChanged<double>? onChanged, {
    required int divisions,
  }) => Row(
    children: [
      Text(label, style: c.meta(11)),
      Expanded(
        child: Slider(
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          divisions: divisions,
          label: readout,
          semanticFormatterCallback: (_) => '$label $readout',
          onChanged: onChanged,
        ),
      ),
      Text(readout, style: c.meta(11)),
    ],
  );

  List<Widget> _overlayControls(
    DeskColors c, {
    required CollageOverlay value,
    required String textLabel,
    required int limit,
    required ValueChanged<CollageOverlay> onChange,
  }) => [
    TextFormField(
      initialValue: value.text,
      enabled: !_working,
      maxLength: limit,
      maxLines: 2,
      decoration: InputDecoration(labelText: textLabel, counterText: ''),
      onChanged: (text) => onChange(value.copyWith(text: text)),
    ),
    _valueSlider(
      c,
      '左右位置',
      value.x,
      0,
      1,
      '${(value.x * 100).round()}%',
      _working ? null : (x) => onChange(value.copyWith(x: x)),
      divisions: 20,
    ),
    _valueSlider(
      c,
      '上下位置',
      value.y,
      0,
      1,
      '${(value.y * 100).round()}%',
      _working ? null : (y) => onChange(value.copyWith(y: y)),
      divisions: 20,
    ),
    _valueSlider(
      c,
      '字号比例',
      value.scale,
      .55,
      2.2,
      '${(value.scale * 100).round()}%',
      _working ? null : (scale) => onChange(value.copyWith(scale: scale)),
      divisions: 33,
    ),
    Wrap(
      spacing: 5,
      children: [
        ChoiceChip(
          label: const Text('浅色字'),
          selected: value.light,
          onSelected: _working
              ? null
              : (_) => onChange(value.copyWith(light: true)),
        ),
        ChoiceChip(
          label: const Text('深色字'),
          selected: !value.light,
          onSelected: _working
              ? null
              : (_) => onChange(value.copyWith(light: false)),
        ),
        FilterChip(
          label: const Text('半透明底'),
          selected: value.backing,
          onSelected: _working
              ? null
              : (backing) => onChange(value.copyWith(backing: backing)),
        ),
      ],
    ),
  ];

  List<Widget> _splitControls(DeskColors c) {
    final count = _selected.length;
    if (count < 2) return [];
    final allocation = _split.allocations(count);
    final columns = _split.axis == CollageSplitAxis.columns;
    Widget allocate(int index) {
      final earlier = allocation.take(index).fold<int>(0, (a, b) => a + b);
      final maximum = count - earlier - (allocation.length - index - 1);
      return Row(
        children: [
          Expanded(
            child: Text(
              '第 ${index + 1} ${columns ? '栏' : '区'}张数',
              style: c.meta(11),
            ),
          ),
          GlassDropdown<int>(
            value: allocation[index],
            items: [
              for (var i = 1; i <= maximum; i++)
                DropdownMenuItem(value: i, child: Text('$i 张')),
            ],
            onChanged: _working
                ? null
                : (number) {
                    if (number == null) return;
                    _change(() {
                      if (index == 0) {
                        _split = _split.copyWith(leadingCount: number);
                      } else {
                        final extra = allocation
                            .skip(1)
                            .take(allocation.length - 2)
                            .toList();
                        extra[index - 1] = number;
                        _split = _split.copyWith(extraCounts: extra);
                      }
                    });
                  },
          ),
        ],
      );
    }

    return [
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        children: [
          for (final axis in CollageSplitAxis.values)
            ChoiceChip(
              label: Text(axis.label),
              selected: _split.axis == axis,
              onSelected: _working
                  ? null
                  : (_) => _change(() => _split = _split.copyWith(axis: axis)),
            ),
        ],
      ),
      Row(
        children: [
          Expanded(child: Text('板面比例', style: c.meta(11))),
          GlassDropdown<CollageSplitAspect>(
            value: _split.aspect,
            items: [
              for (final aspect in CollageSplitAspect.values)
                DropdownMenuItem(value: aspect, child: Text(aspect.label)),
            ],
            onChanged: _working
                ? null
                : (aspect) {
                    if (aspect != null) {
                      _change(() => _split = _split.copyWith(aspect: aspect));
                    }
                  },
          ),
        ],
      ),
      Row(
        children: [
          Expanded(child: Text(columns ? '分栏数量' : '分区数量', style: c.meta(11))),
          GlassDropdown<int>(
            value: allocation.length,
            items: [
              for (var i = 2; i <= count && i <= 4; i++)
                DropdownMenuItem(
                  value: i,
                  child: Text('$i ${columns ? '栏' : '区'}'),
                ),
            ],
            onChanged: _working
                ? null
                : (number) {
                    if (number != null) {
                      _change(
                        () => _split = _split.copyWith(bandCount: number),
                      );
                    }
                  },
          ),
        ],
      ),
      for (var index = 0; index < allocation.length - 1; index++)
        allocate(index),
      _valueSlider(
        c,
        columns ? '首栏宽度' : '首区高度',
        _split.leadingShare,
        .22,
        .78,
        '${(_split.leadingShare * 100).round()}%',
        _working
            ? null
            : (ratio) =>
                  _change(() => _split = _split.copyWith(leadingShare: ratio)),
        divisions: 28,
      ),
      if (allocation.length >= 3)
        for (var index = 1; index < allocation.length; index++)
          _valueSlider(
            c,
            '第 ${index + 1} ${columns ? '栏' : '区'}权重',
            _split.bandWeight(index - 1),
            .5,
            2.5,
            '${_split.bandWeight(index - 1).toStringAsFixed(2)}×',
            _working
                ? null
                : (weight) => _change(() {
                    final weights = [
                      for (var i = 0; i < allocation.length - 1; i++)
                        _split.bandWeight(i),
                    ];
                    weights[index - 1] = weight;
                    _split = _split.copyWith(bandWeights: weights);
                  }),
            divisions: 8,
          ),
      Wrap(
        spacing: 3,
        children: [
          TextButton(
            onPressed: _working
                ? null
                : () => _change(() {
                    _split = _split.copyWith(
                      axis: CollageSplitAxis.columns,
                      bandCount: 2,
                      leadingCount: 1,
                      leadingShare: .62,
                    );
                  }),
            child: const Text('左大右多'),
          ),
          TextButton(
            onPressed: _working
                ? null
                : () => _change(() {
                    _split = _split.copyWith(
                      axis: CollageSplitAxis.rows,
                      bandCount: 2,
                      leadingCount: count - 1,
                      leadingShare: .42,
                    );
                  }),
            child: const Text('上多下整'),
          ),
        ],
      ),
      Text(
        '按照片顺序分配：${allocation.join(' / ')} 张；末区取余数。点照片行的文字图标可调整对应格子的权重。',
        style: c.meta(11),
      ),
    ];
  }

  Widget _settings(DeskColors c) {
    final additions = [
      for (final entry in _available)
        if (!_selected.contains(entry)) entry,
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '照片顺序 · ${_selected.length}/12',
            style: c.label(12, FontWeight.w700),
          ),
          const SizedBox(height: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 155),
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              shrinkWrap: true,
              itemCount: _selected.length,
              onReorderItem: (from, to) {
                if (_working) return;
                _change(() {
                  _selected.insert(to, _selected.removeAt(from));
                });
              },
              itemBuilder: (context, index) {
                final entry = _selected[index];
                final settings = _settingsFor(entry);
                return Padding(
                  key: ObjectKey(entry),
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Row(
                    children: [
                      ReorderableDragStartListener(
                        index: index,
                        enabled: !_working,
                        child: Tooltip(
                          message: '拖动排序',
                          child: Icon(
                            Icons.drag_handle,
                            size: 17,
                            color: c.secondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      SizedBox(
                        width: 24,
                        height: 24,
                        child: RawImage(
                          image: _thumbnails[entry],
                          fit: BoxFit.contain,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Tooltip(
                          message: entry.source.filename,
                          child: Text(
                            entry.source.filename,
                            style: c.label(11),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '设置本格文字与占比',
                        iconSize: 15,
                        visualDensity: VisualDensity.compact,
                        onPressed: _working ? null : () => _editCell(entry),
                        icon: Icon(
                          Icons.text_fields,
                          color:
                              settings.overlay.text.trim().isNotEmpty ||
                                  settings.weight != 1
                              ? c.accent
                              : null,
                        ),
                      ),
                      IconButton(
                        tooltip: '上移一位',
                        iconSize: 15,
                        visualDensity: VisualDensity.compact,
                        onPressed: _working || index == 0
                            ? null
                            : () => _change(
                                () => _selected.insert(
                                  index - 1,
                                  _selected.removeAt(index),
                                ),
                              ),
                        icon: const Icon(Icons.keyboard_arrow_up),
                      ),
                      IconButton(
                        tooltip: '下移一位',
                        iconSize: 15,
                        visualDensity: VisualDensity.compact,
                        onPressed: _working || index == _selected.length - 1
                            ? null
                            : () => _change(
                                () => _selected.insert(
                                  index + 1,
                                  _selected.removeAt(index),
                                ),
                              ),
                        icon: const Icon(Icons.keyboard_arrow_down),
                      ),
                      IconButton(
                        tooltip: '移出拼图',
                        iconSize: 15,
                        visualDensity: VisualDensity.compact,
                        onPressed: _working
                            ? null
                            : () => _change(() => _selected.remove(entry)),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          if (_selected.length < 12 && additions.isNotEmpty)
            GlassDropdown<PhotoEntry>(
              expand: true,
              hint: const Text('添加批次照片'),
              items: [
                for (final entry in additions)
                  DropdownMenuItem(
                    value: entry,
                    child: Text(
                      entry.source.filename,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _working
                  ? null
                  : (entry) {
                      if (entry != null) _change(() => _selected.add(entry));
                    },
            ),
          if (_available.length >= 12)
            TextButton(
              onPressed: _working
                  ? null
                  : () => _change(() {
                      _selected.clear();
                      _selected.addAll(_available.take(12));
                      _layout = CollageLayout.twelve;
                    }),
              child: const Text('使用批次前 12 张制作十二格'),
            ),
          if (_layoutNotice != null)
            Text(
              _layoutNotice!,
              style: TextStyle(color: c.danger, fontSize: 11),
            ),
          const Divider(height: 19),
          Text('边框与水印范围', style: c.label(12, FontWeight.w700)),
          Wrap(
            spacing: 4,
            children: [
              for (final value in CollageScope.values)
                ChoiceChip(
                  label: Text(value.label, style: c.meta(11)),
                  selected: _scope == value,
                  onSelected: _working
                      ? null
                      : (_) => _change(() => _scope = value),
                ),
            ],
          ),
          Text(
            _scope == CollageScope.canvas
                ? '对整张拼图套用当前批次样式。'
                : '逐张套用照片的当前样式与文字；水印序号沿用工作台顺序。',
            style: c.meta(11),
          ),
          const Divider(height: 19),
          Text('纸页母版', style: c.label(12, FontWeight.w700)),
          Wrap(
            spacing: 4,
            children: [
              for (final page in CollagePage.values)
                ChoiceChip(
                  label: Text(page.label, style: c.meta(11)),
                  selected: _page == page,
                  onSelected: _working
                      ? null
                      : (_) => _change(() => _page = page),
                ),
            ],
          ),
          if (_page != CollagePage.plain) ...[
            const SizedBox(height: 5),
            if (_page == CollagePage.annual)
              Text(_dateNote, style: c.meta(11))
            else
              TextFormField(
                initialValue: _pageTitle,
                key: const ValueKey('collage-page-title'),
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: '纸页标题',
                  counterText: '',
                ),
                enabled: !_working,
                onChanged: (v) => _change(() => _pageTitle = v),
              ),
            TextFormField(
              initialValue: _pageCaption,
              key: const ValueKey('collage-page-caption'),
              maxLength: 160,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: '页脚说明（可选）',
                counterText: '',
              ),
              enabled: !_working,
              onChanged: (v) => _change(() => _pageCaption = v),
            ),
            const SizedBox(height: 8),
          ],
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('板内覆盖标题', style: c.label(12, FontWeight.w700)),
            subtitle: Text('独立于纸页标题，文字可以跨格。', style: c.meta(11)),
            value: _showBoardTitle,
            onChanged: _working
                ? null
                : (enabled) => _change(() => _showBoardTitle = enabled),
          ),
          if (_showBoardTitle)
            ..._overlayControls(
              c,
              value: _boardTitle,
              textLabel: '板内标题',
              limit: 100,
              onChange: (value) => _change(() => _boardTitle = value),
            ),
          const Divider(height: 19),
          Text('布局', style: c.label(12, FontWeight.w700)),
          Wrap(
            spacing: 4,
            children: [
              for (final value in CollageLayout.values)
                ChoiceChip(
                  label: Text(value.label, style: c.meta(11)),
                  selected: _layout == value,
                  onSelected: _working || !value.accepts(_selected.length)
                      ? null
                      : (_) => _change(() => _layout = value),
                ),
            ],
          ),
          if (_layout == CollageLayout.splitGrid) ..._splitControls(c),
          if (_layout.sheet) ...[
            const SizedBox(height: 6),
            GlassDropdown<CollageLabel>(
              key: ValueKey(_label),
              value: _label,
              expand: true,
              label: '格子标签',
              items: [
                for (final mode in CollageLabel.values)
                  DropdownMenuItem(value: mode, child: Text(mode.label)),
              ],
              onChanged: _working
                  ? null
                  : (mode) {
                      if (mode != null) _change(() => _label = mode);
                    },
            ),
            Text('年月来自每张拍摄日期；不把第几格当作月份。', style: c.meta(11)),
          ],
          if (_layout == CollageLayout.filmPair)
            Text('胶片双联使用固定墨黑轨道；所有照片等比完整放入。', style: c.meta(11)),
          const SizedBox(height: 5),
          Row(
            children: [
              Text('留白', style: c.label(12)),
              Expanded(
                child: Slider(
                  min: 0,
                  max: .12,
                  divisions: 24,
                  label: '${(_gap * 100).toStringAsFixed(1)}%',
                  value: _gap,
                  onChanged: _working
                      ? null
                      : (value) => _change(() => _gap = value),
                ),
              ),
              Text('${(_gap * 100).toStringAsFixed(1)}%', style: c.meta(11)),
            ],
          ),
          Wrap(
            spacing: 5,
            children: [
              for (final paper in CollagePaper.values)
                ChoiceChip(
                  label: Text(paper.label, style: c.meta(11)),
                  selected: _paper == paper,
                  onSelected: _working
                      ? null
                      : (_) => _change(() => _paper = paper),
                ),
            ],
          ),
          const Divider(height: 19),
          Row(
            children: [
              Expanded(child: Text('格式', style: c.label(12))),
              GlassDropdown<OutputFormat>(
                value: _format,
                items: const [
                  DropdownMenuItem(
                    value: OutputFormat.jpeg,
                    child: Text('JPEG'),
                  ),
                  DropdownMenuItem(value: OutputFormat.png, child: Text('PNG')),
                ],
                onChanged: _working
                    ? null
                    : (value) {
                        if (value != null) _change(() => _format = value);
                      },
              ),
            ],
          ),
          if (_directory != null)
            TextButton.icon(
              onPressed: _working
                  ? null
                  : () => setState(() {
                      _directory = null;
                      _output = null;
                    }),
              icon: const Icon(Icons.folder_open, size: 15),
              label: const Text('重选导出目录'),
            ),
          Text(
            '照片等比放入、不裁切。成片最长边 4608 px、至多 1200 万像素；不写入原片 EXIF。',
            style: c.meta(11),
          ),
        ],
      ),
    );
  }

  Widget _status(DeskColors c) {
    if (_error case final String message) {
      return Tooltip(
        message: message,
        child: Text(
          '导出失败：$message',
          style: TextStyle(color: c.danger, fontSize: 12),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }
    if (_output case final String file) {
      return Tooltip(
        message: file,
        child: Text(
          '已保存 ${file.split('/').last}',
          style: TextStyle(color: c.ready, fontSize: 12),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }
    return Text('导出为独立新文件，不修改原图。', style: c.meta(12));
  }
}
