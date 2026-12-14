import 'package:flutter/material.dart';

class DeskColors {
  const DeskColors(this.dark);
  final bool dark;
  static DeskColors of(BuildContext context) =>
      DeskColors(Theme.of(context).brightness == Brightness.dark);

  Color tone(int light, int night) => Color(dark ? night : light);
  Color get window => tone(0xfffaf9f6, 0xff232422);
  Color get sidebar => tone(0xfff4f3ef, 0xff20211f);
  Color get stage => tone(0xffe7e6e1, 0xff151615);
  Color get stageLight => tone(0xffecebe7, 0xff171817);
  Color get shelf => tone(0xfff4f3ef, 0xff20211f);
  Color get tile => tone(0xffe9e8e3, 0xff313230);
  Color get control => tone(0xffeeece6, 0xff30312e);
  Color get selectedControl => tone(0xffffffff, 0xff494a46);
  Color get selected => tone(0xfff9e5dc, 0xff513629);
  Color get ink => tone(0xff21211e, 0xfff3f2ef);
  Color get secondary => tone(0xff62615c, 0xffc1c0bb);
  Color get caption => tone(0xff6f6d67, 0xffb2b1ab);
  Color get line => tone(0xffe1e0da, 0xff393a36);
  Color get subtle => tone(0xffeae9e3, 0xff333431);
  Color get boundary => tone(0xff83817a, 0xff81827c);
  Color get accent => tone(0xffb23d1c, 0xffff8259);
  Color get onAccent => tone(0xffffffff, 0xff211812);
  Color get ready => tone(0xff407f60, 0xff99c3a6);
  Color get danger => tone(0xffb04736, 0xfff1a995);
  TextStyle label([double size = 13, FontWeight weight = FontWeight.w500]) =>
      TextStyle(color: ink, fontSize: size, fontWeight: weight, height: 1.25);
  TextStyle meta([double size = 11]) =>
      TextStyle(color: secondary, fontSize: size, height: 1.25);

  // Retain Material's platform font and fallback chain when overriding
  // button metrics (in particular, mixed CJK and Latin labels).
  TextStyle get _buttonType => Typography.material2021().black.labelLarge!;

  ThemeData get theme => ThemeData(
    brightness: dark ? Brightness.dark : Brightness.light,
    useMaterial3: true,
    scaffoldBackgroundColor: window,
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: dark ? Brightness.dark : Brightness.light,
        ).copyWith(
          primary: accent,
          onPrimary: onAccent,
          surface: window,
          onSurface: ink,
          onSurfaceVariant: secondary,
          outline: boundary,
          outlineVariant: line,
          error: danger,
        ),
    visualDensity: VisualDensity.compact,
    dividerColor: line,
    splashFactory: NoSplash.splashFactory,
    focusColor: accent.withValues(alpha: .17),
    highlightColor: accent.withValues(alpha: .12),
    hoverColor: accent.withValues(alpha: .07),
    // Dialogs paint their own glass surface (see ui/glass.dart), so the
    // Material layer stays transparent.
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.transparent,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Colors.transparent,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      textStyle: label(13, FontWeight.w500),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: const StadiumBorder(),
        textStyle: _buttonType.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent.withValues(alpha: .92),
        foregroundColor: onAccent,
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        elevation: 0,
        shape: const StadiumBorder(),
        side: BorderSide(color: Colors.white.withValues(alpha: .34)),
        textStyle: _buttonType.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: dark
          ? Colors.white.withValues(alpha: .07)
          : Colors.white.withValues(alpha: .78),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      border: OutlineInputBorder(
        borderSide: BorderSide(color: line),
        borderRadius: BorderRadius.circular(12),
      ),
      enabledBorder: OutlineInputBorder(
        borderSide: BorderSide(color: line),
        borderRadius: BorderRadius.circular(12),
      ),
      focusedBorder: OutlineInputBorder(
        borderSide: BorderSide(color: accent, width: 1.4),
        borderRadius: BorderRadius.circular(12),
      ),
      hintStyle: meta(12),
    ),
  );
}

class DeskButton extends StatelessWidget {
  const DeskButton(
    this.text, {
    super.key,
    this.icon,
    this.onTap,
    this.primary = false,
    this.height = 32,
  });
  final String text;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool primary;
  final double height;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final enabled = onTap != null;
    final fill = primary
        ? c.accent.withValues(alpha: enabled ? .92 : .32)
        : (c.dark
              ? Colors.white.withValues(alpha: .10)
              : Colors.white.withValues(alpha: .74));
    final fg = !enabled
        ? c.caption.withValues(alpha: .7)
        : (primary ? c.onAccent : c.ink);
    final shape = BorderRadius.circular(height / 2);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: shape,
        onTap: onTap,
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: shape,
            border: Border.all(
              color: primary
                  ? Colors.white.withValues(alpha: .32)
                  : (c.dark
                        ? Colors.white.withValues(alpha: .17)
                        : Colors.white.withValues(alpha: .95)),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: c.dark ? .30 : .09),
                blurRadius: 9,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: fg),
                const SizedBox(width: 5),
              ],
              Text(
                text,
                style: TextStyle(
                  color: fg,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DeskSegment<T> {
  const DeskSegment(this.value, this.label, [this.icon]);
  final T value;
  final String label;
  final IconData? icon;
}

class DeskSegments<T> extends StatelessWidget {
  const DeskSegments({
    super.key,
    required this.choices,
    required this.value,
    required this.onChanged,
    this.compact = false,
  });
  final List<DeskSegment<T>> choices;
  final T value;
  final ValueChanged<T> onChanged;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final c = DeskColors.of(context);
    final b = BorderRadius.circular(7);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.control,
        borderRadius: b,
        border: Border.all(color: c.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 3,
          children: [
            for (final item in choices)
              Semantics(
                selected: value == item.value,
                child: SizedBox(
                  height: compact ? 24 : 28,
                  child: TextButton(
                    onPressed: () => onChanged(item.value),
                    style: TextButton.styleFrom(
                      foregroundColor: value == item.value
                          ? c.ink
                          : c.secondary,
                      backgroundColor: value == item.value
                          ? c.selectedControl
                          : Colors.transparent,
                      textStyle: Theme.of(context).textTheme.labelLarge!
                          .copyWith(
                            fontSize: 12,
                            fontWeight: value == item.value
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 8 : 9,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (item.icon != null) ...[
                          Icon(item.icon, size: 14),
                          const SizedBox(width: 4),
                        ],
                        Text(item.label),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
