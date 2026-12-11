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

ThemeData buildWorkbenchTheme(Brightness brightness) {
  final colors = ColorScheme.fromSeed(
    seedColor: const Color(0xFF007A70),
    brightness: brightness,
    contrastLevel: 0.22,
  );
  const radius = BorderRadius.all(Radius.circular(6));
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: colors.surface,
    fontFamily: 'Microsoft YaHei UI',
    focusColor: colors.primary.withValues(alpha: .16),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerHigh,
      border: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: colors.primary, width: 2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: colors.error, width: 2),
      ),
    ),
  );
}

extension WorkbenchColors on BuildContext {
  ColorScheme get workbenchColors => Theme.of(this).colorScheme;

  Color get workbenchWarning => Theme.of(this).brightness == Brightness.dark
      ? const Color(0xFFFFBD85)
      : const Color(0xFF774006);
}
