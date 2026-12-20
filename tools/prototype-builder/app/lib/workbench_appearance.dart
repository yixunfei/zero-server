import 'dart:io';

import 'package:flutter/material.dart';

/// 外观设置单独保存在本机，不进入蓝图、草稿或生成计划。
class WorkbenchAppearanceStore {
  final File file;

  WorkbenchAppearanceStore(Directory root)
    : file = File('${root.path}${Platform.pathSeparator}appearance.txt');

  Future<ThemeMode> load() async {
    try {
      final saved = (await file.readAsString()).trim();
      return ThemeMode.values.firstWhere(
        (mode) => mode.name == saved,
        orElse: () => ThemeMode.system,
      );
    } on FileSystemException {
      return ThemeMode.system;
    }
  }

  Future<void> save(ThemeMode value) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(value.name, flush: true);
  }
}

String appearanceLabel(ThemeMode mode) => switch (mode) {
  ThemeMode.system => '跟随系统',
  ThemeMode.light => '浅色',
  ThemeMode.dark => '深色',
};

// 容器上还会叠加主色文字、状态和小图标，单独保留足够浅或深的底色。
ColorScheme _workbenchPalette(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  Color tone(int light, int night) => Color(dark ? night : light);
  return ColorScheme.fromSeed(
    seedColor: const Color(0xFF007A70),
    brightness: brightness,
    surface: tone(0xFFF4F7FA, 0xFF111821),
    surfaceContainerLowest: tone(0xFFFFFFFF, 0xFF0D131B),
    surfaceContainerLow: tone(0xFFFFFFFF, 0xFF18222E),
    surfaceContainer: tone(0xFFF0F4F8, 0xFF1C2734),
    surfaceContainerHigh: tone(0xFFE9EFF5, 0xFF233040),
    surfaceContainerHighest: tone(0xFFE2EAF1, 0xFF2A394A),
    onSurface: tone(0xFF152638, 0xFFF0F5FC),
    onSurfaceVariant: tone(0xFF405268, 0xFFC4D1E1),
    outline: tone(0xFF65778B, 0xFF90A4BB),
    outlineVariant: tone(0xFFC4D0DB, 0xFF415369),
    primary: tone(0xFF006357, 0xFF74E2CE),
    onPrimary: tone(0xFFFFFFFF, 0xFF003A34),
    primaryContainer: tone(0xFFD3F3EB, 0xFF123F3D),
    onPrimaryContainer: tone(0xFF004A40, 0xFFADFFEE),
    secondary: tone(0xFF184F99, 0xFFA5CAFF),
    onSecondary: tone(0xFFFFFFFF, 0xFF082F5E),
    secondaryContainer: tone(0xFFDCEBFF, 0xFF17365D),
    onSecondaryContainer: tone(0xFF103D79, 0xFFD8E9FF),
    tertiary: tone(0xFF68399A, 0xFFD9BBFF),
    tertiaryContainer: tone(0xFFEFE4FF, 0xFF42295F),
    onTertiaryContainer: tone(0xFF47216F, 0xFFF2E7FF),
    error: tone(0xFFAC1D2A, 0xFFFFAFB5),
    onError: tone(0xFFFFFFFF, 0xFF570916),
    errorContainer: tone(0xFFFFE9EB, 0xFF50202B),
    onErrorContainer: tone(0xFF881521, 0xFFFFDADD),
  );
}

