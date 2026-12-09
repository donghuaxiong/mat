import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'glass.dart';

import '../core/frame_renderer.dart';
import '../core/models.dart';
import '../core/watermark_tokens.dart';
import '../core/workspace.dart';
import 'desk_theme.dart';
import 'proof.dart';

typedef LogoLayoutEdit = ({LogoLayout? layout});

Future<LogoLayoutEdit?> editLogoLayout(
  BuildContext context, {
  required FrameStyle style,
  required ui.Image logo,
  required PhotoEntry? photo,
  required int ordinal,
  PhotoEntry? middle,
  PhotoEntry? bottom,
}) => showGlassDialog<LogoLayoutEdit>(
  context: context,
  builder: (_) => _LogoDialog(
    style: style,
    logo: logo,
    photo: photo,
    ordinal: ordinal,
    middle: middle,
    bottom: bottom,
  ),
);

class _LogoDialog extends StatefulWidget {
  const _LogoDialog({
    required this.style,
    required this.logo,
    required this.photo,
    required this.ordinal,
    this.middle,
    this.bottom,
  });

  final FrameStyle style;
  final ui.Image logo;
  final PhotoEntry? photo, middle, bottom;
  final int ordinal;

  @override
  State<_LogoDialog> createState() => _LogoDialogState();
}

class _LogoDialogState extends State<_LogoDialog> {
  late final ui.Image _logo;
  late final PhotoEntry? _photo, _middle, _bottom;
  late LogoLayout _draft;
  late bool _independent;
  Offset? _dragDelta;

  @override
  void initState() {
    super.initState();
    _logo = widget.logo.clone();
    _independent = widget.style.logoLayout != null;
    _draft = widget.style.logoLayout ?? const LogoLayout();
    _photo = widget.photo?.previewSnapshot();
    _middle = widget.middle?.previewSnapshot();
    _bottom = widget.bottom?.previewSnapshot();
  }

  @override
  void dispose() {
    _photo?.dispose();
    _middle?.dispose();
    _bottom?.dispose();
    _logo.dispose();
    super.dispose();
  }

  void _update(LogoLayout next) => setState(() => _draft = next);

