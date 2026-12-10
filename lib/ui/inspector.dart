import 'dart:async';

import 'package:flutter/material.dart';

import 'glass.dart';
import '../core/frame_renderer.dart';
import '../core/models.dart';
import '../core/watermark_tokens.dart';
import '../core/workspace.dart';
import 'desk_theme.dart';
import 'layer_dialog.dart';
import 'logo_dialog.dart';
import 'preset_library.dart';

class Inspector extends StatefulWidget {
  const Inspector({
    super.key,
    required this.work,
    required this.width,
    this.onPresetLibrary,
    this.sections,
  });
  final Workspace work;
  final double width;
  final VoidCallback? onPresetLibrary;

  /// Names of the top-level sections to render. Null shows everything, which
  /// is what the desktop rail wants; the mobile editor passes one tab's worth.
  final Set<String>? sections;
  @override
  State<Inspector> createState() => _InspectorState();
}

class _InspectorState extends State<Inspector> {
  late final TextEditingController _signature;
  late final TextEditingController _subtitle;
  final ScrollController _scroll = ScrollController();
  Workspace get w => widget.work;
  bool _on(String name) =>
      widget.sections == null || widget.sections!.contains(name);
  FrameStyle get _textStyle =>
      w.current == null ? w.style : w.editableStyleFor(w.current!);

  @override
  void initState() {
    super.initState();
    _signature = TextEditingController(text: _textStyle.signature);
    _subtitle = TextEditingController(text: _textStyle.subtitle);
  }

  @override
  void didUpdateWidget(covariant Inspector oldWidget) {
    super.didUpdateWidget(oldWidget);
    final edited = _textStyle;
    if (_signature.text != edited.signature) {
      _signature.text = edited.signature;
    }
    if (_subtitle.text != edited.subtitle) _subtitle.text = edited.subtitle;
  }

  @override
  void dispose() {
    _scroll.dispose();
    _signature.dispose();
    _subtitle.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final captured = _textStyle;
    final controller = TextEditingController(text: captured.template.name);
    final name = await showGlassDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('存为我的模板'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(labelText: '模板名称', counterText: ''),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    // Leave the controller alive until the closing overlay finishes.
    Future<void>.delayed(const Duration(milliseconds: 280), controller.dispose);
    if (name != null && mounted) await w.savePreset(name, captured: captured);
  }

  Future<void> _edit(PhotoEntry photo, PhotoField field, String value) async {
    final controller = TextEditingController(text: value);
    final result = await showGlassDialog<(bool, String)>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('当前照片 · ${field.label}'),
        content: SizedBox(
          width: 320,
          child: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 120,
            decoration: InputDecoration(
              hintText: field.label,
              helperText: photo.source.filename,
            ),
            onSubmitted: (text) => Navigator.pop(context, (true, text.trim())),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, (false, '')),
            child: const Text('恢复自动读取'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, (true, controller.text.trim())),
            child: const Text('应用'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 280), controller.dispose);
    if (result != null && mounted && w.current == photo) {
      w.editCurrent(field, result.$1 ? result.$2 : null);
    }
  }