ThemeData buildWorkbenchTheme(Brightness brightness) {
  final colors = _workbenchPalette(brightness);
  final disabled = colors.brightness == Brightness.light
      ? const Color(0xFF586779)
      : const Color(0xFFACBACB);
  const buttonText = WidgetStatePropertyAll(
    TextStyle(
      fontFamily: 'Microsoft YaHei UI',
      fontSize: 14,
      fontWeight: FontWeight.w600,
    ),
  );
  final buttonShape = WidgetStatePropertyAll(
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
  );
  final inactiveText = WidgetStateProperty.resolveWith<Color?>(
    (states) => states.contains(WidgetState.disabled) ? disabled : null,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: colors.surface,
    fontFamily: 'Microsoft YaHei UI',
    focusColor: colors.primary.withValues(alpha: .16),
    inputDecorationTheme: _inputs(colors, disabled),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      barrierColor: const Color(0x9909192A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      titleTextStyle: TextStyle(
        fontFamily: 'Microsoft YaHei UI',
        fontSize: 21,
        fontWeight: FontWeight.w700,
        color: colors.onSurface,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        shape: buttonShape,
        textStyle: buttonText,
        foregroundColor: inactiveText,
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? colors.surfaceContainerHighest
              : null,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        shape: buttonShape,
        textStyle: buttonText,
        foregroundColor: inactiveText,
        side: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return BorderSide(color: colors.outlineVariant);
          }
          final focus = states.contains(WidgetState.focused);
          return BorderSide(
            color: focus || states.contains(WidgetState.hovered)
                ? colors.primary
                : colors.outline,
            width: focus ? 2 : 1,
          );
        }),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        textStyle: buttonText,
        shape: buttonShape,
        foregroundColor: inactiveText,
      ),
    ),
    chipTheme: _chips(colors),
    popupMenuTheme: PopupMenuThemeData(
      color: colors.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
  );
}

OutlineInputBorder _outline(Color color, [double width = 1]) =>
    OutlineInputBorder(
      borderRadius: const BorderRadius.all(Radius.circular(7)),
      borderSide: BorderSide(color: color, width: width),
    );

InputDecorationThemeData _inputs(ColorScheme colors, Color disabled) {
  final label = WidgetStateTextStyle.resolveWith(
    (states) => TextStyle(
      color: states.contains(WidgetState.disabled)
          ? disabled
          : states.contains(WidgetState.error)
          ? colors.error
          : states.contains(WidgetState.focused)
          ? colors.primary
          : colors.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    ),
  );
  return InputDecorationThemeData(
    filled: true,
    fillColor: WidgetStateColor.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? colors.surfaceContainerHighest
          : colors.surfaceContainerLow,
    ),
    hoverColor: colors.primary.withValues(alpha: .05),
    labelStyle: label,
    floatingLabelStyle: label,
    hintStyle: TextStyle(color: colors.onSurfaceVariant),
    helperStyle: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
    errorStyle: TextStyle(
      color: colors.error,
      fontSize: 12,
      fontWeight: FontWeight.w600,
    ),
    errorMaxLines: 3,
    border: _outline(colors.outline),
    enabledBorder: _outline(colors.outline),
    disabledBorder: _outline(colors.outlineVariant),
    focusedBorder: _outline(colors.primary, 2),
    errorBorder: _outline(colors.error, 1.5),
    focusedErrorBorder: _outline(colors.error, 2),
  );
}

ChipThemeData _chips(ColorScheme colors) => ChipThemeData(
  backgroundColor: colors.surfaceContainerLow,
  selectedColor: colors.primaryContainer,
  secondarySelectedColor: colors.primaryContainer,
  checkmarkColor: colors.primary,
  labelStyle: TextStyle(
    fontFamily: 'Microsoft YaHei UI',
    fontSize: 14,
    color: colors.onSurface,
    fontWeight: FontWeight.w500,
  ),
  side: WidgetStateBorderSide.resolveWith((states) {
    if (states.contains(WidgetState.disabled)) {
      return BorderSide(color: colors.outlineVariant);
    }
    if (states.contains(WidgetState.focused)) {
      return BorderSide(color: colors.secondary, width: 2);
    }
    return states.contains(WidgetState.selected)
        ? BorderSide(color: colors.primary, width: 1.5)
        : BorderSide(color: colors.outline);
  }),
);

extension WorkbenchColors on BuildContext {
  ColorScheme get workbenchColors => Theme.of(this).colorScheme;

  Color get workbenchWarning => Theme.of(this).brightness == Brightness.dark
      ? const Color(0xFFFFBD85)
      : const Color(0xFF774006);

  Color get workbenchPending => Theme.of(this).brightness == Brightness.dark
      ? const Color(0xFF422F1A)
      : const Color(0xFFFFF5DA);
}
