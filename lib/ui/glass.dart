import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import 'desk_theme.dart';

/// Liquid-glass surface: blurred backdrop, tinted body, specular rim and a
/// soft drop shadow. Used for floating panels, dialogs and menus.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.radius = 22,
    this.padding = EdgeInsets.zero,
    this.blur = 26,
    this.tint,
    this.elevated = true,
    this.rim = true,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double blur;
  final Color? tint;
  final bool elevated;
  final bool rim;

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final body =
        tint ??
        (c.dark
            ? Colors.white.withValues(alpha: .09)
            : Colors.white.withValues(alpha: .66));
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: c.dark ? .5 : .16),
                  blurRadius: 42,
                  offset: const Offset(0, 18),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: DecoratedBox(
            decoration: BoxDecoration(color: body, borderRadius: shape),
            child: Stack(
              children: [
                // Top sheen: the light catch that makes it read as glass.
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.white.withValues(alpha: c.dark ? .17 : .6),
                            Colors.white.withValues(alpha: 0),
                          ],
                          stops: const [0, .42],
                        ),
                      ),
                    ),
                  ),
                ),
                if (rim)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(painter: _RimPainter(radius, c.dark)),
                    ),
                  ),
                Padding(padding: padding, child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RimPainter extends CustomPainter {
  const _RimPainter(this.radius, this.dark);
  final double radius;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: dark ? .55 : .95),
          Colors.white.withValues(alpha: dark ? .12 : .35),
          Colors.white.withValues(alpha: dark ? .28 : .7),
        ],
        stops: const [0, .55, 1],
      ).createShader(rect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(.5), Radius.circular(radius)),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _RimPainter old) =>
      old.radius != radius || old.dark != dark;
}

/// Capsule button in the same material: tinted for primary actions, neutral
/// otherwise. No backdrop blur here on purpose — the surface behind is already
/// glass, and blurring every button is expensive.
class GlassButton extends StatelessWidget {
  const GlassButton({
    super.key,
    required this.child,
    this.onTap,
    this.primary = false,
    this.height = 32,
    this.padding = const EdgeInsets.symmetric(horizontal: 14),
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool primary;
  final double height;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final enabled = onTap != null;
    final fill = primary
        ? c.accent.withValues(alpha: enabled ? .92 : .35)
        : (c.dark
              ? Colors.white.withValues(alpha: .10)
              : Colors.white.withValues(alpha: .72));
    final shape = BorderRadius.circular(height / 2);
    return Opacity(
      opacity: enabled || primary ? 1 : .55,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: shape,
          onTap: onTap,
          child: Container(
            height: height,
            padding: padding,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: shape,
              border: Border.all(
                color: primary
                    ? Colors.white.withValues(alpha: .32)
                    : (c.dark
                          ? Colors.white.withValues(alpha: .16)
                          : Colors.white.withValues(alpha: .9)),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: c.dark ? .32 : .10),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [child],
            ),
          ),
        ),
      ),
    );
  }
}

/// Dialog route that renders its content on a glass surface.

/// Phones get tighter dialog insets and content that never exceeds the
/// viewport; desktop keeps the designed sizes.
bool isCompactScreen(BuildContext context) =>
    MediaQuery.sizeOf(context).width < 720;

double dialogWidth(BuildContext context, double max) =>
    math.min(max, MediaQuery.sizeOf(context).width - 56);

double dialogHeight(BuildContext context, double max) =>
    math.min(max, MediaQuery.sizeOf(context).height - 150);

