part of '../main.dart';

class PlacementDesignTokens extends ThemeExtension<PlacementDesignTokens> {
  final Color background, border, purple, success, warning;
  final double radius, compactRow, comfortableRow, spaciousRow;
  const PlacementDesignTokens({
    this.background = const Color(0xFFF5F6FA),
    this.border = const Color(0xFFE2E7F0),
    this.purple = const Color(0xFF7952CB),
    this.success = const Color(0xFF087F5B),
    this.warning = const Color(0xFF8C5B00),
    this.radius = 10,
    this.compactRow = 38,
    this.comfortableRow = 46,
    this.spaciousRow = 54,
  });
  @override
  PlacementDesignTokens copyWith({Color? background, Color? border}) =>
      PlacementDesignTokens(
        background: background ?? this.background,
        border: border ?? this.border,
        purple: purple,
        success: success,
        warning: warning,
        radius: radius,
        compactRow: compactRow,
        comfortableRow: comfortableRow,
        spaciousRow: spaciousRow,
      );
  @override
  PlacementDesignTokens lerp(
    covariant PlacementDesignTokens? other,
    double t,
  ) => other == null
      ? this
      : copyWith(
          background: Color.lerp(background, other.background, t),
          border: Color.lerp(border, other.border, t),
        );
}
