import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:acore/acore.dart' hide Container;
import 'package:whph/presentation/ui/shared/constants/app_theme.dart';
import 'package:whph/presentation/ui/shared/services/theme_service/page_padding_theme.dart';

/// Builds ThemeData aligned with the Editorial Warm Paper (Style C) design system.
/// Guarantees uniform stationery surfaces, crisp hairline rules, high-contrast typography,
/// and zero Material 3 default lavender surfaceTint leakage across dialogs, popups, and pickers.
class ThemeDataBuilder {
  final bool isDark;
  final Color primaryColor;
  final double densityMultiplier;
  final Color surface0;
  final Color surface1;
  final Color surface2;
  final Color surface3;
  final Color textColor;
  final Color secondaryTextColor;
  final Color lightTextColor;
  final Color dividerColor;
  final Color barrierColor;

  const ThemeDataBuilder({
    required this.isDark,
    required this.primaryColor,
    required this.densityMultiplier,
    required this.surface0,
    required this.surface1,
    required this.surface2,
    required this.surface3,
    required this.textColor,
    required this.secondaryTextColor,
    required this.lightTextColor,
    required this.dividerColor,
    required this.barrierColor,
  });

  Color get _pineAccent => isDark ? const Color(0xFF52A67A) : const Color(0xFF2F6F4E);
  Color get _warmShadow => isDark ? Colors.transparent : const Color(0x14443422);