  Future<void> _logoLibrary() async {
    final item = await showGlassDialog<SavedLogo>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('我的标识'),
          scrollable: true,
          content: SizedBox(
            width: 355,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (w.savedLogos.isEmpty)
                  const Text('标识库为空。可以先导入透明 PNG，再保存到这里。'),
                for (final logo in w.savedLogos)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.photo_outlined, size: 16),
                    title: Text(logo.name),
                    onTap: () => Navigator.pop(context, logo),
                    trailing: IconButton(
                      tooltip: '从库中移除 ${logo.name}',
                      icon: const Icon(Icons.remove_circle_outline, size: 16),
                      onPressed: () {
                        unawaited(w.removeSavedLogo(logo));
                        update(() {});
                      },
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
          ],
        ),
      ),
    );
    if (mounted && item != null) await w.useSavedLogo(item);
  }

  Future<void> _editParameterFields() async {
    final options = w.style.recipeOptions;
    final initial = options.parameterFields.length == 4
        ? options.parameterFields
        : RecipeOptions.defaultParameterFields;
    final fields = List<PhotoField>.of(initial);
    final selected = await showGlassDialog<List<PhotoField>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('四格拍摄字段'),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('按顺序选择四个不重复字段。每张使用自己的数据；缺失项不补造。'),
                const SizedBox(height: 8),
                for (var i = 0; i < 4; i++)
                  GlassDropdown(
                    key: ValueKey('parameter-slot-$i-${fields[i].name}'),
                    value: fields[i],
                    expand: true,
                    label: '第 ${i + 1} 格',
                    items: [
                      for (final field in PhotoField.values)
                        DropdownMenuItem(
                          value: field,
                          child: Text(field.label),
                        ),
                    ],
                    onChanged: (field) {
                      if (field == null) return;
                      update(() {
                        final previous = fields[i];
                        final other = fields.indexOf(field);
                        fields[i] = field;
                        if (other >= 0 && other != i) fields[other] = previous;
                      });
                    },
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
              onPressed: () =>
                  Navigator.pop(context, List<PhotoField>.of(fields)),
              child: const Text('应用并显示这些字段'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || selected == null || w.busy) return;
    w.setStyle(
      w.style.copyWith(
        fields: {...w.style.fields, ...selected},
        recipeOptions: w.style.recipeOptions.copyWith(
          parameterFields: selected,
        ),
      ),
    );
  }

  Future<void> _editFinishingText(String title, String slot) async {
    final fine = w.style.recipeOptions.finishing;
    final controller = TextEditingController(
      text: switch (slot) {
        'left' => fine.leftText,
        'right' => fine.rightText,
        _ => fine.stripText,
      },
    );
    final result = await showGlassDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: dialogWidth(context, 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                maxLength: 260,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  hintText: '输入文字，或用下方菜单插入每张照片自己的字段',
                ),
              ),
              _tokens(controller, (_) {}),
              const Text('字段缺失会留空，不补造参数；信息条留空时使用已勾选参数。'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('应用'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 280), controller.dispose);
    if (!mounted || result == null || w.busy) return;
    final now = w.style.recipeOptions.finishing;
    w.setStyle(
      w.style.copyWith(
        recipeOptions: w.style.recipeOptions.copyWith(
          finishing: now.copyWith(
            leftText: slot == 'left' ? result : null,
            rightText: slot == 'right' ? result : null,
            stripText: slot == 'strip' ? result : null,
          ),
        ),
      ),
    );
  }

  Future<void> _editSecondaryFields() async {
    final fields = List<PhotoField>.of(
      w.style.recipeOptions.finishing.secondaryFields,
    );
    final selected = await showGlassDialog<List<PhotoField>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('独立底部字段组'),
          content: SizedBox(
            width: dialogWidth(context, 360),
            height: dialogHeight(context, 410),
            child: ListView(
              children: [
                const Text('最多四项，从左到右按选择顺序排列。取消全部可关闭；不会替换顶部参数格。'),
                for (final f in PhotoField.values)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${fields.contains(f) ? '${fields.indexOf(f) + 1}. ' : ''}${f.label}',
                    ),
                    value: fields.contains(f),
                    onChanged: fields.length >= 4 && !fields.contains(f)
                        ? null
                        : (value) => update(() {
                            value == true ? fields.add(f) : fields.remove(f);
                          }),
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
              onPressed: () =>
                  Navigator.pop(context, List<PhotoField>.of(fields)),
              child: const Text('应用并显示字段'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || selected == null || w.busy) return;
    w.setStyle(
      w.style.copyWith(
        fields: {...w.style.fields, ...selected},
        recipeOptions: w.style.recipeOptions.copyWith(
          finishing: w.style.recipeOptions.finishing.copyWith(
            secondaryFields: selected,
          ),
        ),
      ),
    );
  }

  Future<void> _placeLogo() async {
    final image = w.logo, bytes = w.style.logo, photo = w.current;
    if (w.busy || image == null || bytes == null) return;
    final edit = await editLogoLayout(
      context,
      style: photo == null ? w.style : w.editableStyleFor(photo),
      logo: image,
      photo: photo,
      middle: photo == null ? null : w.brandSecondaryFor(photo),
      bottom: photo == null ? null : w.brandThirdFor(photo),
      ordinal: w.selection + 1,
    );
    if (!mounted || edit == null || w.busy || !identical(w.style.logo, bytes)) {
      return;
    }
    w.setStyle(
      w.style.copyWith(
        logoLayout: edit.layout,
        clearLogoLayout: edit.layout == null,
      ),
    );
  }

  Future<void> _nameCurrentLogo() async {
    String label = '';
    final result = await showGlassDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('保存当前标识'),
          content: TextField(
            autofocus: true,
            maxLength: 40,
            onChanged: (v) => update(() => label = v),
            decoration: const InputDecoration(hintText: '个人标识名称'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: label.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, label),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (mounted && result != null) await w.saveCurrentLogo(result);
  }

  List<Widget> _canvasControls(
    DeskColors c,
    PhotoEntry? photo,
    FrameStyle style,
  ) {
    final ratio = style.canvasAspect;
    final g = photo == null
        ? null
        : FrameGeometry.resolve(
            photo.displayed,
            style.copyWith(templateId: w.editableStyleFor(photo).templateId),
            secondaryPhoto: w.brandSecondaryFor(photo)?.displayed,
            thirdPhoto: w.brandThirdFor(photo)?.displayed,
          );
    final inner = g?.composition;
    final lotsOfSpace =
        g != null &&
        inner != null &&
        inner.width * inner.height < .65 * g.size.width * g.size.height;
    return [
      const SizedBox(height: 8),
      GlassDropdown(
        key: ValueKey(ratio),
        value: ratio,
        expand: true,
        label: '画布比例',
        items: [
          for (final choice in CanvasAspect.values)
            DropdownMenuItem(value: choice, child: Text(choice.label)),
        ],
        onChanged: (value) {
          if (value != null) w.setStyle(w.style.copyWith(canvasAspect: value));
        },
      ),
      if (ratio != CanvasAspect.natural) ...[
        const SizedBox(height: 6),
        Text(
          style.template is BrandWatermarkTemplate &&
                  (style.template as BrandWatermarkTemplate).cameraPage
              ? '组合页内部完整等比；额外画布只增加留白。'
              : lotsOfSpace
              ? '当前比例会增加较多留白；原图不裁、不缩放。'
              : '仅补画布，不裁切或缩放照片。',
          style: c.meta(11),
        ),
        if (g != null && !g.supported)
          Text(
            '成片超过尺寸上限，可改用原比例。',
            style: TextStyle(color: c.danger, fontSize: 11),
          ),
        const SizedBox(height: 6),
        _slider(
          c,
          '上方留白',
          style.canvasTop,
          0,
          1,
          '${(style.canvasTop * 100).round()}%',
          (v) => w.setStyle(w.style.copyWith(canvasTop: v)),
        ),
        if (inner != null && g!.size.height - inner.height <= 1)
          Text('当前照片主要补左右；上下设置会用于有垂直留白的照片。', style: c.meta(11)),
      ],
    ];
  }

  Widget _edgeControls(DeskColors c, FrameStyle style) {
    final e = style.edgeAdjust ?? const FrameInsets();
    final choices = <(String, double, FrameInsets Function(double))>[
      ('上边', e.top, (v) => e.copyWith(top: v)),
      ('右边', e.right, (v) => e.copyWith(right: v)),
      ('下边', e.bottom, (v) => e.copyWith(bottom: v)),
      ('左边', e.left, (v) => e.copyWith(left: v)),
    ];
    return Material(
      type: MaterialType.transparency,
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text('四边微调', style: c.label(12, FontWeight.w600)),
        subtitle: Text('按原片短边的比例加减留白', style: c.meta(11)),
        children: [
          for (final (name, value, update) in choices)
            _slider(
              c,
              name,
              value,
              -.30,
              .30,
              '${(value * 100).toStringAsFixed(1)}%',
              (v) => w.setStyle(w.style.copyWith(edgeAdjust: update(v))),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: style.edgeAdjust == null
                  ? null
                  : () => w.setStyle(w.style.copyWith(clearEdgeAdjust: true)),
              child: const Text('恢复模板边距'),
            ),
          ),
        ],
      ),
    );
  }

  Future<int?> _hexColor(String title, int? current) async {
    String value = current == null
        ? ''
        : '#${(current & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    final pattern = RegExp(r'^#?[0-9a-fA-F]{6}$');
    return showGlassDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(title),
          content: TextFormField(
            initialValue: value,
            autofocus: true,
            maxLength: 7,
            decoration: const InputDecoration(
              labelText: 'HEX 色值',
              hintText: '#FCFAF5',
            ),
            onChanged: (v) => update(() => value = v),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: pattern.hasMatch(value.trim())
                  ? () => Navigator.pop(
                      context,
                      0xff000000 |
                          int.parse(
                            value.trim().replaceFirst('#', ''),
                            radix: 16,
                          ),
                    )
                  : null,
              child: const Text('应用'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tokens(TextEditingController field, ValueChanged<String> onEdited) =>
      GlassPopupMenuButton<WatermarkToken>(
        tooltip: '插入逐张字段',
        icon: const Icon(Icons.data_object_rounded, size: 15),
        onSelected: (token) {
          final s = field.selection;
          final i = s.isValid ? s.start : field.text.length;
          final j = s.isValid ? s.end : field.text.length;
          final next = field.text.replaceRange(i, j, token.placeholder);
          if (next.length > 260) return;
          field.value = TextEditingValue(
            text: next,
            selection: TextSelection.collapsed(
              offset: i + token.placeholder.length,
            ),
          );
          onEdited(next);
        },
        itemBuilder: (_) => [
          for (final token in WatermarkToken.values)
            PopupMenuItem(value: token, child: Text(token.label)),
        ],
      );

  List<Widget> _markControls(
    DeskColors c,
    PhotoEntry? photo,
    FrameStyle style,
  ) {
    final mark = style.markLayout;
    void change(MarkLayout x) => w.setStyle(w.style.copyWith(markLayout: x));
    return [
      const SizedBox(height: 5),
      Row(
        children: [
          Expanded(child: Text('自定义图内位置', style: c.meta(12))),
          _switch('自定义图内位置', mark != null, (v) {
            w.setStyle(
              w.style.copyWith(
                markLayout: v
                    ? MarkLayout.fromAnchor(
                        _textStyle.template.kind == FrameKind.stamp
                            ? 'bottomCenter'
                            : w.style.corner,
                      )
                    : null,
                clearMarkLayout: !v,
              ),
            );
          }),
        ],
      ),
      if (mark != null) ...[
        const SizedBox(height: 5),
        Text('拖动成片上的水印；聚焦后用方向键微调。', style: c.meta(11)),
        if (photo != null)
          Row(
            children: [
              Expanded(child: Text('仅本张位置', style: c.meta(12))),
              _switch(
                '仅本张位置',
                photo.markPoint != null,
                w.setCurrentMarkException,
              ),
            ],
          ),
        const SizedBox(height: 5),
        _slider(
          c,
          '字号',
          mark.textScale,
          .5,
          2,
          '${(mark.textScale * 100).round()}%',
          (v) => change(w.style.markLayout!.copyWith(textScale: v)),
        ),
        if (style.templateUsesLogo)
          _slider(
            c,
            'Logo 大小',
            mark.logoScale,
            .5,
            2,
            '${(mark.logoScale * 100).round()}%',
            (v) => change(w.style.markLayout!.copyWith(logoScale: v)),
          ),
        _slider(
          c,
          '安全边距',
          mark.inset,
          .01,
          .12,
          '${(mark.inset * 100).toStringAsFixed(1)}%',
          (v) => change(w.style.markLayout!.copyWith(inset: v)),
        ),
        DeskSegments(
          choices: const [DeskSegment(false, '浅色字'), DeskSegment(true, '深色字')],
          value: mark.darkInk,
          onChanged: (v) =>
              change(w.style.markLayout!.copyWith(darkInk: v, clearInk: true)),
          compact: true,
        ),
        const SizedBox(height: 5),
        GlassDropdown(
          expand: true,
          value:
              const [
                'Helvetica Neue',
                'Georgia',
                'Menlo',
              ].contains(mark.fontFamily)
              ? mark.fontFamily
              : '',
          label: '图内字体',
          items: const [
            DropdownMenuItem(value: '', child: Text('系统字体')),
            DropdownMenuItem(
              value: 'Helvetica Neue',
              child: Text('Helvetica Neue'),
            ),
            DropdownMenuItem(value: 'Georgia', child: Text('Georgia')),
            DropdownMenuItem(value: 'Menlo', child: Text('Menlo')),
          ],
          onChanged: (v) {
            if (v != null) {
              change(
                w.style.markLayout!.copyWith(
                  fontFamily: v,
                  clearFont: v.isEmpty,
                ),
              );
            }
          },
        ),
        Row(
          children: [
            Expanded(child: Text('斜体', style: c.meta(12))),
            _switch(
              '图内文字斜体',
              mark.italic,
              (v) => change(w.style.markLayout!.copyWith(italic: v)),
            ),
          ],
        ),
        TextButton(
          onPressed: () async {
            final color = await _hexColor('自定义水印字色', mark.inkArgb);
            if (!mounted || color == null || w.style.markLayout == null) return;
            change(w.style.markLayout!.copyWith(inkArgb: color));
          },
          child: Text(
            mark.inkArgb == null
                ? '自定义字色…'
                : '#${(mark.inkArgb! & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}',
          ),
        ),
      ],
    ];
  }

  List<Widget> _finishingControls(
    DeskColors c,
    FrameRecipe recipe,
    FrameStyle style,
  ) {
    final finish = style.recipeOptions.finishing;
    void change(RecipeFinishing next) => w.setStyle(
      style.copyWith(
        recipeOptions: style.recipeOptions.copyWith(finishing: next),
      ),
    );
    Widget choice<T>(
      String title,
      T value,
      List<T> values,
      String Function(T) label,
      ValueChanged<T> apply,
    ) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: GlassDropdown(
        key: ValueKey('$title-$value'),
        value: value,
        expand: true,
        label: title,
        items: [
          for (final option in values)
            DropdownMenuItem(value: option, child: Text(label(option))),
        ],
        onChanged: (option) {
          if (option != null) apply(option);
        },
      ),
    );
    Widget toggle(String title, bool value, ValueChanged<bool> apply) => Row(
      children: [
        Expanded(child: Text(title, style: c.meta(12))),
        _switch(title, value, apply),
      ],
    );
    final standard =
        recipe.content == RecipeContent.standard &&
        !recipe.verticalSignature &&
        !recipe.parameterRail;
    final captionRegions = [
      CaptionRegion.template,
      if (recipe.top > .04) CaptionRegion.top,
      if (recipe.bottom > .06) CaptionRegion.bottom,
      if (recipe.side + recipe.leftRail > .18) CaptionRegion.left,
      if (recipe.side + recipe.rail > .18) CaptionRegion.right,
    ];
    final badgeRegions = [
      BadgeRegion.template,
      if (recipe.top > .055) BadgeRegion.top,
      if (recipe.bottom > .075) BadgeRegion.bottom,
      if (recipe.side + recipe.leftRail > .18) BadgeRegion.left,
      if (recipe.side + recipe.rail > .18) BadgeRegion.right,
    ];
    return [
      if (standard &&
          recipe.placement != RecipePlacement.both &&
          style.markLayout == null &&
          captionRegions.length > 1)
        choice(
          '参数／题签区域',
          captionRegions.contains(finish.caption)
              ? finish.caption
              : CaptionRegion.template,
          captionRegions,
          (v) => v.label,
          (v) => change(finish.copyWith(caption: v)),
        ),
      if (standard && recipe.placement == RecipePlacement.both)
        choice<String>(
          '下方题签对齐',
          finish.footerAlign?.name ?? 'template',
          ['template', ...RecipeAnchor.values.map((v) => v.name)],
          (v) => switch (v) {
            'left' => '左对齐',
            'right' => '右对齐',
            'center' => '居中',
            _ => '跟随模板',
          },
          (v) => change(
            finish.copyWith(
              footerAlign: RecipeAnchor.values.firstWhere(
                (a) => a.name == v,
                orElse: () => RecipeAnchor.center,
              ),
              clearFooterAlign: v == 'template',
            ),
          ),
        ),
      if (standard && recipe.placement == RecipePlacement.both) ...[
        toggle(
          '独立调整下题高度',
          finish.footerPosition != null,
          (v) => change(
            finish.copyWith(footerPosition: .5, clearFooterPosition: !v),
          ),
        ),
        if (finish.footerPosition != null)
          _slider(
            c,
            '下题区域内高度',
            finish.footerPosition!,
            0,
            1,
            '${(finish.footerPosition! * 100).round()}%',
            (v) => change(finish.copyWith(footerPosition: v)),
          ),
      ],
      if (standard &&
          (recipe.placement == RecipePlacement.leftSide ||
              recipe.placement == RecipePlacement.side))
        toggle(
          '卡内标题纵排',
          finish.verticalCard,
          (v) => change(finish.copyWith(verticalCard: v)),
        ),
      if (recipe.supportsBadge && style.watermark) ...[
        choice(
          '徽签区域',
          badgeRegions.contains(finish.badgeRegion)
              ? finish.badgeRegion
              : BadgeRegion.template,
          badgeRegions,
          (v) => v.label,
          (v) => change(finish.copyWith(badgeRegion: v)),
        ),
        choice(
          '徽签数量',
          finish.badgeCount,
          [1, 2],
          (v) => '$v 枚',
          (v) => change(finish.copyWith(badgeCount: v)),
        ),
        choice(
          '徽签横向锚点',
          finish.badgeAnchor,
          RecipeAnchor.values,
          (v) => switch (v) {
            RecipeAnchor.left => '靠左',
            RecipeAnchor.center => '居中',
            RecipeAnchor.right => '靠右',
          },
          (v) => change(finish.copyWith(badgeAnchor: v)),
        ),
        _slider(
          c,
          '徽签区域内高度',
          finish.badgePosition,
          0,
          1,
          '${(finish.badgePosition * 100).round()}%',
          (v) => change(finish.copyWith(badgePosition: v)),
        ),
      ],
      if (standard &&
          recipe.layout == RecipeLayout.cells &&
          recipe.placement == RecipePlacement.above)
        OutlinedButton(
          onPressed: w.busy ? null : _editSecondaryFields,
          child: Text('底部字段组 · ${finish.secondaryFields.length} 项'),
        ),
      if (standard && recipe.supportsColumnSwap) ...[
        toggle(
          '左右文字独立配置',
          finish.customSplit,
          (v) => change(finish.copyWith(customSplit: v)),
        ),
        if (finish.customSplit) ...[
          OutlinedButton(
            onPressed: w.busy
                ? null
                : () => _editFinishingText('左组文字／字段', 'left'),
            child: const Text('编辑左组'),
          ),
          OutlinedButton(
            onPressed: w.busy
                ? null
                : () => _editFinishingText('右组文字／字段', 'right'),
            child: const Text('编辑右组'),
          ),
        ],
      ],
      if (standard && recipe.bottom > .09)
        toggle(
          '独立白色信息条',
          finish.footerStrip,
          (v) => change(finish.copyWith(footerStrip: v)),
        ),
      if (standard && recipe.bottom > .09 && finish.footerStrip) ...[
        toggle(
          '信息条紧接照片下缘',
          finish.stripAtPhoto,
          (v) => change(finish.copyWith(stripAtPhoto: v)),
        ),
        choice(
          '信息条文字对齐',
          finish.stripAlign,
          RecipeAnchor.values,
          (v) => switch (v) {
            RecipeAnchor.left => '左对齐',
            RecipeAnchor.center => '居中',
            RecipeAnchor.right => '右对齐',
          },
          (v) => change(finish.copyWith(stripAlign: v)),
        ),
        choice<int>(
          '信息条底色',
          finish.stripPaper,
          {
            0xfff5f5f3,
            0xffffffff,
            0xff191919,
            0xffe5dfd4,
            finish.stripPaper,
          }.toList(),
          (v) =>
              '#${v.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}',
          (v) => change(finish.copyWith(stripPaper: v)),
        ),
        choice<int>(
          '信息条字色',
          finish.stripInk,
          {0xff17181b, 0xffffffff, 0xff8b251d, finish.stripInk}.toList(),
          (v) =>
              '#${v.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}',
          (v) => change(finish.copyWith(stripInk: v)),
        ),
        OutlinedButton(
          onPressed: w.busy
              ? null
              : () => _editFinishingText('信息条文字／字段', 'strip'),
          child: const Text('编辑独立信息条文字'),
        ),
      ],
      if (recipe.swatchShape != null)
        toggle(
          '方色样小圆角',
          finish.roundedSwatches,
          (v) => change(finish.copyWith(roundedSwatches: v)),
        ),
      if (recipe.calendar ||
          recipe.content == RecipeContent.year ||
          recipe.content == RecipeContent.month)
        choice(
          '日期文字语言',
          finish.dateLanguage,
          DateLanguage.values,
          (v) => v.label,
          (v) => change(finish.copyWith(dateLanguage: v)),
        ),
      if (recipe.content == RecipeContent.year ||
          recipe.content == RecipeContent.month)
        choice(
          '日期题字主次',
          finish.annualDisplay,
          AnnualDisplay.values,
          (v) => v.label,
          (v) => change(finish.copyWith(annualDisplay: v)),
        ),
      if (recipe.content == RecipeContent.year ||
          recipe.content == RecipeContent.month)
        _slider(
          c,
          '日期题字高度',
          finish.annualY,
          .12,
          .78,
          '${(finish.annualY * 100).round()}%',
          (v) => change(finish.copyWith(annualY: v)),
        ),
      if (recipe.calendar) ...[
        choice(
          '月历字色',
          finish.calendarInk,
          CalendarInk.values,
          (v) => v.label,
          (v) => change(finish.copyWith(calendarInk: v)),
        ),
        toggle(
          '英文／中文月份名',
          finish.calendarMonthName,
          (v) => change(finish.copyWith(calendarMonthName: v)),
        ),
        toggle(
          '月历背景板',
          finish.calendarBackdrop,
          (v) => change(finish.copyWith(calendarBackdrop: v)),
        ),
        if (finish.calendarBackdrop)
          _slider(
            c,
            '月历底板透明度',
            finish.calendarPlateOpacity,
            0,
            1,
            '${(finish.calendarPlateOpacity * 100).round()}%',
            (v) => change(finish.copyWith(calendarPlateOpacity: v)),
          ),
      ],
      if (recipe.verticalSignature)
        choice<String>(
          '纵排签位置',
          finish.verticalAnchor?.name ?? 'template',
          ['template', ...RecipeAnchor.values.map((v) => v.name)],
          (v) => switch (v) {
            'left' => '靠左',
            'right' => '靠右',
            'center' => '居中',
            _ => '模板默认',
          },
          (v) => change(
            finish.copyWith(
              verticalAnchor: RecipeAnchor.values.firstWhere(
                (a) => a.name == v,
                orElse: () => RecipeAnchor.center,
              ),
              clearVerticalAnchor: v == 'template',
            ),
          ),
        ),
    ];
  }

  List<Widget> _brandControls(
    DeskColors c,
    PhotoEntry? photo,
    FrameStyle style,
    FrameStyle effective,
  ) {
    final fixedLogo = BrandCatalog.logoById(style.brandLogoId);
    final mode = style.brandLogoId == 'none'
        ? 'none'
        : fixedLogo != null
        ? 'fixed'
        : style.autoBrandLogo
        ? 'auto'
        : 'template';
    final available = BrandCatalog.brands.where((brand) {
      return brand.logoIds.any((id) => BrandCatalog.logoById(id) != null);
    }).toList();
    final detected = BrandCatalog.detectBrand(
      photo?.displayed.fields[PhotoField.make],
      photo?.displayed.fields[PhotoField.camera],
    );
    final templateBrand = BrandCatalog.brandById(effective.template.brandId);
    final preferredBrand =
        BrandCatalog.brandById(fixedLogo?.brandId) ?? detected ?? templateBrand;
    final selectedBrand =
        available.where((brand) {
          return brand.id == preferredBrand?.id;
        }).firstOrNull ??
        available.firstOrNull;
    final variants = BrandCatalog.logos.where((logo) {
      return logo.brandId == selectedBrand?.id;
    }).toList();
    final selectedLogo =
        variants.where((logo) {
          return logo.id == fixedLogo?.id;
        }).firstOrNull ??
        variants.firstOrNull;
    void chooseBrand(String id) {
      final logo = BrandCatalog.logos
          .where((logo) => logo.brandId == id)
          .firstOrNull;
      if (logo != null) {
        w.setStyle(style.copyWith(brandLogoId: logo.id, autoBrandLogo: false));
      }
    }

    final note = switch (mode) {
      'none' =>
        effective.template is BrandWatermarkTemplate &&
                (effective.template as BrandWatermarkTemplate).layout ==
                    BrandWatermarkLayout.dualBrandBar
            ? '仅隐藏首标识；第二标识仍由下方单独控制。'
            : '不显示内置品牌标识；自定义 PNG 不受影响。',
      'fixed' => '整组固定标识；每张照片仍使用自己的拍摄参数。',
      'template' =>
        templateBrand == null
            ? '当前模板未指定品牌，不自动猜测品牌。'
            : '跟随当前模板：${templateBrand.name}。',
      _ =>
        photo == null
            ? '导入后按每张照片识别；无匹配时跟随模板。'
            : detected == null
            ? '当前照片未识别到品牌，回退到模板默认标识。'
            : '当前识别：${detected.name}；批量逐张识别。',
    };
    return [
      GlassDropdown(
        key: ValueKey('brand-logo-mode-$mode'),
        value: mode,
        expand: true,
        label: '品牌标识',
        items: [
          const DropdownMenuItem(value: 'auto', child: Text('按照片品牌自动识别')),
          const DropdownMenuItem(value: 'template', child: Text('跟随模板默认标识')),
          if (available.isNotEmpty)
            const DropdownMenuItem(value: 'fixed', child: Text('手动指定品牌标识')),
          const DropdownMenuItem(value: 'none', child: Text('隐藏品牌标识')),
        ],
        onChanged: w.busy
            ? null
            : (value) {
                switch (value) {
                  case 'auto':
                    w.setStyle(
                      style.copyWith(clearBrandLogo: true, autoBrandLogo: true),
                    );
                  case 'template':
                    w.setStyle(
                      style.copyWith(
                        clearBrandLogo: true,
                        autoBrandLogo: false,
                      ),
                    );
                  case 'fixed':
                    if (selectedBrand != null) chooseBrand(selectedBrand.id);
                  case 'none':
                    w.setStyle(
                      style.copyWith(brandLogoId: 'none', autoBrandLogo: false),
                    );
                }
              },
      ),
      if (mode == 'fixed' && selectedBrand != null && selectedLogo != null) ...[
        const SizedBox(height: 6),
        GlassDropdown<String>(
          key: ValueKey('brand-logo-family-${selectedBrand.id}'),
          value: selectedBrand.id,
          expand: true,
          menuMaxHeight: 360,
          label: '相机／影像品牌',
          items: [
            for (final brand in available)
              DropdownMenuItem(
                value: brand.id,
                child: Text(brand.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: w.busy
              ? null
              : (value) {
                  if (value != null) chooseBrand(value);
                },
        ),
        const SizedBox(height: 6),
        GlassDropdown<String>(
          key: ValueKey('brand-logo-variant-${selectedLogo.id}'),
          value: selectedLogo.id,
          expand: true,
          menuMaxHeight: 320,
          label: '标识款式',
          items: [
            for (final logo in variants)
              DropdownMenuItem(
                value: logo.id,
                child: Text(logo.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: w.busy
              ? null
              : (value) {
                  if (value != null) {
                    w.setStyle(
                      style.copyWith(brandLogoId: value, autoBrandLogo: false),
                    );
                  }
                },
        ),
      ],
      const SizedBox(height: 5),
      Text(note, style: c.meta(11)),
      if (effective.template case final BrandWatermarkTemplate dual
          when dual.layout == BrandWatermarkLayout.dualBrandBar) ...[
        const SizedBox(height: 8),
        Text('双标底栏：上方控制首标识；文字栏分别编辑设备主名与后缀。', style: c.meta(11)),
        Text('跟随模板时按原版实测隐藏首标识；选手动大疆可恢复封面的DJI组合。', style: c.meta(11)),
        const SizedBox(height: 6),
        GlassDropdown<String>(
          key: ValueKey('secondary-brand-logo-${style.secondaryBrandLogoId}'),
          value: style.secondaryBrandLogoId ?? 'template',
          expand: true,
          menuMaxHeight: 320,
          label: '第二品牌标识',
          items: [
            const DropdownMenuItem(value: 'template', child: Text('跟随模板：哈苏')),
            const DropdownMenuItem(value: 'none', child: Text('隐藏第二标识')),
            for (final asset in BrandCatalog.logos)
              DropdownMenuItem(
                value: asset.id,
                child: Text(
                  '${BrandCatalog.brandById(asset.brandId)?.name} · ${asset.name}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: w.busy
              ? null
              : (v) {
                  if (v == null) return;
                  w.setStyle(
                    style.copyWith(
                      secondaryBrandLogoId: v == 'template' ? null : v,
                      clearSecondaryBrandLogo: v == 'template',
                    ),
                  );
                },
        ),
      ],
      if (style.logo != null)
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text('已导入自定义 PNG：优先于内置品牌标识。', style: c.meta(11)),
        ),
      const SizedBox(height: 8),
    ];
  }

  Widget _xpanControls(DeskColors c, PhotoEntry? primary) {
    final middle = primary == null ? null : w.brandSecondaryFor(primary);
    final bottom = primary == null ? null : w.brandThirdFor(primary);
    Widget pick(bool isBottom) {
      final selected = isBottom ? bottom : middle;
      final other = isBottom ? middle : bottom;
      final role = isBottom ? '底段照片' : '中段照片';
      return GlassDropdown<PhotoEntry?>(
        key: ValueKey(
          'xpan-${isBottom ? 'bottom' : 'middle'}-${primary?.source.path}-${selected?.source.path}',
        ),
        value: selected,
        expand: true,
        label: role,
        hint: const Text('选择已导入照片', overflow: TextOverflow.ellipsis),
        items: [
          const DropdownMenuItem(value: null, child: Text('未选择')),
          for (final entry in w.photos)
            if (entry != primary && entry != other)
              DropdownMenuItem(
                value: entry,
                child: Text(
                  entry.source.filename,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
        ],
        onChanged: w.busy || primary == null
            ? null
            : isBottom
            ? w.setBrandThird
            : w.setBrandSecondary,
      );
    }

    return _section(
      c,
      'Xpan 三张照片',
      children: [
        Text('顶段：${primary?.source.filename ?? '当前照片'}', style: c.meta(11)),
        const SizedBox(height: 6),
        pick(false),
        const SizedBox(height: 6),
        pick(true),
        TextButton.icon(
          onPressed: w.busy || middle == null || bottom == null
              ? null
              : w.swapXpanCompanions,
          icon: const Icon(Icons.swap_vert),
          label: const Text('交换中段与底段'),
        ),
        Text('选择三张不同照片；选图仅在当前批次有效。宽高比不同的原片完整保留。', style: c.meta(11)),
      ],
    );
  }

  List<Widget> _personalBrandControls(
    DeskColors c,
    FrameStyle style,
    FrameStyle effective,
  ) {
    final options = style.personalBrand;
    final template = effective.template as BrandWatermarkTemplate;
    final radius = options.cornerRadius ?? template.cornerRadius;
    final shadow = style.paperShadow
        ? (options.shadow ??
              (template.shadow ? template.defaultShadowScale : 0.0))
        : 0.0;
    void change(PersonalBrandOptions value) =>
        w.setStyle(w.style.copyWith(personalBrand: value));
    return [
      Text('身份图与相机品牌分开设置；只使用你主动导入的 PNG。', style: c.meta(11)),
      const SizedBox(height: 6),
      Row(
        children: [
          Expanded(
            child: DeskButton(
              options.avatar == null ? '导入头像／身份图' : '替换身份图',
              icon: Icons.account_circle_outlined,
              height: 28,
              onTap: w.busy ? null : w.pickAvatar,
            ),
          ),
          if (options.avatar != null)
            IconButton(
              tooltip: '移除身份图',
              icon: const Icon(Icons.close, size: 16),
              onPressed: w.busy ? null : w.clearAvatar,
            ),
        ],
      ),
      if (options.avatar != null)
        Row(
          children: [
            Expanded(child: Text('显示身份图', style: c.meta(12))),
            _switch(
              '显示身份图',
              options.showAvatar,
              (v) => change(options.copyWith(showAvatar: v)),
            ),
          ],
        ),
      _slider(
        c,
        '身份水印透明度',
        options.identityOpacity,
        0,
        1,
        '${(options.identityOpacity * 100).round()}%',
        (v) => change(options.copyWith(identityOpacity: v)),
      ),
      if (style.border) ...[
        _slider(
          c,
          '照片圆角',
          radius,
          0,
          .15,
          '${(radius * 100).toStringAsFixed(1)}%',
          (v) => change(options.copyWith(cornerRadius: v)),
        ),
        _slider(
          c,
          '照片阴影',
          shadow,
          0,
          .1,
          '${(shadow * 100).toStringAsFixed(1)}%',
          (v) => w.setStyle(
            w.style.copyWith(
              personalBrand: options.copyWith(shadow: v),
              paperShadow: v > 0,
            ),
          ),
        ),
      ],
      Text('身份图会随模板保存；未导入时不添加示例人物头像。', style: c.meta(11)),
      const SizedBox(height: 8),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final photo = w.current;
    final style = w.style;
    final effective = photo == null ? style : w.editableStyleFor(photo);
    final recipe = FrameRecipe.byId(effective.templateId);
    final branded = effective.template is BrandWatermarkTemplate
        ? effective.template as BrandWatermarkTemplate
        : null;
    final fixedCameraPage = branded?.cameraPage == true;
    final editorialPage = branded?.editorialPage == true;
    final leicaEditorial = branded?.leicaEditorial == true;
    final triptych = branded?.requiresThirdPhoto == true;
    final hasselbladInset =
        branded?.layout == BrandWatermarkLayout.hasselbladInsetMark;
    final leafPaper =
        branded?.layout == BrandWatermarkLayout.hasselbladLeafPaper;
    final autumnBar = branded?.layout == BrandWatermarkLayout.sonyMidAutumnBar;
    final fields = photo?.displayed.fields ?? {};
    return Container(
      width: widget.width,
      decoration: BoxDecoration(
        color: c.window,
        border: Border(left: BorderSide(color: c.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 13, 13, 9),
            child: Row(
              children: [
                Expanded(
                  child: Text('样式', style: c.label(14, FontWeight.w600)),
                ),
                Text('整组', style: c.meta()),
              ],
            ),
          ),
          Expanded(
            child: Scrollbar(
              controller: _scroll,
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  if (_on('模板'))                   _section(
                    c,
                    '当前模板',
                    trailing: Text(
                      effective.template.category,
                      style: c.meta(),
                    ),
                    children: [
                      if (photo != null)
                        Row(
                          children: [
                            Expanded(child: Text('仅本张模板', style: c.meta(12))),
                            _switch(
                              '仅本张模板',
                              photo.templateOverride != null,
                              w.setCurrentTemplateException,
                            ),
                          ],
                        ),
                      Semantics(
                        label: '当前模板',
                        child: GlassDropdown(
                          key: ValueKey(effective.templateId),
                          value: effective.templateId,
                          expand: true,
                          items: FrameTemplate.all
                              .map(
                                (t) => DropdownMenuItem(
                                  value: t.id,
                                  child: Text(
                                    t.label,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => v == null ? null : w.useTemplate(v),
                        ),
                      ),
                      if (recipe?.calendar == true) ...[
                        const SizedBox(height: 6),
                        Text('月历按本张拍摄日期绘制，缺少有效日期时不显示。', style: c.meta(11)),
                        const SizedBox(height: 4),
                        DeskSegments<CalendarWeekStart>(
                          compact: true,
                          value: style.calendarWeekStart,
                          choices: [
                            for (final day in CalendarWeekStart.values)
                              DeskSegment(day, '${day.label}开头'),
                          ],
                          onChanged: (value) => w.setStyle(
                            style.copyWith(calendarWeekStart: value),
                          ),
                        ),
                      ],
                      if (recipe?.content == RecipeContent.year ||
                          recipe?.content == RecipeContent.month)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            '题字来自本张拍摄日期；缺少有效日期时不会显示年份或月份。',
                            style: c.meta(11),
                          ),
                        ),
                      if (recipe?.content == RecipeContent.longNote)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            '署名用作标题，副标题支持多行说明；超出卡片空间会省略。',
                            style: c.meta(11),
                          ),
                        ),
                      if (recipe?.verticalSignature == true)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text('填写署名后，文字从上到下纵排。', style: c.meta(11)),
                        ),
                      if (recipe?.supportsTypography == true &&
                          style.markLayout == null) ...[
                        const SizedBox(height: 7),
                        if (recipe?.supportsColumnSwap != true)
                          GlassDropdown(
                            key: ValueKey(
                              'caption-align-${style.recipeOptions.align?.name ?? 'template'}',
                            ),
                            value:
                                style.recipeOptions.align?.name ?? 'template',
                            expand: true,
                            label: '题签对齐',
                            items: const [
                              DropdownMenuItem(
                                value: 'template',
                                child: Text('跟随模板'),
                              ),
                              DropdownMenuItem(
                                value: 'left',
                                child: Text('左对齐'),
                              ),
                              DropdownMenuItem(
                                value: 'center',
                                child: Text('居中'),
                              ),
                              DropdownMenuItem(
                                value: 'right',
                                child: Text('右对齐'),
                              ),
                            ],
                            onChanged: (value) {
                              if (value == null) return;
                              RecipeAnchor? anchor;
                              for (final item in RecipeAnchor.values) {
                                if (item.name == value) anchor = item;
                              }
                              w.setStyle(
                                style.copyWith(
                                  recipeOptions: style.recipeOptions.copyWith(
                                    align: anchor,
                                    clearAlign: value == 'template',
                                  ),
                                ),
                              );
                            },
                          ),
                        _slider(
                          c,
                          '题签字号',
                          style.recipeOptions.textScale,
                          .65,
                          1.5,
                          '${(style.recipeOptions.textScale * 100).round()}%',
                          (value) => w.setStyle(
                            style.copyWith(
                              recipeOptions: style.recipeOptions.copyWith(
                                textScale: value,
                              ),
                            ),
                          ),
                        ),
                        if (recipe?.supportsColumnSwap == true)
                          Row(
                            children: [
                              Expanded(
                                child: Text('交换双列文字', style: c.meta(12)),
                              ),
                              _switch(
                                '交换双列文字',
                                style.recipeOptions.reverseColumns,
                                (value) => w.setStyle(
                                  style.copyWith(
                                    recipeOptions: style.recipeOptions.copyWith(
                                      reverseColumns: value,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                      if (recipe?.layout == RecipeLayout.cells &&
                          style.markLayout == null) ...[
                        const SizedBox(height: 6),
                        GlassDropdown(
                          key: ValueKey(style.recipeOptions.gridMode),
                          value: style.recipeOptions.gridMode,
                          expand: true,
                          label: '参数排布',
                          items: [
                            for (final mode in ParameterGridMode.values)
                              DropdownMenuItem(
                                value: mode,
                                child: Text(mode.label),
                              ),
                          ],
                          onChanged: (mode) {
                            if (mode != null) {
                              w.setStyle(
                                style.copyWith(
                                  recipeOptions: style.recipeOptions.copyWith(
                                    gridMode: mode,
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                        TextButton.icon(
                          onPressed: w.busy ? null : _editParameterFields,
                          icon: const Icon(
                            Icons.view_module_outlined,
                            size: 15,
                          ),
                          label: const Text('选择四格字段…'),
                        ),
                        Row(
                          children: [
                            Expanded(child: Text('显示字段标签', style: c.meta(12))),
                            _switch(
                              '显示字段标签',
                              style.recipeOptions.parameterLabels,
                              (enabled) => w.setStyle(
                                style.copyWith(
                                  recipeOptions: style.recipeOptions.copyWith(
                                    parameterLabels: enabled,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (recipe?.supportsMirror == true)
                        Row(
                          children: [
                            Expanded(child: Text('左右版式镜像', style: c.meta(12))),
                            _switch(
                              '左右版式镜像',
                              style.recipeOptions.mirror,
                              (enabled) => w.setStyle(
                                style.copyWith(
                                  recipeOptions: style.recipeOptions.copyWith(
                                    mirror: enabled,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      if (recipe?.supportsBadge == true && style.watermark)
                        GlassDropdown(
                          key: ValueKey(style.recipeOptions.badge),
                          value: style.recipeOptions.badge,
                          expand: true,
                          label: '通用徽签',
                          items: [
                            for (final badge in RecipeBadge.values)
                              DropdownMenuItem(
                                value: badge,
                                child: Text(badge.label),
                              ),
                          ],
                          onChanged: (badge) {
                            if (badge != null) {
                              w.setStyle(
                                style.copyWith(
                                  recipeOptions: style.recipeOptions.copyWith(
                                    badge: badge,
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                      if (recipe != null)
                        ..._finishingControls(c, recipe, style),
                      if (recipe != null && !style.recipeOptions.isDefault)
                        TextButton(
                          onPressed: () => w.setStyle(
                            style.copyWith(
                              recipeOptions: const RecipeOptions(),
                            ),
                          ),
                          child: const Text('重置同族选项'),
                        ),
                      if (w.presets.isNotEmpty) ...[
                        const SizedBox(height: 7),
                        GlassPopupMenuButton<SavedStyle>(
                          tooltip: '我的模板',
                          onSelected: w.applyPreset,
                          itemBuilder: (_) => [
                            for (final item in w.presets)
                              PopupMenuItem(
                                value: item,
                                child: Text(item.name),
                              ),
                          ],
                          child: Row(
                            children: [
                              Icon(
                                Icons.bookmarks_outlined,
                                size: 14,
                                color: c.accent,
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  '我的模板 · ${w.presets.length}',
                                  style: c.label(12),
                                ),
                              ),
                              Icon(
                                Icons.expand_more,
                                size: 14,
                                color: c.secondary,
                              ),
                            ],
                          ),
                        ),
                      ],
                      TextButton.icon(
                        onPressed:
                            widget.onPresetLibrary ??
                            () => showPresetLibrary(context, w),
                        icon: const Icon(Icons.folder_copy_outlined, size: 15),
                        label: const Text('管理／交换模板'),
                      ),
                    ],
                  ),
                  if (_on('细节'))                   _section(
                    c,
                    '边框',
                    trailing: _switch(
                      '边框',
                      style.border,
                      (v) => w.setStyle(style.copyWith(border: v)),
                    ),
                    children: [
                      if (style.border) ...[
                        if (fixedCameraPage || editorialPage || triptych)
                          Text(
                            editorialPage || triptych
                                ? '展页保持固定构图，照片完整放入预留区域；可另外调整画布比例。'
                                : '组合页保持机背与照片的固定比例；可用画布比例增加外部留白。',
                            style: c.meta(11),
                          )
                        else ...[
                          _slider(
                            c,
                            '边框比例',
                            style.borderScale,
                            .5,
                            2,
                            '${style.borderScale.toStringAsFixed(2)}×',
                            (v) => w.setStyle(style.copyWith(borderScale: v)),
                          ),
                          _edgeControls(c, style),
                        ],
                        if (recipe != null)
                          Row(
                            children: [
                              Expanded(
                                child: Text('照片外细描边', style: c.meta(12)),
                              ),
                              _switch(
                                '照片外细描边',
                                style.recipeOptions.outline,
                                (value) => w.setStyle(
                                  style.copyWith(
                                    recipeOptions: style.recipeOptions.copyWith(
                                      outline: value,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),

                        if (triptych ||
                            recipe?.surface == RecipeSurface.softPaper ||
                            branded?.layout ==
                                BrandWatermarkLayout.hasselbladParameterRail)
                          Row(
                            children: [
                              Expanded(child: Text('柔和阴影', style: c.meta(12))),
                              _switch(
                                '柔和阴影',
                                style.paperShadow,
                                (enabled) => w.setStyle(
                                  style.copyWith(paperShadow: enabled),
                                ),
                              ),
                            ],
                          ),
                        if (recipe?.swatchShape != null)
                          GlassDropdown(
                            key: ValueKey(
                              'swatch-${style.swatchShape?.name ?? 'template'}',
                            ),
                            value: style.swatchShape?.name ?? 'template',
                            expand: true,
                            label: '取色色样',
                            items: [
                              const DropdownMenuItem(
                                value: 'template',
                                child: Text('跟随模板'),
                              ),
                              for (final shape in SwatchShape.values)
                                DropdownMenuItem(
                                  value: shape.name,
                                  child: Text(shape.label),
                                ),
                            ],
                            onChanged: (selected) {
                              if (selected == null) return;
                              w.setStyle(
                                style.copyWith(
                                  swatchShape: SwatchShape.parse(selected),
                                  clearSwatchShape: selected == 'template',
                                ),
                              );
                            },
                          ),
                      ],
                      if (style.border ||
                          style.canvasAspect != CanvasAspect.natural)
                        Row(
                          children: [
                            Expanded(child: Text('底色', style: c.meta(12))),
                            _swatch(
                              c,
                              '模板原色',
                              null,
                              const Color(0xfffaf9f4),
                              style.solid,
                            ),
                            IconButton(
                              tooltip: '自定义边框色',
                              constraints: const BoxConstraints.tightFor(
                                width: 28,
                                height: 27,
                              ),
                              padding: EdgeInsets.zero,
                              icon: const Icon(
                                Icons.palette_outlined,
                                size: 16,
                              ),
                              onPressed: () async {
                                final value = await _hexColor(
                                  '自定义边框色',
                                  w.style.solid,
                                );
                                if (mounted && value != null) {
                                  w.setStyle(w.style.copyWith(solid: value));
                                }
                              },
                            ),
                            _swatch(
                              c,
                              '暖纸色',
                              0xffefe4d2,
                              const Color(0xffefe4d2),
                              style.solid,
                            ),
                            _swatch(
                              c,
                              '墨黑色',
                              0xff222522,
                              const Color(0xff222522),
                              style.solid,
                            ),
                          ],
                        ),
                      ..._canvasControls(c, photo, style),
                    ],
                  ),
                  if (triptych && style.border) _xpanControls(c, photo),
                  if (!triptych &&
                      branded?.requiresSecondPhoto == true &&
                      style.border && _on('细节'))
                    _section(
                      c,
                      '第二张照片',
                      children: [
                        GlassDropdown(
                          key: ValueKey(
                            'brand-secondary-${photo == null ? 'none' : w.brandSecondaryFor(photo)?.source.path}',
                          ),
                          value: photo == null
                              ? null
                              : w.brandSecondaryFor(photo),
                          expand: true,
                          label: '下半幅照片',
                          hint: const Text(
                            '请选择另一张已导入照片',
                            overflow: TextOverflow.ellipsis,
                          ),
                          items: [
                            const DropdownMenuItem<PhotoEntry>(
                              value: null,
                              child: Text('未选择'),
                            ),
                            for (final entry in w.photos)
                              if (entry != photo)
                                DropdownMenuItem(
                                  value: entry,
                                  child: Text(
                                    entry.source.filename,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                          ],
                          onChanged: w.busy ? null : w.setBrandSecondary,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '两张照片完整拼接；不会自动复制当前照片。此选择仅用于当前批次。',
                          style: c.meta(11),
                        ),
                      ],
                    ),
                  if (_on('文字'))                   _section(
                    c,
                    '水印',
                    trailing: _switch(
                      '水印',
                      style.watermark,
                      (v) => w.setStyle(style.copyWith(watermark: v)),
                    ),
                    children: [
                      if (style.watermark) ...[
                        if (effective.template is BrandWatermarkTemplate &&
                            (effective.template as BrandWatermarkTemplate)
                                .personal)
                          ..._personalBrandControls(c, style, effective),
                        ..._brandControls(c, photo, style, effective),
                        if (hasselbladInset && style.markLayout == null) ...[
                          Row(
                            children: [
                              Expanded(
                                child: Text('图内曝光参数', style: c.meta(12)),
                              ),
                              _switch(
                                '图内曝光参数',
                                style.insetExposure,
                                (enabled) => w.setStyle(
                                  w.style.copyWith(insetExposure: enabled),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            style.insetExposure
                                ? '字标上移，显示已启用的真实曝光字段（100-1）。'
                                : '仅保留图内品牌字标（102-1）。',
                            style: c.meta(11),
                          ),
                        ],
                        if (autumnBar &&
                            style.border &&
                            style.markLayout == null) ...[
                          GlassDropdown<FestiveIcon>(
                            key: ValueKey(
                              'festive-icon-${style.festiveIcon.name}',
                            ),
                            expand: true,
                            value: style.festiveIcon,
                            label: '中秋装饰',
                            items: [
                              for (final icon in FestiveIcon.values)
                                DropdownMenuItem(
                                  value: icon,
                                  child: Text(icon.label),
                                ),
                            ],
                            onChanged: w.busy
                                ? null
                                : (icon) {
                                    if (icon != null) {
                                      w.setStyle(
                                        w.style.copyWith(festiveIcon: icon),
                                      );
                                    }
                                  },
                          ),
                          Text('只改变底栏图标，不更改照片。', style: c.meta(11)),
                          const SizedBox(height: 8),
                        ],
                        if (photo != null)
                          Row(
                            children: [
                              Expanded(child: Text('仅本张文字', style: c.meta(12))),
                              _switch(
                                '仅本张文字',
                                photo.markText != null,
                                w.setCurrentTextException,
                              ),
                            ],
                          ),
                        TextField(
                          controller: _signature,
                          maxLength: 260,
                          style: c.label(12),
                          decoration: InputDecoration(
                            hintText:
                                effective.template is BrandWatermarkTemplate &&
                                    (effective.template
                                                as BrandWatermarkTemplate)
                                            .layout ==
                                        BrandWatermarkLayout.dualBrandBar
                                ? '设备主名（默认 MAVIC3）'
                                : leicaEditorial
                                ? '展页标题（默认：致敬照片背后的你）'
                                : triptych
                                ? '标题（默认：Shot on + 机型）'
                                : leafPaper
                                ? '龙舟题录（默认：半盏雄黄　一生安康）'
                                : '添加个人署名',
                            counterText: '',
                            suffixIcon: _tokens(
                              _signature,
                              (v) => w.setWatermarkText(signature: v),
                            ),
                          ),
                          onChanged: (v) => w.setWatermarkText(signature: v),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _subtitle,
                          minLines: 1,
                          maxLines: recipe?.content == RecipeContent.longNote
                              ? 5
                              : 2,
                          maxLength: 260,
                          style: c.label(12),
                          decoration: InputDecoration(
                            hintText:
                                effective.template is BrandWatermarkTemplate &&
                                    (effective.template
                                                as BrandWatermarkTemplate)
                                            .layout ==
                                        BrandWatermarkLayout.dualBrandBar
                                ? '设备后缀（默认 PRO）'
                                : leicaEditorial
                                ? '署名（与实际机型同列）'
                                : triptych
                                ? '副标题（默认：Xpan 65:24）'
                                : autumnBar
                                ? '底栏文字（默认：相片曝光参数）'
                                : '副标题／字幕（可选）',
                            counterText: '',
                            suffixIcon: _tokens(
                              _subtitle,
                              (v) => w.setWatermarkText(subtitle: v),
                            ),
                          ),
                          onChanged: (v) => w.setWatermarkText(subtitle: v),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            DeskButton(
                              style.logo == null ? '导入 PNG 标识' : '替换标识',
                              icon: Icons.add_photo_alternate_outlined,
                              onTap: w.pickLogo,
                              height: 28,
                            ),
                            if (style.logo != null) ...[
                              const SizedBox(width: 5),
                              Expanded(
                                child: Tooltip(
                                  message: '移除标识',
                                  child: IconButton(
                                    constraints: const BoxConstraints.tightFor(
                                      width: 28,
                                      height: 28,
                                    ),
                                    padding: EdgeInsets.zero,
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 15,
                                    ),
                                    onPressed: w.clearLogo,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        Wrap(
                          spacing: 3,
                          children: [
                            if (style.logo != null)
                              TextButton(
                                onPressed: w.busy ? null : _placeLogo,
                                child: Text(
                                  style.logoLayout == null ? '标识位置…' : '独立标识…',
                                ),
                              ),
                            TextButton(
                              onPressed: _logoLibrary,
                              child: const Text('我的标识'),
                            ),
                            if (style.logo != null)
                              TextButton(
                                onPressed: _nameCurrentLogo,
                                child: const Text('存入标识库'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        _slider(
                          c,
                          '不透明度',
                          style.opacity,
                          .2,
                          1,
                          '${(style.opacity * 100).round()}%',
                          (val) => w.setStyle(style.copyWith(opacity: val)),
                        ),
                        if (style.markLayout == null &&
                            (!style.border ||
                                const {
                                  FrameKind.thin,
                                  FrameKind.corner,
                                  FrameKind.film,
                                  FrameKind.gallery,
                                }.contains(style.template.kind)))
                          GlassDropdown(
                            value: style.corner,
                            key: ValueKey(style.corner),
                            expand: true,
                            label: '图内位置',
                            items: const [
                              DropdownMenuItem(
                                value: 'topLeft',
                                child: Text('左上'),
                              ),
                              DropdownMenuItem(
                                value: 'topRight',
                                child: Text('右上'),
                              ),
                              DropdownMenuItem(
                                value: 'bottomLeft',
                                child: Text('左下'),
                              ),
                              DropdownMenuItem(
                                value: 'bottomRight',
                                child: Text('右下'),
                              ),
                              DropdownMenuItem(
                                value: 'bottomCenter',
                                child: Text('底部居中'),
                              ),
                            ],
                            onChanged: (v) => v == null
                                ? null
                                : w.setStyle(style.copyWith(corner: v)),
                          ),
                        ..._markControls(c, photo, style),
                        TextButton.icon(
                          onPressed: w.busy
                              ? null
                              : () async {
                                  final current = w.current;
                                  final result = await editWatermarkLayers(
                                    context,
                                    w.style.textLayers,
                                    preview: current,
                                    middle: current == null
                                        ? null
                                        : w.brandSecondaryFor(current),
                                    bottom: current == null
                                        ? null
                                        : w.brandThirdFor(current),
                                    previewStyle: current == null
                                        ? null
                                        : w.editableStyleFor(current),
                                    ordinal: w.selection + 1,
                                    logo: w.logo,
                                  );
                                  if (mounted && result != null) {
                                    w.setStyle(
                                      w.style.copyWith(textLayers: result),
                                    );
                                  }
                                },
                          icon: const Icon(Icons.layers_outlined, size: 16),
                          label: Text('附加文字层 · ${style.textLayers.length}'),
                        ),
                      ],
                    ],
                  ),
                  if (_on('参数'))                   _section(
                    c,
                    '当前照片的参数',
                    children: [
                      if (photo == null)
                        Text('导入照片后读取 EXIF', style: c.meta())
                      else ...[
                        Text(
                          '旧模板仅显示各自支持的字段；可把更多字段插入署名或副标题。',
                          style: c.meta(11),
                        ),
                        for (final f in PhotoField.values)
                          _field(c, photo, f, fields[f] ?? '', style),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.subtle)),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 7, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.layers_outlined, size: 14, color: c.accent),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          '样式同步，参数逐张读取',
                          style: c.meta(),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  DeskButton(
                    '存为我的模板',
                    icon: Icons.star_border_rounded,
                    onTap: _save,
                    height: 28,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(
    DeskColors c,
    String title, {
    Widget? trailing,
    required List<Widget> children,
  }) => Container(
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: c.subtle)),
    ),
    padding: const EdgeInsets.only(top: 9, bottom: 9),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(title, style: c.label(12, FontWeight.w600))),
            ?trailing,
          ],
        ),
        if (children.isNotEmpty) const SizedBox(height: 6),
        ...children,
      ],
    ),
  );

  Widget _switch(String title, bool value, ValueChanged<bool> fn) => Semantics(
    label: title,
    child: SizedBox(
      height: 24,
      width: 36,
      child: Transform.scale(
        scale: .70,
        child: Switch(
          value: value,
          onChanged: fn,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
    ),
  );

  Widget _slider(
    DeskColors c,
    String label,
    double value,
    double min,
    double max,
    String readout,
    ValueChanged<double> fn,
  ) => Column(
    children: [
      Row(
        children: [
          Expanded(child: Text(label, style: c.meta(12))),
          Text(readout, style: c.meta()),
        ],
      ),
      SizedBox(
        height: 27,
        child: Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: fn,
          semanticFormatterCallback: (v) => v.toStringAsFixed(2),
          padding: const EdgeInsets.symmetric(horizontal: 6),
        ),
      ),
    ],
  );

  Widget _swatch(
    DeskColors c,
    String name,
    int? val,
    Color fill,
    int? chosen,
  ) => Tooltip(
    message: name,
    child: Semantics(
      button: true,
      selected: val == chosen,
      label: name,
      child: IconButton(
        style: IconButton.styleFrom(
          minimumSize: const Size(28, 27),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: () =>
            w.setStyle(w.style.copyWith(solid: val, clearSolid: val == null)),
        constraints: const BoxConstraints.tightFor(width: 28, height: 27),
        padding: const EdgeInsets.all(4),
        icon: Container(
          width: 17,
          height: 17,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            color: fill,
            border: Border.all(
              color: val == chosen ? c.accent : c.boundary,
              width: val == chosen ? 2 : 1,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _field(
    DeskColors c,
    PhotoEntry photo,
    PhotoField f,
    String v,
    FrameStyle style,
  ) => Row(
    children: [
      SizedBox(
        width: 24,
        height: 26,
        child: Semantics(
          label: '在水印中显示${f.label}',
          child: Checkbox(
            visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            value: style.fields.contains(f),
            onChanged: (bool? shown) {
              final copy = {...w.style.fields};
              if (shown == true) {
                copy.add(f);
              } else {
                copy.remove(f);
              }
              w.setStyle(w.style.copyWith(fields: copy));
            },
          ),
        ),
      ),
      Text(f.label, style: c.meta(12)),
      const SizedBox(width: 6),
      Expanded(
        child: Tooltip(
          message: v.isEmpty ? '${f.label}未读取，可手填' : v,
          child: TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              minimumSize: const Size(0, 25),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              alignment: Alignment.centerRight,
            ),
            onPressed: () => _edit(photo, f, v),
            child: Text(
              v.isEmpty ? '未读取，可手填' : v,
              style: v.isEmpty ? c.meta() : c.label(11),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    ],
  );
}
