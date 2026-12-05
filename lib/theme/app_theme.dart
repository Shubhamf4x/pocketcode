import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

abstract final class AppColors {
  static const Color background = Color(0xFFFFFFFF);
  static const Color sidebar = Color(0xFFF9F9F9);
  static const Color subtle = Color(0xFFF4F4F4);
  static const Color subtleStrong = Color(0xFFEAEAEA);
  static const Color border = Color(0xFFE4E4E7);
  static const Color borderStrong = Color(0xFFD4D4D8);

  static const Color onSurface = Color(0xFF0D0D0D);
  static const Color muted = Color(0xFF8E8EA2);
  static const Color mutedStrong = Color(0xFF6B6B80);

  static const Color accent = Color(0xFF0D0D0D);
  static const Color onAccent = Color(0xFFFFFFFF);
  static const Color error = Color(0xFFD92D20);
  static const Color errorSurface = Color(0xFFFDF1F0);
  static const Color warning = Color(0xFFB45309);
  static const Color warningSurface = Color(0xFFFEF6EC);
  static const Color codeBackground = Color(0xFFF6F6F7);
}

class AppPalette {
  const AppPalette(this.dark);
  final bool dark;
  static AppPalette of(BuildContext context) => AppPalette(Theme.of(context).brightness == Brightness.dark);

  Color get background => dark ? const Color(0xff171719) : AppColors.background;
  Color get sidebar => dark ? const Color(0xff202023) : AppColors.sidebar;
  Color get subtle => dark ? const Color(0xff29292d) : AppColors.subtle;
  Color get subtleStrong => dark ? const Color(0xff36363b) : AppColors.subtleStrong;
  Color get border => dark ? const Color(0xff404048) : AppColors.border;
  Color get borderStrong => dark ? const Color(0xff646470) : AppColors.borderStrong;
  Color get onSurface => dark ? const Color(0xfff4f4f5) : AppColors.onSurface;
  Color get muted => dark ? const Color(0xffb4b4c3) : AppColors.muted;
  Color get mutedStrong => dark ? const Color(0xffccccd5) : AppColors.mutedStrong;
  Color get accent => dark ? const Color(0xfff1f1f3) : AppColors.accent;
  Color get onAccent => dark ? const Color(0xff171719) : AppColors.onAccent;
  Color get error => dark ? const Color(0xffff938c) : AppColors.error;
  Color get errorSurface => dark ? const Color(0xff422627) : AppColors.errorSurface;
  Color get warning => dark ? const Color(0xffffc373) : AppColors.warning;
  Color get warningSurface => dark ? const Color(0xff3b3225) : AppColors.warningSurface;
  Color get codeBackground => dark ? const Color(0xff222226) : AppColors.codeBackground;
}

abstract final class AppMetrics {
  static const double bubbleRadius = 22.0;
  static const double userBubbleMaxWidth = 620.0;
  static const double assistantMaxWidth = 780.0;
  static const double composerRadius = 26.0;
  static const double cardRadius = 16.0;
  static const double sidebarWidth = 285.0;
  static const double wideLayoutBreakpoint = 850.0;
}

abstract final class AppType {
  static const double chat = 15.5;
  static const double chatNote = 12.5;
  static const double secondary = 13.0;
  static const double title = 17.0;
  static const double heading = 20.0;
  static const double caption = 11.0;
}

class AppTheme {
  AppTheme._();

  static const double minTextScale = 0.85;
  static const double maxTextScale = 1.35;
  static const double defaultTextScale = 1.0;

  static ThemeData light() => _build(false);
  static ThemeData dark() => _build(true);