  ThemeData build(ColorScheme colorScheme) {
    return ThemeData(
      useMaterial3: true,
      brightness: isDark ? Brightness.dark : Brightness.light,
      colorScheme: colorScheme,
      primaryColor: primaryColor,
      fontFamilyFallback: AppTheme.fontFamilyFallback,
      scaffoldBackgroundColor: surface0,
      canvasColor: surface0,
      cardColor: surface1,
      highlightColor: surface3,
      splashColor: primaryColor.withValues(alpha: 0.10),
      cardTheme: _buildCardTheme(),
      textTheme: _buildTextTheme(),
      inputDecorationTheme: _buildInputDecorationTheme(),
      checkboxTheme: _buildCheckboxTheme(),
      dropdownMenuTheme: _buildDropdownMenuTheme(),
      popupMenuTheme: _buildPopupMenuTheme(),
      dividerTheme: _buildDividerTheme(),
      chipTheme: _buildChipTheme(),
      expansionTileTheme: _buildExpansionTileTheme(),
      switchTheme: _buildSwitchTheme(),
      dialogTheme: _buildDialogTheme(),
      bottomSheetTheme: _buildBottomSheetTheme(),
      datePickerTheme: _buildDatePickerTheme(colorScheme),
      timePickerTheme: _buildTimePickerTheme(colorScheme),
      snackBarTheme: _buildSnackBarTheme(),
      floatingActionButtonTheme: _buildFabTheme(),
      filledButtonTheme: _buildFilledButtonTheme(),
      elevatedButtonTheme: _buildElevatedButtonTheme(),
      outlinedButtonTheme: _buildOutlinedButtonTheme(),
      textButtonTheme: _buildTextButtonTheme(),
      appBarTheme: _buildAppBarTheme(),
      listTileTheme: _buildListTileTheme(),
      bottomNavigationBarTheme: _buildBottomNavigationBarTheme(),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
        },
      ),
      extensions: [
        _buildPagePaddingTheme(),
      ],
    );
  }

  CardThemeData _buildCardTheme() {
    return CardThemeData(
      color: surface1,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14.0),
        side: BorderSide(color: dividerColor, width: 1.0),
      ),
      clipBehavior: Clip.antiAlias,
      elevation: isDark ? 0 : 0.8,
      shadowColor: _warmShadow,
      margin: EdgeInsets.zero,
    );
  }

  TextTheme _buildTextTheme() {
    return TextTheme(
      bodySmall: TextStyle(color: textColor, fontSize: 12.0 * densityMultiplier, height: 1.45),
      bodyMedium: TextStyle(color: textColor, fontSize: 14.0 * densityMultiplier, height: 1.48),
      bodyLarge:
          TextStyle(color: textColor, fontSize: 15.5 * densityMultiplier, height: 1.45, fontWeight: FontWeight.w500),
      titleSmall:
          TextStyle(color: textColor, fontSize: 13.5 * densityMultiplier, fontWeight: FontWeight.w700, height: 1.3),
      titleMedium:
          TextStyle(color: textColor, fontSize: 15.5 * densityMultiplier, fontWeight: FontWeight.w700, height: 1.3),
      titleLarge:
          TextStyle(color: textColor, fontSize: 19.0 * densityMultiplier, fontWeight: FontWeight.w700, height: 1.25),
      headlineSmall:
          TextStyle(color: textColor, fontSize: 17.0 * densityMultiplier, fontWeight: FontWeight.w700, height: 1.28),
      headlineMedium:
          TextStyle(color: textColor, fontSize: 21.0 * densityMultiplier, fontWeight: FontWeight.w800, height: 1.22),
      headlineLarge:
          TextStyle(color: textColor, fontSize: 28.0 * densityMultiplier, fontWeight: FontWeight.w800, height: 1.15),
      displaySmall: TextStyle(color: textColor, fontSize: 16.0 * densityMultiplier, fontWeight: FontWeight.bold),
      displayLarge:
          TextStyle(color: textColor, fontSize: 48.0 * densityMultiplier, fontWeight: FontWeight.w800, height: 1.1),
      labelSmall: TextStyle(color: secondaryTextColor, fontSize: 11.0 * densityMultiplier, fontWeight: FontWeight.w600),
      labelMedium:
          TextStyle(color: secondaryTextColor, fontSize: 12.0 * densityMultiplier, fontWeight: FontWeight.w600),
      labelLarge: TextStyle(color: secondaryTextColor, fontSize: 13.5 * densityMultiplier, fontWeight: FontWeight.w600),
    );
  }

  InputDecorationTheme _buildInputDecorationTheme() {
    // Distinct warm linen fill + hairline border prevents invisible TextFields inside paper dialogs
    return InputDecorationTheme(
      border: _buildInputBorder(dividerColor, 1.0),
      enabledBorder: _buildInputBorder(dividerColor, 1.0),
      focusedBorder: _buildInputBorder(primaryColor, 1.8),
      disabledBorder: _buildInputBorder(dividerColor.withValues(alpha: 0.45), 1.0),
      errorBorder: _buildInputBorder(const Color(0xFFC84332), 1.2),
      focusedErrorBorder: _buildInputBorder(const Color(0xFFC84332), 1.8),
      filled: true,
      fillColor: surface2,
      labelStyle: TextStyle(color: secondaryTextColor, fontSize: 14.0 * densityMultiplier, height: 1.4),
      hintStyle: TextStyle(color: secondaryTextColor.withValues(alpha: 0.72), fontSize: 14.0 * densityMultiplier),
      contentPadding: EdgeInsets.symmetric(horizontal: 14.0 * densityMultiplier, vertical: 11.0 * densityMultiplier),
    );
  }

  OutlineInputBorder _buildInputBorder(Color color, double width) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(11.0),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  CheckboxThemeData _buildCheckboxTheme() {
    return CheckboxThemeData(
      checkColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return lightTextColor;
        }
        return lightTextColor;
      }),
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return _pineAccent;
        return Colors.transparent;
      }),
      side: WidgetStateBorderSide.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return BorderSide.none;
        return BorderSide(color: isDark ? const Color(0xFF7C7062) : const Color(0xFFB5A895), width: 1.8);
      }),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5.0)),
    );
  }

  DropdownMenuThemeData _buildDropdownMenuTheme() {
    return DropdownMenuThemeData(
      textStyle: TextStyle(color: textColor, fontSize: 14.0 * densityMultiplier, height: 1.45),
      menuStyle: MenuStyle(
        backgroundColor: WidgetStateProperty.all(surface1),
        surfaceTintColor: WidgetStateProperty.all(Colors.transparent),
        elevation: WidgetStateProperty.all(isDark ? 2 : 5),
        shadowColor: WidgetStateProperty.all(_warmShadow),
        shape: WidgetStateProperty.all(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12.0),
            side: BorderSide(color: dividerColor, width: 1.0),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 12.0 * densityMultiplier, vertical: 8.0 * densityMultiplier),
        border: _buildInputBorder(dividerColor, 1.0),
        enabledBorder: _buildInputBorder(dividerColor, 1.0),
        focusedBorder: _buildInputBorder(primaryColor, 1.8),
        disabledBorder: _buildInputBorder(dividerColor.withValues(alpha: 0.45), 1.0),
        filled: true,
        fillColor: surface2,
      ),
    );
  }

  PopupMenuThemeData _buildPopupMenuTheme() {
    return PopupMenuThemeData(
      color: surface1,
      surfaceTintColor: Colors.transparent,
      elevation: isDark ? 2 : 6,
      shadowColor: _warmShadow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12.0),
        side: BorderSide(color: dividerColor, width: 1.0),
      ),
      textStyle: TextStyle(color: textColor, fontSize: 14.0 * densityMultiplier, fontWeight: FontWeight.w500),
    );
  }

  DividerThemeData _buildDividerTheme() {
    return DividerThemeData(color: dividerColor, thickness: 1, space: 1);
  }

  ChipThemeData _buildChipTheme() {
    return ChipThemeData(
      labelPadding: EdgeInsets.symmetric(horizontal: 6.0 * densityMultiplier, vertical: 2.0 * densityMultiplier),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9.0)),
      side: BorderSide(color: dividerColor, width: 1.0),
      backgroundColor: surface1,
      selectedColor: _pineAccent,
      checkmarkColor: lightTextColor,
      surfaceTintColor: Colors.transparent,
      labelStyle: TextStyle(color: textColor, fontSize: 12.5 * densityMultiplier, fontWeight: FontWeight.w600),
      secondaryLabelStyle: TextStyle(color: lightTextColor, fontSize: 12.5 * densityMultiplier, fontWeight: FontWeight.w600),
      padding: EdgeInsets.symmetric(horizontal: 10.0 * densityMultiplier, vertical: 6.0 * densityMultiplier),
    );
  }

  ExpansionTileThemeData _buildExpansionTileTheme() {
    return ExpansionTileThemeData(
      iconColor: textColor,
      textColor: textColor,
      backgroundColor: surface1,
      collapsedBackgroundColor: surface1,
      collapsedIconColor: secondaryTextColor,
      collapsedTextColor: textColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14.0),
        side: BorderSide(color: dividerColor, width: 1.0),
      ),
      collapsedShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14.0),
        side: BorderSide(color: dividerColor, width: 1.0),
      ),
    );
  }

  SwitchThemeData _buildSwitchTheme() {
    return SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return _pineAccent;
        return surface3;
      }),
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return lightTextColor;
        return isDark ? const Color(0xFFD9CFC2) : const Color(0xFFFFFDF8);
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return Colors.transparent;
        return dividerColor;
      }),
    );
  }

  DialogThemeData _buildDialogTheme() {
    return DialogThemeData(
      barrierColor: barrierColor,
      backgroundColor: surface1,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16.0),
        side: BorderSide(color: dividerColor, width: 1.0),
      ),
      elevation: isDark ? 2 : 8,
      shadowColor: _warmShadow,
      titleTextStyle: TextStyle(color: textColor, fontSize: 19.0, fontWeight: FontWeight.w700),
      contentTextStyle: TextStyle(color: textColor, fontSize: 14.0, height: 1.5),
    );
  }

  BottomSheetThemeData _buildBottomSheetTheme() {
    return BottomSheetThemeData(
      backgroundColor: surface1,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20.0)),
        side: BorderSide(color: dividerColor, width: 1.0),
      ),
      clipBehavior: Clip.antiAlias,
      showDragHandle: true,
      dragHandleColor: dividerColor,
      modalBarrierColor: barrierColor,
      elevation: isDark ? 2 : 8,
      shadowColor: _warmShadow,
      constraints: const BoxConstraints(maxWidth: 0.9 * 768.0),
    );
  }

  DatePickerThemeData _buildDatePickerTheme(ColorScheme colorScheme) {
    return DatePickerThemeData(
      backgroundColor: surface1,
      surfaceTintColor: Colors.transparent,
      headerBackgroundColor: surface2,
      headerForegroundColor: textColor,
      dividerColor: dividerColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16.0),
        side: BorderSide(color: dividerColor, width: 1.0),
      ),
    );
  }

  TimePickerThemeData _buildTimePickerTheme(ColorScheme colorScheme) {
    return TimePickerThemeData(
      backgroundColor: surface1,
      dialBackgroundColor: surface2,
      hourMinuteColor: surface2,
      hourMinuteTextColor: textColor,
      entryModeIconColor: primaryColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16.0),
        side: BorderSide(color: dividerColor, width: 1.0),
      ),
    );
  }

  SnackBarThemeData _buildSnackBarTheme() {
    return SnackBarThemeData(
      backgroundColor: isDark ? surface2 : const Color(0xFF1F1D1A),
      contentTextStyle: TextStyle(
        color: isDark ? textColor : const Color(0xFFFFFDF8),
        fontSize: 13.0,
        fontWeight: FontWeight.w500,
      ),
      actionTextColor: const Color(0xFFE5BC73),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)),
    );
  }

  FloatingActionButtonThemeData _buildFabTheme() {
    return FloatingActionButtonThemeData(
      backgroundColor: primaryColor,
      foregroundColor: lightTextColor,
      elevation: isDark ? 2 : 4,
      highlightElevation: isDark ? 4 : 6,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14.0)),
    );
  }

  FilledButtonThemeData _buildFilledButtonTheme() {
    return FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return surface3;
          return primaryColor;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return secondaryTextColor;
          return ColorContrastHelper.getContrastingTextColor(primaryColor);
        }),
        padding: WidgetStateProperty.all(
          EdgeInsets.symmetric(horizontal: 16.0 * densityMultiplier, vertical: 11.0 * densityMultiplier),
        ),
        shape: WidgetStateProperty.all(RoundedRectangleBorder(borderRadius: BorderRadius.circular(11.0))),
        textStyle: WidgetStateProperty.all(
          TextStyle(fontSize: 15.0 * densityMultiplier, fontWeight: FontWeight.w700, letterSpacing: 0.3),
        ),
        elevation: WidgetStateProperty.all(0),
      ),
    );
  }

  ElevatedButtonThemeData _buildElevatedButtonTheme() {
    return ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        backgroundColor: primaryColor,
        foregroundColor: lightTextColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11.0)),
        padding: EdgeInsets.symmetric(horizontal: 16.0 * densityMultiplier, vertical: 11.0 * densityMultiplier),
      ),
    );
  }

  OutlinedButtonThemeData _buildOutlinedButtonTheme() {
    return OutlinedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.all(surface1),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return secondaryTextColor;
          return primaryColor;
        }),
        side: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return BorderSide(color: dividerColor.withValues(alpha: 0.5), width: 1.0);
          }
          return BorderSide(color: primaryColor.withValues(alpha: 0.75), width: 1.2);
        }),
        padding: WidgetStateProperty.all(
          EdgeInsets.symmetric(horizontal: 16.0 * densityMultiplier, vertical: 11.0 * densityMultiplier),
        ),
        shape: WidgetStateProperty.all(RoundedRectangleBorder(borderRadius: BorderRadius.circular(11.0))),
        textStyle: WidgetStateProperty.all(
          TextStyle(fontSize: 15.0 * densityMultiplier, fontWeight: FontWeight.w600, letterSpacing: 0.3),
        ),
      ),
    );
  }

  TextButtonThemeData _buildTextButtonTheme() {
    return TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return secondaryTextColor;
          return primaryColor;
        }),
        padding: WidgetStateProperty.all(
          EdgeInsets.symmetric(horizontal: 14.0 * densityMultiplier, vertical: 10.0 * densityMultiplier),
        ),
        shape: WidgetStateProperty.all(RoundedRectangleBorder(borderRadius: BorderRadius.circular(10.0))),
        textStyle: WidgetStateProperty.all(
          TextStyle(fontSize: 14.5 * densityMultiplier, fontWeight: FontWeight.w700, letterSpacing: 0.2),
        ),
      ),
    );
  }

  AppBarTheme _buildAppBarTheme() {
    return AppBarTheme(
      backgroundColor: surface0,
      foregroundColor: textColor,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      shape: Border(bottom: BorderSide(color: dividerColor, width: 1.0)),
      // Explicit system overlay style prevents light status bar icons turning white/invisible on warm paper
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: surface1,
        systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        systemNavigationBarDividerColor: dividerColor,
      ),
      titleTextStyle: TextStyle(color: textColor, fontSize: 20.0 * densityMultiplier, fontWeight: FontWeight.w800),
      iconTheme: IconThemeData(color: textColor),
      actionsIconTheme: IconThemeData(color: textColor),
      actionsPadding: EdgeInsets.only(right: AppTheme.sizeXSmall * densityMultiplier),
    );
  }

  ListTileThemeData _buildListTileTheme() {
    return ListTileThemeData(
      tileColor: Colors.transparent,
      selectedTileColor: primaryColor.withValues(alpha: 0.10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)),
      contentPadding: EdgeInsets.symmetric(horizontal: 14.0 * densityMultiplier, vertical: 6.0 * densityMultiplier),
      titleTextStyle: TextStyle(color: textColor, fontSize: 15.0 * densityMultiplier, fontWeight: FontWeight.w600),
      subtitleTextStyle: TextStyle(color: secondaryTextColor, fontSize: 12.5 * densityMultiplier),
      leadingAndTrailingTextStyle: TextStyle(color: secondaryTextColor, fontSize: 13.0 * densityMultiplier),
    );
  }

  BottomNavigationBarThemeData _buildBottomNavigationBarTheme() {
    return BottomNavigationBarThemeData(
      backgroundColor: surface1,
      selectedItemColor: primaryColor,
      unselectedItemColor: secondaryTextColor,
      selectedLabelStyle: const TextStyle(fontSize: 11.0, fontWeight: FontWeight.w700),
      unselectedLabelStyle: const TextStyle(fontSize: 11.0, fontWeight: FontWeight.w500),
      elevation: 0,
      type: BottomNavigationBarType.fixed,
      showSelectedLabels: true,
      showUnselectedLabels: true,
    );
  }

  PagePaddingTheme _buildPagePaddingTheme() {
    return PagePaddingTheme(
      horizontal: AppTheme.sizeMedium * densityMultiplier,
      vertical: AppTheme.sizeSmall * densityMultiplier,
    );
  }
}
