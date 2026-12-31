import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// MG Go 视觉（clean-room 参考 LeapMore 的浅色雾蓝 + 白卡 + 蓝色强调语言，
/// 不复制其代码/CSS/图标/图片）。
///
/// - 浅色优先：雾蓝底 + 无边框白卡 + 轻双层阴影 + 近黑大数字 + 蓝色强调；
/// - 深色是完整第二套（夜底 #13191F / 卡 #202831 / 强调 #8AC0FA）；
/// - 旧字段保留以兼容现有组件：`teal` = accent，`orange` = ink（关键数字用墨色）。
abstract final class AppTheme {
  static const Color accent = Color(0xFF286BB5);
  static const Color accentStrong = Color(0xFF096BD7);
  static const Color ink = Color(0xFF192632);
  static const Color night = Color(0xFF13191F);
  static const Color inkDark = Color(0xFFEDF3F8);
  static const Color accentDark = Color(0xFF8AC0FA);

  // 兼容旧引用
  static const Color teal = accent;
  static const Color orange = ink;
  static const Color danger = Color(0xFFDB4437);
  static const Color warning = Color(0xFFFFA600);

  static ThemeData light() {
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: accent,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFDCEBFB),
      onPrimaryContainer: Color(0xFF0B2C4F),
      secondary: Color(0xFF257E6D),
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFD9F0E8),
      onSecondaryContainer: Color(0xFF0D3A30),
      tertiary: Color(0xFF705AB3),
      onTertiary: Colors.white,
      tertiaryContainer: Color(0xFFE9E2F8),
      onTertiaryContainer: Color(0xFF2D2148),
      error: Color(0xFFDB4437),
      onError: Colors.white,
      errorContainer: Color(0xFFFFEBE8),
      onErrorContainer: Color(0xFFAB3029),
      surface: Color(0xFFFFFFFF),
      onSurface: ink,
      surfaceContainerHighest: Color(0xFFF3F6F9),
      surfaceContainerHigh: Color(0xFFEDF2F6),
      surfaceContainer: Color(0xFFF5F8FB),
      surfaceContainerLow: Color(0xFFF8FAFC),
      surfaceContainerLowest: Color(0xFFF7F8FA),
      onSurfaceVariant: Color(0xFF5E6E7F),
      outline: Color(0xFFCBD5DF),
      outlineVariant: Color(0xFFE8EDF1),
      shadow: Color(0xFF253D57),
      scrim: Colors.black,
      inverseSurface: ink,
      onInverseSurface: Color(0xFFEDF3F8),
      inversePrimary: accentDark,
      surfaceTint: Colors.transparent,
    );
    const colors = AppColors(
      brightness: Brightness.light,
      backgroundDeep: Color(0xFFF7F8FA),
      panel: Colors.white,
      card: Colors.white,
      cardHi: Color(0xFFF4F7FA),
      cardBorder: Color(0xFFE8EDF1),
      teal: accent,
      orange: ink,
      textPrimary: ink,
      textMuted: Color(0xFF5E6E7F),
      textFaint: Color(0xFF8C99A6),
      success: Color(0xFF228360),
      warning: Color(0xFFD99117),
      danger: Color(0xFFDB4437),
      grid: Color(0xFFE8EDF1),
      navBackground: Color(0xFFFAFBFD),
      chipBackground: Color(0xFFF3F6F9),
      accent: accent,
      accentStrong: accentStrong,
      ink: ink,
      skyTop: Color(0xFFD8E6F4),
      skyMid: Color(0xFFCCD8E8),
      skyBottom: Color(0xFFE1E6EC),
      pageFloor: Color(0xFFF7F8FA),
      glassTint: Color(0xF2FFFFFF),
      glassRim: Color(0xFFFFFFFF),
      successSurface: Color(0xFFE2F5EC),
      successInk: Color(0xFF156447),
      warningSurface: Color(0xFFFFF0D4),
      warningInk: Color(0xFF7A4A05),
      dangerSurface: Color(0xFFFFEBE8),
      dangerInk: Color(0xFFAB3029),
    );
    return _build(scheme, colors);
  }

  static ThemeData dark() {
    const scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: accentDark,
      onPrimary: Color(0xFF101820),
      primaryContainer: Color(0xFF263E57),
      onPrimaryContainer: Color(0xFFD7E9FF),
      secondary: Color(0xFF76D3A7),
      onSecondary: Color(0xFF07231B),
      secondaryContainer: Color(0xFF1D4438),
      onSecondaryContainer: Color(0xFFC8F5E1),
      tertiary: Color(0xFFC0B2E8),
      onTertiary: Color(0xFF2D2148),
      tertiaryContainer: Color(0xFF3B3157),
      onTertiaryContainer: Color(0xFFE6DDFF),
      error: Color(0xFFFFB4AC),
      onError: Color(0xFF690005),
      errorContainer: Color(0xFF512A2B),
      onErrorContainer: Color(0xFFFFB4AC),
      surface: Color(0xFF202831),
      onSurface: Color(0xFFEDF3F8),
      surfaceContainerHighest: Color(0xFF2C3743),
      surfaceContainerHigh: Color(0xFF252F3A),
      surfaceContainer: Color(0xFF1D2630),
      surfaceContainerLow: Color(0xFF19212A),
      surfaceContainerLowest: Color(0xFF13191F),
      onSurfaceVariant: Color(0xFFAEBDCA),
      outline: Color(0xFF4C5B69),
      outlineVariant: Color(0xFF35414D),
      shadow: Color(0xFF03080E),
      scrim: Colors.black,
      inverseSurface: Color(0xFFEDF3F8),
      onInverseSurface: Color(0xFF13191F),
      inversePrimary: accent,
      surfaceTint: Colors.transparent,
    );
    const colors = AppColors(
      brightness: Brightness.dark,
      backgroundDeep: Color(0xFF13191F),
      panel: Color(0xFF1A222B),
      card: Color(0xFF202831),
      cardHi: Color(0xFF2C3743),
      cardBorder: Color(0xFF35414D),
      teal: accentDark,
      orange: inkDark,
      textPrimary: Color(0xFFEDF3F8),
      textMuted: Color(0xFFAEBDCA),
      textFaint: Color(0xFF8191A0),
      success: Color(0xFF76D3A7),
      warning: Color(0xFFFFA600),
      danger: Color(0xFFFFB4AC),
      grid: Color(0xFF35414D),
      navBackground: Color(0xFF212A34),
      chipBackground: Color(0xFF2C3743),
      accent: accentDark,
      accentStrong: accentDark,
      ink: Color(0xFFEDF3F8),
      skyTop: Color(0xFF1D2937),
      skyMid: Color(0xFF182A30),
      skyBottom: Color(0xFF15181B),
      pageFloor: Color(0xFF13191F),
      glassTint: Color(0xCC2D3946),
      glassRim: Color(0x33D4E8FF),
      successSurface: Color(0xFF193F33),
      successInk: Color(0xFF96E7BE),
      warningSurface: Color(0xFF493514),
      warningInk: Color(0xFFFFDB92),
      dangerSurface: Color(0xFF512A2B),
      dangerInk: Color(0xFFFFB4AC),
    );
    return _build(scheme, colors);
  }

  static ThemeData _build(ColorScheme scheme, AppColors colors) {
    final base = ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: colors.backgroundDeep,
      canvasColor: colors.backgroundDeep,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
    );
    final text = base.textTheme.apply(
      bodyColor: colors.textPrimary,
      displayColor: colors.textPrimary,
    );
    return base.copyWith(
      textTheme: text.copyWith(
        displayLarge: text.displayLarge?.copyWith(
          fontSize: 36,
          fontWeight: FontWeight.w700,
          letterSpacing: -1.2,
          height: 1.08,
        ),
        displayMedium: text.displayMedium?.copyWith(
          fontSize: 32,
          fontWeight: FontWeight.w700,
          letterSpacing: -1,
          height: 1.1,
        ),
        displaySmall: text.displaySmall?.copyWith(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.6,
          height: 1.15,
        ),
        headlineMedium: text.headlineMedium?.copyWith(
          fontSize: 26,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
        headlineSmall: text.headlineSmall?.copyWith(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
        titleLarge: text.titleLarge?.copyWith(
          fontSize: 19,
          fontWeight: FontWeight.w600,
        ),
        titleMedium: text.titleMedium?.copyWith(
          fontSize: 15.5,
          fontWeight: FontWeight.w600,
        ),
        titleSmall: text.titleSmall?.copyWith(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: text.bodyLarge?.copyWith(fontSize: 15, height: 1.5),
        bodyMedium: text.bodyMedium?.copyWith(fontSize: 14, height: 1.45),
        bodySmall: text.bodySmall?.copyWith(
          fontSize: 12.5,
          height: 1.4,
          color: colors.textMuted,
        ),
        labelLarge: text.labelLarge?.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        labelMedium: text.labelMedium?.copyWith(
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
      extensions: <ThemeExtension<dynamic>>[colors],
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: colors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: scheme.brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
      cardTheme: CardThemeData(
        color: colors.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide.none,
        ),
        surfaceTintColor: Colors.transparent,
      ),
      dividerTheme: DividerThemeData(
        color: colors.cardBorder,
        thickness: 0.7,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.cardHi,
        hintStyle: TextStyle(color: colors.textFaint),
        labelStyle: TextStyle(color: colors.textMuted),
        prefixIconColor: colors.textMuted,
        suffixIconColor: colors.textMuted,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.accent, width: 1.3),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.danger, width: 1.3),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.accent,
          foregroundColor: scheme.onPrimary,
          minimumSize: const Size.fromHeight(50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.ink,
          minimumSize: const Size(0, 48),
          side: BorderSide(color: colors.cardBorder),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.accent,
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      iconTheme: IconThemeData(color: colors.textPrimary, size: 22),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.navBackground,
        elevation: 0,
        height: 64,
        surfaceTintColor: Colors.transparent,
        indicatorColor: colors.accent.withValues(alpha: 0.10),
        indicatorShape: const StadiumBorder(),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? colors.accentStrong : colors.textMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected ? colors.accentStrong : colors.textMuted,
          );
        }),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.panel,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: colors.textFaint.withValues(alpha: 0.45),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: colors.ink,
        contentTextStyle: TextStyle(color: colors.backgroundDeep),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.onPrimary;
          }
          return colors.textFaint;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return colors.accent;
          return colors.cardHi;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return colors.accent;
          return colors.cardBorder;
        }),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colors.accent,
        linearTrackColor: colors.cardBorder,
        circularTrackColor: colors.cardBorder,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colors.ink,
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: TextStyle(color: colors.backgroundDeep, fontSize: 12),
      ),
    );
  }
}

