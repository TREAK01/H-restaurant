import 'package:material_ui/material_ui.dart';

ThemeData familyTheme() {
  const paper = Color(0xfffffaf2);
  const ink = Color(0xff2b1d14);
  final colors = ColorScheme.fromSeed(seedColor: const Color(0xffb0522b))
      .copyWith(
        primary: const Color(0xffa74520),
        secondary: const Color(0xff50683f),
        surface: paper,
        onSurface: ink,
      );
  return ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: const Color(0xfff6efe5),
    appBarTheme: const AppBarTheme(
      backgroundColor: paper,
      centerTitle: false,
      foregroundColor: ink,
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: paper,
      indicatorColor: Color(0xfff6dfd0),
    ),
  );
}
