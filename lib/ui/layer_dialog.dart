import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'glass.dart';

import '../core/frame_renderer.dart';
import '../core/models.dart';
import '../core/watermark_tokens.dart';
import '../core/workspace.dart';
import 'desk_theme.dart';
import 'proof.dart';

Future<List<TextWatermarkLayer>?> editWatermarkLayers(
  BuildContext context,
  List<TextWatermarkLayer> initial, {
  PhotoEntry? preview,
  PhotoEntry? middle,
  PhotoEntry? bottom,
  FrameStyle? previewStyle,
  int ordinal = 0,
  ui.Image? logo,
}) => showGlassDialog<List<TextWatermarkLayer>>(
  context: context,
  builder: (context) => _LayerDialog(
    initial: initial,
    preview: preview,
    middle: middle,
    bottom: bottom,
    previewStyle: previewStyle,
    logo: logo,
    ordinal: ordinal,
  ),
);

class _LayerDialog extends StatefulWidget {
  const _LayerDialog({
    required this.initial,
    required this.preview,
    this.middle,
    this.bottom,
    required this.previewStyle,
    required this.logo,
    required this.ordinal,
  });
  final List<TextWatermarkLayer> initial;
  final PhotoEntry? preview, middle, bottom;
  final FrameStyle? previewStyle;
  final ui.Image? logo;
  final int ordinal;

  @override
  State<_LayerDialog> createState() => _LayerDialogState();
}

class _LayerDialogState extends State<_LayerDialog> {
  late final List<TextWatermarkLayer> _layers;
  late final TextEditingController _text;
  PhotoEntry? _snapshot, _middle, _bottom;
  ui.Image? _snapshotLogo;
  int _selected = 0;
  TextWatermarkLayer? get _layer => _layers.isEmpty ? null : _layers[_selected];