  static ThemeData _build(bool dark) {
    final colors = AppPalette(dark);
    final defaults = dark ? const ColorScheme.dark() : const ColorScheme.light();
    final scheme = defaults.copyWith(
      primary: colors.accent,
      onPrimary: colors.onAccent,
      primaryContainer: colors.subtle,
      onPrimaryContainer: colors.onSurface,
      secondary: colors.accent,
      onSecondary: colors.onAccent,
      secondaryContainer: colors.subtle,
      onSecondaryContainer: colors.onSurface,
      surface: colors.background,
      onSurface: colors.onSurface,
      surfaceContainerHighest: colors.subtle,
      onSurfaceVariant: colors.muted,
      outline: colors.border,
      outlineVariant: colors.border,
      error: colors.error,
      onError: Colors.white,
      inverseSurface: Color(0xFF1A1A1E),
      onInverseSurface: Colors.white,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      fontFamily: 'GoogleSans',
      colorScheme: scheme,
      scaffoldBackgroundColor: colors.background,
      canvasColor: colors.background,
      splashFactory: InkSparkle.splashFactory,
    );

    return base.copyWith(
      textTheme: _textTheme(base.textTheme, colors),
      appBarTheme: AppBarTheme(
        backgroundColor: colors.background,
        foregroundColor: colors.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: colors.onSurface,
          fontSize: AppType.title,
          fontWeight: FontWeight.w600,
        ),
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
          systemNavigationBarColor: colors.background,
          systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        ),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: colors.sidebar,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.subtle,
        hintStyle: TextStyle(color: colors.muted),
        helperStyle: TextStyle(color: colors.muted),
        labelStyle: TextStyle(color: colors.mutedStrong),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.borderStrong, width: 1.3),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.error),
        ),
      ),
      cardTheme: CardThemeData(
        color: colors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppMetrics.cardRadius),
          side: BorderSide(color: colors.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(24))),
        titleTextStyle: TextStyle(
          color: colors.onSurface,
          fontSize: AppType.title,
          fontWeight: FontWeight.w600,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: colors.borderStrong,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF1A1A1E),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontFamily: 'GoogleSans',
          fontSize: 14,
        ),
        actionTextColor: Colors.white,
        shape: const StadiumBorder(),
      ),
      dividerTheme: DividerThemeData(color: colors.border, space: 1, thickness: 1),
      listTileTheme: ListTileThemeData(
        iconColor: colors.mutedStrong,
        textColor: colors.onSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        selectedColor: colors.onSurface,
        selectedTileColor: colors.subtle,
      ),
      iconTheme: IconThemeData(color: colors.onSurface),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: colors.accent),
      sliderTheme: SliderThemeData(
        activeTrackColor: colors.accent,
        thumbColor: colors.accent,
        inactiveTrackColor: colors.borderStrong,
        overlayColor: colors.subtle,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStatePropertyAll<Color?>(colors.onAccent),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? colors.accent : colors.borderStrong,
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colors.onSurface,
        selectionColor: dark ? const Color(0x44ffffff) : const Color(0x22000000),
        selectionHandleColor: colors.onSurface,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.border),
        ),
      ),
      tooltipTheme: const TooltipThemeData(
        decoration: BoxDecoration(
          color: Color(0xFF1A1A1E),
          borderRadius: BorderRadius.all(Radius.circular(8)),
        ),
        textStyle: TextStyle(color: Colors.white, fontSize: 12),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.accent,
          foregroundColor: colors.onAccent,
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: const StadiumBorder(),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.onSurface,
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.onSurface,
          side: BorderSide(color: colors.borderStrong),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(colors.background),
          surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.subtle,
        side: BorderSide(color: colors.border),
        labelStyle: TextStyle(color: colors.onSurface, fontSize: 12.5),
        shape: StadiumBorder(),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
      }),
    );
  }

  static TextTheme _textTheme(TextTheme base, AppPalette colors) => base.copyWith(
        displaySmall: base.displaySmall?.copyWith(
          fontSize: AppType.heading,
          fontWeight: FontWeight.w600,
          color: colors.onSurface,
          height: 1.25,
        ),
        titleLarge: base.titleLarge?.copyWith(
          fontSize: AppType.title,
          fontWeight: FontWeight.w600,
          color: colors.onSurface,
        ),
        titleMedium: base.titleMedium?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: colors.onSurface,
        ),
        bodyLarge: base.bodyLarge?.copyWith(
          fontSize: AppType.chat,
          height: 1.5,
          color: colors.onSurface,
        ),
        bodyMedium: base.bodyMedium?.copyWith(
          fontSize: 14,
          height: 1.45,
          color: colors.onSurface,
        ),
        bodySmall: base.bodySmall?.copyWith(
          fontSize: AppType.secondary,
          height: 1.45,
          color: colors.muted,
        ),
        labelLarge: base.labelLarge?.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: colors.onSurface,
        ),
        labelMedium: base.labelMedium?.copyWith(
          fontSize: AppType.chatNote,
          fontWeight: FontWeight.w600,
          color: colors.mutedStrong,
        ),
        labelSmall: base.labelSmall?.copyWith(
          fontSize: AppType.caption,
          fontWeight: FontWeight.w600,
          color: colors.muted,
        ),
      );
}
