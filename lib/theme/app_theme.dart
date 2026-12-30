import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

abstract final class AppColors {
  static const Color background = Color(0xFFEDECE9);
  static const Color sidebar = Color(0xFFE9E8E5);
  static const Color subtle = Color(0xFFE4E3DF);
  static const Color subtleStrong = Color(0xFFDCDAD5);
  static const Color border = Color(0xFFD5D3CD);
  static const Color borderStrong = Color(0xFFADA9A1);

  static const Color onSurface = Color(0xFF292825);
  static const Color muted = Color(0xFF696762);
  static const Color mutedStrong = Color(0xFF595752);

  static const Color accent = Color(0xFF292825);
  static const Color onAccent = Color(0xFFEDECE9);
  static const Color error = Color(0xFFD92D20);
  static const Color errorSurface = Color(0xFFFDF1F0);
  static const Color warning = Color(0xFFB45309);
  static const Color warningSurface = Color(0xFFFEF6EC);
  static const Color codeBackground = Color(0xFFE2E1DD);
}

class AppPalette {
  const AppPalette(this.dark);
  final bool dark;
  static AppPalette of(BuildContext context) => AppPalette(Theme.of(context).brightness == Brightness.dark);

  Color get panel => dark ? const Color(0xff272727) : const Color(0xfff6f5f2);
  Color get rim => dark ? const Color(0x19ffffff) : const Color(0xbaffffff);

  LinearGradient get backdrop => LinearGradient(
    begin: const Alignment(-0.75, -1),
    end: const Alignment(0.15, 1),
    stops: const [0, .48, 1],
    colors: dark
        ? const [Color(0xff474746), Color(0xff242424), Color(0xff161616)]
        : const [Color(0xfffcfbf8), Color(0xffefeeeb), Color(0xffe6e5e2)],
  );

  BoxDecoration raised({double radius = 20, bool circle = false}) => BoxDecoration(
    shape: circle ? BoxShape.circle : BoxShape.rectangle,
    borderRadius: circle ? null : BorderRadius.circular(radius),
    border: Border.all(color: rim, width: .7),
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: dark
          ? const [Color(0xff393938), Color(0xff252525)]
          : const [Color(0xfffdfcf9), Color(0xffeeedea)],
    ),
    boxShadow: [
      BoxShadow(color: dark ? const Color(0x60000000) : const Color(0x25857f73),
          offset: const Offset(3, 5), blurRadius: 11),
      BoxShadow(color: dark ? const Color(0x0fffffff) : const Color(0xb3ffffff),
          offset: const Offset(-2, -2), blurRadius: 6),
    ],
  );

  Color get background => dark ? const Color(0xff171717) : AppColors.background;
  Color get sidebar => dark ? const Color(0xff202020) : AppColors.sidebar;
  Color get subtle => dark ? const Color(0xff292929) : AppColors.subtle;
  Color get subtleStrong => dark ? const Color(0xff363635) : AppColors.subtleStrong;
  Color get border => dark ? const Color(0xff464644) : AppColors.border;
  Color get borderStrong => dark ? const Color(0xff777570) : AppColors.borderStrong;
  Color get onSurface => dark ? const Color(0xfff2f0eb) : AppColors.onSurface;
  Color get muted => dark ? const Color(0xffbab8b3) : AppColors.muted;
  Color get mutedStrong => dark ? const Color(0xffd4d1ca) : AppColors.mutedStrong;
  Color get accent => dark ? const Color(0xffe6e2da) : AppColors.accent;
  Color get onAccent => dark ? const Color(0xff171717) : AppColors.onAccent;
  Color get error => dark ? const Color(0xffff938c) : AppColors.error;
  Color get errorSurface => dark ? const Color(0xff422627) : AppColors.errorSurface;
  Color get warning => dark ? const Color(0xffffc373) : AppColors.warning;
  Color get warningSurface => dark ? const Color(0xff3b3225) : AppColors.warningSurface;
  Color get codeBackground => dark ? const Color(0xff1d1d1d) : AppColors.codeBackground;
}

class AppBackdrop extends StatelessWidget {
  const AppBackdrop({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(gradient: AppPalette.of(context).backdrop),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

class SurfacePanel extends StatelessWidget {
  const SurfacePanel({required this.child, this.margin = EdgeInsets.zero, super.key});
  final Widget child;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) => Container(
    margin: margin,
    decoration: AppPalette.of(context).raised(),
    child: Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );
}

class RoundControl extends StatelessWidget {
  const RoundControl({required this.tooltip, required this.onPressed, required this.icon, super.key});
  final String tooltip;
  final VoidCallback? onPressed;
  final Widget icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: AppPalette.of(context).raised(circle: true),
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: icon,
      style: IconButton.styleFrom(minimumSize: const Size.square(40), disabledForegroundColor: AppPalette.of(context).muted),
    ),
  );
}

abstract final class AppMetrics {
  static const double bubbleRadius = 22.0;
  static const double userBubbleMaxWidth = 620.0;
  static const double assistantMaxWidth = 780.0;
  static const double composerRadius = 24.0;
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
      surfaceContainer: colors.panel,
      surfaceContainerLow: colors.panel,
      surfaceContainerHigh: colors.panel,
      surfaceTint: Colors.transparent,
      tertiary: colors.accent,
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
        backgroundColor: Colors.transparent,
        foregroundColor: colors.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        titleTextStyle: TextStyle(
          fontFamily: 'GoogleSans',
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
        color: colors.panel,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppMetrics.cardRadius),
          side: BorderSide(color: colors.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(24))),
        titleTextStyle: TextStyle(
          fontFamily: 'GoogleSans',
          color: colors.onSurface,
          fontSize: AppType.title,
          fontWeight: FontWeight.w600,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.panel,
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
        trackHeight: 3,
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
        color: colors.panel,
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
          textStyle: const TextStyle(fontFamily: 'GoogleSans', fontWeight: FontWeight.w600, fontSize: 14.5),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: const StadiumBorder(),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.onSurface,
          textStyle: const TextStyle(fontFamily: 'GoogleSans', fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.onSurface,
          side: BorderSide(color: colors.borderStrong),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontFamily: 'GoogleSans', fontWeight: FontWeight.w600, fontSize: 14.5),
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