  Widget _preview(DeskColors c) {
    final entry = _photo;
    if (entry == null) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          RawImage(image: _logo, width: 120, height: 100, fit: BoxFit.contain),
          const SizedBox(height: 8),
          Text('导入照片后可预览成片并拖动标识', style: c.meta(12)),
        ],
      );
    }
    final draft = resolveWatermarkTokens(
      widget.style.copyWith(
        watermark: true,
        logoLayout: _independent ? _draft : null,
        clearLogoLayout: !_independent,
      ),
      entry.displayed,
      widget.ordinal,
    );
    return LayoutBuilder(
      builder: (context, outer) {
        final surface = Size(outer.maxWidth, outer.maxHeight);
        final frame = FrameGeometry.resolve(
          entry.displayed,
          draft,
          secondaryPhoto: _middle?.displayed,
          thirdPhoto: _bottom?.displayed,
        );
        final viewport = Alignment.center.inscribe(
          applyBoxFit(BoxFit.contain, frame.size, surface).destination,
          Offset.zero & surface,
        );
        final k = viewport.width / frame.size.width;
        Rect toScreen(Rect rect) => Rect.fromLTWH(
          viewport.left + rect.left * k,
          viewport.top + rect.top * k,
          rect.width * k,
          rect.height * k,
        );
        final area = FloatingLogoGeometry.anchorRect(frame, _draft);
        final placement = _independent
            ? FloatingLogoGeometry.resolve(
                area,
                _draft,
                _logo.width,
                _logo.height,
              )
            : null;
        final screen = toScreen(area);
        final guide = placement == null ? null : toScreen(placement.bounds);

        void place(Offset point) {
          if (screen.isEmpty) return;
          _update(
            _draft.copyWith(
              point: MarkPoint(
                ((point.dx - screen.left) / screen.width).clamp(0.0, 1.0),
                ((point.dy - screen.top) / screen.height).clamp(0.0, 1.0),
              ),
            ),
          );
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: guide == null
              ? null
              : (event) {
                  if (screen.contains(event.localPosition)) {
                    place(event.localPosition);
                  }
                },
          onPanStart: guide == null
              ? null
              : (event) {
                  if (!screen.contains(event.localPosition)) return;
                  _dragDelta = guide.inflate(5).contains(event.localPosition)
                      ? event.localPosition - guide.center
                      : Offset.zero;
                  place(event.localPosition - _dragDelta!);
                },
          onPanUpdate: guide == null
              ? null
              : (event) {
                  final delta = _dragDelta;
                  if (delta != null) place(event.localPosition - delta);
                },
          onPanEnd: guide == null ? null : (_) => _dragDelta = null,
          onPanCancel: guide == null ? null : () => _dragDelta = null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Proof(
                entry: entry,
                style: draft,
                logo: _logo,
                thumb: true,
                secondaryEntry: _middle,
                thirdEntry: _bottom,
              ),
              if (guide != null)
                Positioned.fromRect(
                  rect: guide.inflate(2),
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: c.accent),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    String Function(double) read,
    ValueChanged<double> change, {
    int? divisions,
  }) => Row(
    children: [
      SizedBox(width: 69, child: Text(label)),
      Expanded(
        child: Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          label: read(value),
          semanticFormatterCallback: read,
          onChanged: change,
        ),
      ),
      SizedBox(width: 45, child: Text(read(value), textAlign: TextAlign.right)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    String pct(double v) => '${(v * 100).round()}%';
    return AlertDialog(
      title: const Text('PNG 标识位置'),
      scrollable: true,
      content: SizedBox(
        width: dialogWidth(context, 440),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            DeskSegments(
              choices: const [
                DeskSegment(false, '跟随模板'),
                DeskSegment(true, '独立定位'),
              ],
              value: _independent,
              onChanged: (v) => setState(() => _independent = v),
            ),
            const SizedBox(height: 8),
            Text(
              _independent ? '可在指定区域内点按或拖动；不改变原图和边框。' : '标识在模板指定的水印位置显示。',
              style: c.meta(12),
            ),
            const SizedBox(height: 7),
            Container(
              height: dialogHeight(context, 184),
              width: double.infinity,
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: c.stage,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: c.line),
              ),
              child: _preview(c),
            ),
            if (_independent) ...[
              const SizedBox(height: 8),
              DeskSegments(
                choices: [
                  for (final area in LogoAnchorArea.values)
                    DeskSegment(area, area.label),
                ],
                value: _draft.area,
                onChanged: (area) => _update(_draft.copyWith(area: area)),
              ),
              const SizedBox(height: 5),
              _slider(
                '横向',
                _draft.point.x,
                0,
                1,
                pct,
                (x) => _update(
                  _draft.copyWith(point: MarkPoint(x, _draft.point.y)),
                ),
              ),
              _slider(
                '纵向',
                _draft.point.y,
                0,
                1,
                pct,
                (y) => _update(
                  _draft.copyWith(point: MarkPoint(_draft.point.x, y)),
                ),
              ),
              _slider(
                '标识大小',
                _draft.scale,
                LogoLayout.minScale,
                LogoLayout.maxScale,
                pct,
                (v) => _update(_draft.copyWith(scale: v)),
              ),
              _slider(
                '透明度',
                _draft.opacity,
                .05,
                1,
                pct,
                (v) => _update(_draft.copyWith(opacity: v)),
              ),
              _slider(
                '旋转',
                _draft.degrees,
                -180,
                180,
                (v) => '${v.round()}°',
                (v) => _update(_draft.copyWith(degrees: v)),
                divisions: 360,
              ),
              TextButton(
                onPressed: () => _update(const LogoLayout()),
                child: const Text('重置独立位置'),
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
          onPressed: () =>
              Navigator.pop(context, (layout: _independent ? _draft : null)),
          child: const Text('应用'),
        ),
      ],
    );
  }
}