  @override
  void initState() {
    super.initState();
    _layers = [...widget.initial];
    _text = TextEditingController(text: _layer?.text ?? '');
    if (widget.preview case final photo?) {
      _snapshot = photo.previewSnapshot();
      _middle = widget.middle?.previewSnapshot();
      _bottom = widget.bottom?.previewSnapshot();
      _snapshotLogo = widget.logo?.clone();
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _snapshot?.dispose();
    _middle?.dispose();
    _bottom?.dispose();
    _snapshotLogo?.dispose();
    super.dispose();
  }

  void _pick(int index) {
    _selected = _layers.isEmpty ? 0 : index.clamp(0, _layers.length - 1);
    _text.text = _layer?.text ?? '';
  }

  void _change(TextWatermarkLayer next) {
    if (_layer != null) setState(() => _layers[_selected] = next);
  }

  void _move(int direction) {
    final next = _selected + direction;
    if (next < 0 || next >= _layers.length) return;
    setState(() {
      final item = _layers.removeAt(_selected);
      _layers.insert(next, item);
      _pick(next);
    });
  }

  Widget _control(
    String label,
    double value,
    double lo,
    double hi,
    ValueChanged<double> onChanged,
  ) => Row(
    children: [
      SizedBox(width: 64, child: Text(label)),
      Expanded(
        child: Slider(value: value, min: lo, max: hi, onChanged: onChanged),
      ),
      Text('${(value * 100).round()}%'),
    ],
  );

  Widget _proof(PhotoEntry snapshot, FrameStyle draft) => LayoutBuilder(
    builder: (context, bounds) {
      final viewport = Size(bounds.maxWidth, bounds.maxHeight);
      final geometry = FrameGeometry.resolve(
        snapshot.displayed,
        draft,
        secondaryPhoto: _middle?.displayed,
        thirdPhoto: _bottom?.displayed,
      );
      final fitted = applyBoxFit(
        BoxFit.contain,
        geometry.size,
        viewport,
      ).destination;
      final inBox = Alignment.center.inscribe(fitted, Offset.zero & viewport);
      final k = fitted.width / geometry.size.width;
      final photo = Rect.fromLTWH(
        inBox.left + geometry.photo.left * k,
        inBox.top + geometry.photo.top * k,
        geometry.photo.width * k,
        geometry.photo.height * k,
      );

      void move(Offset point) {
        final layer = _layer;
        if (layer == null ||
            layer.pattern != TextLayerPattern.single ||
            photo.isEmpty ||
            !photo.contains(point)) {
          return;
        }
        _change(
          layer.copyWith(
            x: (point.dx - photo.left) / photo.width,
            y: (point.dy - photo.top) / photo.height,
          ),
        );
      }

      final single = _layer?.pattern == TextLayerPattern.single;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: single ? (details) => move(details.localPosition) : null,
        onPanStart: single ? (details) => move(details.localPosition) : null,
        onPanUpdate: single ? (details) => move(details.localPosition) : null,
        child: Proof(
          entry: snapshot,
          style: draft,
          logo: _snapshotLogo,
          secondaryEntry: _middle,
          thirdEntry: _bottom,
          thumb: true,
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final layer = _layer;
    final snapshot = _snapshot;
    final c = DeskColors.of(context);
    final preview = snapshot == null || widget.previewStyle == null
        ? null
        : resolveWatermarkTokens(
            widget.previewStyle!.copyWith(watermark: true, textLayers: _layers),
            snapshot.displayed,
            widget.ordinal,
          );
    const colors = {
      0xfffcfaf5: '暖白',
      0xff232a27: '墨色',
      0xffd7a36a: '铜色',
      0xffb1ced3: '湖蓝',
    };
    return AlertDialog(
      title: const Text('附加文字水印层'),
      scrollable: true,
      content: SizedBox(
        width: dialogWidth(context, 478),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('附加层独立于当前模板，只画在照片内。点「应用」才更新整组样式。'),
            if (snapshot != null && preview != null) ...[
              const SizedBox(height: 9),
              Text(
                layer?.pattern == TextLayerPattern.single
                    ? '当前照片 · 可在照片内点按或拖动此层'
                    : '当前照片 · 草稿预览',
                style: c.meta(12),
              ),
              const SizedBox(height: 4),
              Container(
                height: 168,
                width: double.infinity,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: c.stage,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: c.line),
                ),
                child: _proof(snapshot, preview),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 5,
              children: [
                for (final (i, item) in _layers.indexed)
                  ChoiceChip(
                    label: Text(
                      item.text.trim().isEmpty
                          ? '文字层 ${i + 1}'
                          : (item.text.length > 12
                                ? '${item.text.substring(0, 12)}…'
                                : item.text),
                    ),
                    selected: i == _selected,
                    onSelected: (_) => setState(() => _pick(i)),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.add, size: 15),
                  label: const Text('新增文字层'),
                  onPressed: _layers.length >= 6
                      ? null
                      : () {
                          setState(() {
                            _layers.add(
                              TextWatermarkLayer(
                                text: '',
                                y: .72 + .035 * _layers.length,
                              ),
                            );
                            _pick(_layers.length - 1);
                          });
                        },
                ),
              ],
            ),
            if (layer != null) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _text,
                maxLength: 260,
                minLines: 1,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: '文字',
                  suffixIcon: GlassPopupMenuButton<WatermarkToken>(
                    tooltip: '插入动态字段',
                    icon: const Icon(Icons.data_object_rounded, size: 16),
                    onSelected: (v) {
                      final next = '${_text.text}${v.placeholder}';
                      if (next.length > 260) return;
                      _text.text = next;
                      _change(layer.copyWith(text: next));
                    },
                    itemBuilder: (_) => [
                      for (final x in WatermarkToken.values)
                        PopupMenuItem(value: x, child: Text(x.label)),
                    ],
                  ),
                ),
                onChanged: (v) => _change(layer.copyWith(text: v)),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: GlassDropdown(
                      key: ValueKey('pattern-$_selected-${layer.pattern.name}'),
                      value: layer.pattern,
                      expand: true,
                      label: '铺排方式',
                      items: [
                        for (final mode in TextLayerPattern.values)
                          DropdownMenuItem(
                            value: mode,
                            child: Text(mode.label),
                          ),
                      ],
                      onChanged: (mode) {
                        if (mode != null) {
                          _change(layer.copyWith(pattern: mode));
                        }
                      },
                    ),
                  ),
                  if (layer.pattern != TextLayerPattern.single) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: GlassDropdown(
                        key: ValueKey(
                          'density-$_selected-${layer.density.name}',
                        ),
                        value: layer.density,
                        expand: true,
                        label: '铺排密度',
                        items: [
                          for (final density in TextLayerDensity.values)
                            DropdownMenuItem(
                              value: density,
                              child: Text(density.label),
                            ),
                        ],
                        onChanged: (density) {
                          if (density != null) {
                            _change(layer.copyWith(density: density));
                          }
                        },
                      ),
                    ),
                  ],
                ],
              ),
              Row(
                children: [
                  const SizedBox(width: 64, child: Text('旋转')),
                  Expanded(
                    child: Slider(
                      value: layer.degrees,
                      min: -180,
                      max: 180,
                      divisions: 360,
                      semanticFormatterCallback: (v) => '${v.round()} 度',
                      onChanged: (v) => _change(layer.copyWith(degrees: v)),
                    ),
                  ),
                  Text('${layer.degrees.round()}°'),
                  IconButton(
                    tooltip: '角度归零',
                    icon: const Icon(Icons.refresh, size: 15),
                    onPressed: layer.degrees == 0
                        ? null
                        : () => _change(layer.copyWith(degrees: 0)),
                  ),
                ],
              ),
              _control(
                layer.pattern == TextLayerPattern.single ? '横向' : '横向偏移',
                layer.x,
                0,
                1,
                (v) => _change(layer.copyWith(x: v)),
              ),
              _control(
                layer.pattern == TextLayerPattern.single ? '纵向' : '纵向偏移',
                layer.y,
                0,
                1,
                (v) => _change(layer.copyWith(y: v)),
              ),
              _control(
                '字号',
                layer.scale,
                .35,
                3,
                (v) => _change(layer.copyWith(scale: v)),
              ),
              _control(
                '透明度',
                layer.opacity,
                .08,
                1,
                (v) => _change(layer.copyWith(opacity: v)),
              ),
              Row(
                children: [
                  const Text('字色'),
                  const SizedBox(width: 8),
                  GlassDropdown<int>(
                    value: colors.containsKey(layer.color) ? layer.color : null,
                    hint: const Text('自定义色'),
                    items: [
                      for (final e in colors.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) {
                      if (v != null) _change(layer.copyWith(color: v));
                    },
                  ),
                  const Spacer(),
                  const Text('斜体'),
                  Switch(
                    value: layer.italic,
                    onChanged: (v) => _change(layer.copyWith(italic: v)),
                  ),
                ],
              ),
              Row(
                children: [
                  IconButton(
                    tooltip: '此层前移',
                    onPressed: _selected > 0 ? () => _move(-1) : null,
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  IconButton(
                    tooltip: '此层后移',
                    onPressed: _selected < _layers.length - 1
                        ? () => _move(1)
                        : null,
                    icon: const Icon(Icons.arrow_forward_rounded),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: '复制此层',
                    onPressed: _layers.length >= 6
                        ? null
                        : () => setState(() {
                            final index = _selected + 1;
                            _layers.insert(index, layer.copyWith());
                            _pick(index);
                          }),
                    icon: const Icon(Icons.copy_outlined, size: 16),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _layers.removeAt(_selected);
                      _pick(_selected);
                    }),
                    child: const Text('移除此层'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            _layers.where((e) => e.text.trim().isNotEmpty).toList(),
          ),
          child: const Text('应用'),
        ),
      ],
    );
  }
}