Future<T?> showGlassDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    useRootNavigator: useRootNavigator,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: EdgeInsets.symmetric(
        horizontal: isCompactScreen(ctx) ? 10 : 32,
        vertical: isCompactScreen(ctx) ? 14 : 28,
      ),
      // Dialogs commonly embed an [AlertDialog], whose own `Dialog` centres a
      // content-sized `Material` inside an expanding `Align`. Without this the
      // glass panel would stretch to the full viewport and leave the actual
      // content floating in dead space; [IntrinsicHeight] makes the panel hug
      // its content while still clamping (and scrolling) when it is too tall.
      child: IntrinsicHeight(
        child: isCompactScreen(ctx)
            // A blurred backdrop over a colourful template wall bleeds red and
            // green through the sheet on phones; a solid panel keeps the text
            // legible and the surface calm.
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: DeskColors.of(ctx).window,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: DeskColors.of(ctx).line),
                ),
                child: builder(ctx),
              )
            : GlassSurface(
                radius: 26,
                padding: const EdgeInsets.all(4),
                child: builder(ctx),
              ),
      ),
    ),
  );
}

/// Drop-in replacement for [PopupMenuButton] that draws a glass menu.
class GlassPopupMenuButton<T> extends StatelessWidget {
  const GlassPopupMenuButton({
    super.key,
    required this.itemBuilder,
    this.onSelected,
    this.icon,
    this.child,
    this.tooltip,
    this.menuWidth = 214,
    this.enabled = true,
    this.padding = const EdgeInsets.all(5),
  });

  final PopupMenuItemBuilder<T> itemBuilder;
  final ValueChanged<T>? onSelected;

  /// Either an [IconData] or a ready-made widget, matching the call sites that
  /// used to pass `Icon(...)` to [PopupMenuButton].
  final Object? icon;
  final Widget? child;
  final String? tooltip;
  final double menuWidth;
  final bool enabled;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final iconValue = icon;
    final content =
        child ??
        (iconValue is Widget
            ? iconValue
            : Icon(
                iconValue is IconData ? iconValue : Icons.more_horiz_rounded,
                size: 18,
                color: c.ink,
              ));
    return Tooltip(
      message: tooltip ?? '',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: enabled ? () => _open(context) : null,
          child: Padding(padding: padding, child: content),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox;
    final overlayBox =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    final anchor = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    final size = overlayBox.size;
    var left = anchor.dx;
    if (left + menuWidth > size.width - 10) left = size.width - menuWidth - 10;
    if (left < 10) left = 10;
    final top = anchor.dy + box.size.height + 6;
    final value = await showMenu<T>(
      context: context,
      position: RelativeRect.fromLTRB(
        left,
        top,
        size.width - left - menuWidth,
        size.height - top,
      ),
      color: Colors.transparent,
      elevation: 0,
      menuPadding: EdgeInsets.zero,
      constraints: BoxConstraints(minWidth: menuWidth, maxWidth: menuWidth),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
      items: [
        PopupMenuItem<T>(
          enabled: false,
          padding: EdgeInsets.zero,
          child: _GlassMenuContent<T>(
            entries: itemBuilder(context),
            width: menuWidth,
          ),
        ),
      ],
    );
    if (value != null) onSelected?.call(value);
  }
}

class _GlassMenuContent<T> extends StatelessWidget {
  const _GlassMenuContent({required this.entries, required this.width});
  final List<PopupMenuEntry<T>> entries;
  final double width;

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    return GlassSurface(
      radius: 20,
      padding: const EdgeInsets.all(6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final entry in entries)
            if (entry is PopupMenuDivider)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                child: Divider(height: 1, color: c.line),
              )
            else if (entry is PopupMenuItem<T>)
              _GlassMenuRow<T>(entry: entry),
        ],
      ),
    );
  }
}

class _GlassMenuRow<T> extends StatefulWidget {
  const _GlassMenuRow({required this.entry});
  final PopupMenuItem<T> entry;

  @override
  State<_GlassMenuRow<T>> createState() => _GlassMenuRowState<T>();
}