@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.brightness,
    required this.backgroundDeep,
    required this.panel,
    required this.card,
    required this.cardHi,
    required this.cardBorder,
    required this.teal,
    required this.orange,
    required this.textPrimary,
    required this.textMuted,
    required this.textFaint,
    required this.success,
    required this.warning,
    required this.danger,
    required this.grid,
    required this.navBackground,
    required this.chipBackground,
    required this.accent,
    required this.accentStrong,
    required this.ink,
    required this.skyTop,
    required this.skyMid,
    required this.skyBottom,
    required this.pageFloor,
    required this.glassTint,
    required this.glassRim,
    required this.successSurface,
    required this.successInk,
    required this.warningSurface,
    required this.warningInk,
    required this.dangerSurface,
    required this.dangerInk,
  });

  final Brightness brightness;
  final Color backgroundDeep;
  final Color panel;
  final Color card;
  final Color cardHi;
  final Color cardBorder;

  /// 兼容旧组件：等价于 [accent]。
  final Color teal;

  /// 兼容旧组件：等价于 [ink]（LeapMore 风格关键数字用墨色，而非橙色）。
  final Color orange;

  final Color textPrimary;
  final Color textMuted;
  final Color textFaint;
  final Color success;
  final Color warning;
  final Color danger;
  final Color grid;
  final Color navBackground;
  final Color chipBackground;

  /// LeapMore 风格主强调蓝（浅色 #286BB5 / 深色 #8AC0FA）。
  final Color accent;

  /// 底部导航选中色（浅色 #096BD7）。
  final Color accentStrong;

  /// 大数字墨色（浅色 #192632 / 深色 #EDF3F8）。
  final Color ink;

  /// 车辆首页天空渐变（上/中/下）。
  final Color skyTop;
  final Color skyMid;
  final Color skyBottom;

  /// 页面底部落点雾蓝色。
  final Color pageFloor;

  /// 悬浮玻璃材质（填色/高光描边）。
  final Color glassTint;
  final Color glassRim;

  final Color successSurface;
  final Color successInk;
  final Color warningSurface;
  final Color warningInk;
  final Color dangerSurface;
  final Color dangerInk;

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>() ??
      (Theme.of(context).brightness == Brightness.dark
          ? AppColors.fallbackDark
          : AppColors.fallbackLight);

  static const AppColors fallbackLight = AppColors(
    brightness: Brightness.light,
    backgroundDeep: Color(0xFFF7F8FA),
    panel: Colors.white,
    card: Colors.white,
    cardHi: Color(0xFFF4F7FA),
    cardBorder: Color(0xFFE8EDF1),
    teal: AppTheme.accent,
    orange: AppTheme.ink,
    textPrimary: AppTheme.ink,
    textMuted: Color(0xFF5E6E7F),
    textFaint: Color(0xFF8C99A6),
    success: Color(0xFF228360),
    warning: Color(0xFFD99117),
    danger: Color(0xFFDB4437),
    grid: Color(0xFFE8EDF1),
    navBackground: Color(0xFFFAFBFD),
    chipBackground: Color(0xFFF3F6F9),
    accent: AppTheme.accent,
    accentStrong: AppTheme.accentStrong,
    ink: AppTheme.ink,
    skyTop: Color(0xFFD8E6F4),
    skyMid: Color(0xFFCCD8E8),
    skyBottom: Color(0xFFE1E6EC),
    pageFloor: Color(0xFFF7F8FA),
    glassTint: Color(0xF2FFFFFF),
    glassRim: Color(0xFFFFFFFF),
    successSurface: Color(0xFFE2F5EC),
    successInk: Color(0xFF156447),
    warningSurface: Color(0xFFFFF0D4),
    warningInk: Color(0xFF7A4A05),
    dangerSurface: Color(0xFFFFEBE8),
    dangerInk: Color(0xFFAB3029),
  );

  static const AppColors fallbackDark = AppColors(
    brightness: Brightness.dark,
    backgroundDeep: Color(0xFF13191F),
    panel: Color(0xFF1A222B),
    card: Color(0xFF202831),
    cardHi: Color(0xFF2C3743),
    cardBorder: Color(0xFF35414D),
    teal: AppTheme.accentDark,
    orange: AppTheme.inkDark,
    textPrimary: Color(0xFFEDF3F8),
    textMuted: Color(0xFFAEBDCA),
    textFaint: Color(0xFF8191A0),
    success: Color(0xFF76D3A7),
    warning: Color(0xFFFFA600),
    danger: Color(0xFFFFB4AC),
    grid: Color(0xFF35414D),
    navBackground: Color(0xFF212A34),
    chipBackground: Color(0xFF2C3743),
    accent: AppTheme.accentDark,
    accentStrong: AppTheme.accentDark,
    ink: AppTheme.inkDark,
    skyTop: Color(0xFF1D2937),
    skyMid: Color(0xFF182A30),
    skyBottom: Color(0xFF15181B),
    pageFloor: Color(0xFF13191F),
    glassTint: Color(0xCC2D3946),
    glassRim: Color(0x33D4E8FF),
    successSurface: Color(0xFF193F33),
    successInk: Color(0xFF96E7BE),
    warningSurface: Color(0xFF493514),
    warningInk: Color(0xFFFFDB92),
    dangerSurface: Color(0xFF512A2B),
    dangerInk: Color(0xFFFFB4AC),
  );

  /// 图表色板（蓝 → 绿 → 橙褐 → 紫 → 灰蓝 → 棕灰）。
  List<Color> get chartColors => brightness == Brightness.dark
      ? const <Color>[
          Color(0xFF8AC0FA),
          Color(0xFF76D3A7),
          Color(0xFFE2936F),
          Color(0xFFB6A5E8),
          Color(0xFF6F9BC8),
          Color(0xFFB8A996),
        ]
      : const <Color>[
          Color(0xFF286BB5),
          Color(0xFF257E6D),
          Color(0xFFB95938),
          Color(0xFF705AB3),
          Color(0xFF7FA8D4),
          Color(0xFF9A8C7A),
        ];

  @override
  AppColors copyWith({
    Brightness? brightness,
    Color? backgroundDeep,
    Color? panel,
    Color? card,
    Color? cardHi,
    Color? cardBorder,
    Color? teal,
    Color? orange,
    Color? textPrimary,
    Color? textMuted,
    Color? textFaint,
    Color? success,
    Color? warning,
    Color? danger,
    Color? grid,
    Color? navBackground,
    Color? chipBackground,
    Color? accent,
    Color? accentStrong,
    Color? ink,
    Color? skyTop,
    Color? skyMid,
    Color? skyBottom,
    Color? pageFloor,
    Color? glassTint,
    Color? glassRim,
    Color? successSurface,
    Color? successInk,
    Color? warningSurface,
    Color? warningInk,
    Color? dangerSurface,
    Color? dangerInk,
  }) =>
      AppColors(
        brightness: brightness ?? this.brightness,
        backgroundDeep: backgroundDeep ?? this.backgroundDeep,
        panel: panel ?? this.panel,
        card: card ?? this.card,
        cardHi: cardHi ?? this.cardHi,
        cardBorder: cardBorder ?? this.cardBorder,
        teal: teal ?? this.teal,
        orange: orange ?? this.orange,
        textPrimary: textPrimary ?? this.textPrimary,
        textMuted: textMuted ?? this.textMuted,
        textFaint: textFaint ?? this.textFaint,
        success: success ?? this.success,
        warning: warning ?? this.warning,
        danger: danger ?? this.danger,
        grid: grid ?? this.grid,
        navBackground: navBackground ?? this.navBackground,
        chipBackground: chipBackground ?? this.chipBackground,
        accent: accent ?? this.accent,
        accentStrong: accentStrong ?? this.accentStrong,
        ink: ink ?? this.ink,
        skyTop: skyTop ?? this.skyTop,
        skyMid: skyMid ?? this.skyMid,
        skyBottom: skyBottom ?? this.skyBottom,
        pageFloor: pageFloor ?? this.pageFloor,
        glassTint: glassTint ?? this.glassTint,
        glassRim: glassRim ?? this.glassRim,
        successSurface: successSurface ?? this.successSurface,
        successInk: successInk ?? this.successInk,
        warningSurface: warningSurface ?? this.warningSurface,
        warningInk: warningInk ?? this.warningInk,
        dangerSurface: dangerSurface ?? this.dangerSurface,
        dangerInk: dangerInk ?? this.dangerInk,
      );

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      brightness: t < 0.5 ? brightness : other.brightness,
      backgroundDeep: Color.lerp(backgroundDeep, other.backgroundDeep, t)!,
      panel: Color.lerp(panel, other.panel, t)!,
      card: Color.lerp(card, other.card, t)!,
      cardHi: Color.lerp(cardHi, other.cardHi, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      teal: Color.lerp(teal, other.teal, t)!,
      orange: Color.lerp(orange, other.orange, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      textFaint: Color.lerp(textFaint, other.textFaint, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      grid: Color.lerp(grid, other.grid, t)!,
      navBackground: Color.lerp(navBackground, other.navBackground, t)!,
      chipBackground: Color.lerp(chipBackground, other.chipBackground, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentStrong: Color.lerp(accentStrong, other.accentStrong, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      skyTop: Color.lerp(skyTop, other.skyTop, t)!,
      skyMid: Color.lerp(skyMid, other.skyMid, t)!,
      skyBottom: Color.lerp(skyBottom, other.skyBottom, t)!,
      pageFloor: Color.lerp(pageFloor, other.pageFloor, t)!,
      glassTint: Color.lerp(glassTint, other.glassTint, t)!,
      glassRim: Color.lerp(glassRim, other.glassRim, t)!,
      successSurface: Color.lerp(successSurface, other.successSurface, t)!,
      successInk: Color.lerp(successInk, other.successInk, t)!,
      warningSurface: Color.lerp(warningSurface, other.warningSurface, t)!,
      warningInk: Color.lerp(warningInk, other.warningInk, t)!,
      dangerSurface: Color.lerp(dangerSurface, other.dangerSurface, t)!,
      dangerInk: Color.lerp(dangerInk, other.dangerInk, t)!,
    );
  }
}
