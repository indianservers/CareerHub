part of '../main.dart';

/// Shared action styles, matching the Pool Campus Drives reference.
class CampusButtons {
  static const blue = Color(0xFF165BFF);
  static const ink = Color(0xFF172C5D);
  static const line = Color(0xFFD2DDF3);
  static const label = TextStyle(
    fontFamily: 'CampusCondensed',
    fontSize: 13,
    fontWeight: FontWeight.w500,
  );
  static const shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(8)),
  );
  static bool disabled(Set<WidgetState> states) =>
      states.contains(WidgetState.disabled);
  static ButtonStyle primary({bool mobile = false}) =>
      FilledButton.styleFrom(
        backgroundColor: blue,
        foregroundColor: Colors.white,
        disabledBackgroundColor: const Color(0xFFE3E9F4),
        disabledForegroundColor: const Color(0xFF96A3BB),
        minimumSize: Size(40, mobile ? 44 : 38),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        textStyle: label,
        shape: shape,
        iconSize: 17,
        elevation: 0,
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
      ).copyWith(
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => disabled(s)
              ? const Color(0xFFE3E9F4)
              : s.contains(WidgetState.pressed)
              ? const Color(0xFF1045D1)
              : s.contains(WidgetState.hovered)
              ? const Color(0xFF0D50ED)
              : blue,
        ),
        side: WidgetStateProperty.resolveWith(
          (s) => BorderSide(
            color: s.contains(WidgetState.focused)
                ? const Color(0xFF9BB7FF)
                : Colors.transparent,
            width: 2,
          ),
        ),
      );
  static ButtonStyle secondary({bool mobile = false}) =>
      OutlinedButton.styleFrom(
        foregroundColor: ink,
        backgroundColor: Colors.white,
        disabledForegroundColor: const Color(0xFF9BA8BF),
        side: const BorderSide(color: line),
        minimumSize: Size(40, mobile ? 44 : 38),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        textStyle: label,
        shape: shape,
        iconSize: 17,
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
      ).copyWith(
        side: WidgetStateProperty.resolveWith(
          (s) => BorderSide(
            color: disabled(s)
                ? const Color(0xFFE4EAF4)
                : s.contains(WidgetState.focused)
                ? blue
                : line,
          ),
        ),
        overlayColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.pressed)
              ? blue.withValues(alpha: .1)
              : s.contains(WidgetState.hovered) ||
                    s.contains(WidgetState.focused)
              ? blue.withValues(alpha: .05)
              : null,
        ),
      );
  static ButtonStyle text({bool mobile = false}) => TextButton.styleFrom(
    foregroundColor: blue,
    disabledForegroundColor: const Color(0xFF9BA8BF),
    minimumSize: Size(36, mobile ? 44 : 36),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    textStyle: label,
    shape: shape,
    iconSize: 17,
    visualDensity: VisualDensity.standard,
  );
  static ButtonStyle icon({bool mobile = false}) => IconButton.styleFrom(
    foregroundColor: ink,
    disabledForegroundColor: const Color(0xFF9BA8BF),
    minimumSize: Size.square(mobile ? 44 : 36),
    padding: const EdgeInsets.all(8),
    shape: shape,
    iconSize: 19,
    hoverColor: const Color(0xFFEDF3FF),
    focusColor: const Color(0xFFE3EDFF),
    visualDensity: VisualDensity.standard,
  );
  static ThemeData apply(ThemeData base, {bool mobile = false}) =>
      base.copyWith(
        filledButtonTheme: FilledButtonThemeData(
          style: primary(mobile: mobile),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: primary(mobile: mobile),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: secondary(mobile: mobile),
        ),
        textButtonTheme: TextButtonThemeData(style: text(mobile: mobile)),
        iconButtonTheme: IconButtonThemeData(style: icon(mobile: mobile)),
        segmentedButtonTheme: SegmentedButtonThemeData(
          style: secondary(mobile: mobile).copyWith(
            backgroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.selected)
                  ? const Color(0xFFEAF1FF)
                  : Colors.white,
            ),
            foregroundColor: WidgetStateProperty.resolveWith(
              (s) => disabled(s)
                  ? const Color(0xFF9BA8BF)
                  : s.contains(WidgetState.selected)
                  ? blue
                  : ink,
            ),
          ),
        ),
      );
}