class _GlassMenuRowState<T> extends State<_GlassMenuRow<T>> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final enabled = widget.entry.enabled;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled
            ? () => Navigator.of(context).pop(widget.entry.value)
            : null,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: _hover && enabled
                ? c.accent.withValues(alpha: c.dark ? .26 : .14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          alignment: Alignment.centerLeft,
          child: DefaultTextStyle.merge(
            style: TextStyle(
              color: enabled ? c.ink : c.caption,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
            child: widget.entry.child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

/// Drop-in replacement for [DropdownButton] / [DropdownButtonFormField] that
/// opens a glass menu instead of a Material sheet.
class GlassDropdown<T> extends StatelessWidget {
  const GlassDropdown({
    super.key,
    required this.items,
    required this.onChanged,
    this.value,
    this.hint,
    this.label,
    this.menuMaxHeight = 360,
    this.expand = false,
    this.enabled = true,
  });

  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final T? value;
  final Widget? hint;
  final String? label;
  final double menuMaxHeight;
  final bool expand;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    DropdownMenuItem<T>? selected;
    for (final item in items) {
      if (item.value == value) {
        selected = item;
        break;
      }
    }
    final content = selected?.child ?? hint ?? const SizedBox.shrink();
    final field = Builder(
      builder: (ctx) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: enabled ? () => _open(ctx) : null,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: c.dark
                  ? Colors.white.withValues(alpha: .07)
                  : Colors.white.withValues(alpha: .78),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: c.dark
                    ? Colors.white.withValues(alpha: .16)
                    : Colors.white.withValues(alpha: .95),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: c.dark ? .28 : .08),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              children: [
                Flexible(
                  child: DefaultTextStyle.merge(
                    style: TextStyle(
                      color: c.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
                    child: content,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(Icons.expand_more_rounded, size: 16, color: c.secondary),
              ],
            ),
          ),
        ),
      ),
    );
    if (label == null) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label!, style: c.meta(11)),
        const SizedBox(height: 4),
        field,
      ],
    );
  }

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox;
    final overlayBox =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    final anchor = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    final size = overlayBox.size;
    final width = box.size.width < 190 ? 190.0 : box.size.width;
    var left = anchor.dx;
    if (left + width > size.width - 10) left = size.width - width - 10;
    if (left < 10) left = 10;
    final top = anchor.dy + box.size.height + 6;
    final result = await showMenu<T>(
      context: context,
      position: RelativeRect.fromLTRB(
        left,
        top,
        size.width - left - width,
        size.height - top,
      ),
      color: Colors.transparent,
      elevation: 0,
      menuPadding: EdgeInsets.zero,
      constraints: BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: menuMaxHeight,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(18)),
      ),
      items: [
        PopupMenuItem<T>(
          enabled: false,
          padding: EdgeInsets.zero,
          child: _GlassDropdownMenu<T>(
            items: items,
            selected: value,
            maxHeight: menuMaxHeight - 14,
          ),
        ),
      ],
    );
    if (result != null) onChanged?.call(result);
  }
}

class _GlassDropdownMenu<T> extends StatelessWidget {
  const _GlassDropdownMenu({
    required this.items,
    required this.selected,
    required this.maxHeight,
  });
  final List<DropdownMenuItem<T>> items;
  final T? selected;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      radius: 18,
      padding: const EdgeInsets.all(6),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final item in items)
                _GlassDropdownRow<T>(
                  item: item,
                  selected: item.value == selected,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassDropdownRow<T> extends StatefulWidget {
  const _GlassDropdownRow({required this.item, required this.selected});
  final DropdownMenuItem<T> item;
  final bool selected;

  @override
  State<_GlassDropdownRow<T>> createState() => _GlassDropdownRowState<T>();
}

class _GlassDropdownRowState<T> extends State<_GlassDropdownRow<T>> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final enabled = widget.item.enabled;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled
            ? () => Navigator.of(context).pop(widget.item.value)
            : null,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: _hover && enabled
                ? c.accent.withValues(alpha: c.dark ? .26 : .14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Expanded(
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    color: enabled ? c.ink : c.caption,
                    fontSize: 12.5,
                    fontWeight: widget.selected
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                  overflow: TextOverflow.ellipsis,
                  child: widget.item.child,
                ),
              ),
              if (widget.selected)
                Icon(Icons.check_rounded, size: 15, color: c.accent),
            ],
          ),
        ),
      ),
    );
  }
}
