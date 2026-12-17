import 'package:material_ui/material_ui.dart';

ThemeData familyTheme({bool dark = false}) {
  final ink = Color(dark ? 0xfffff1e0 : 0xff2b1d14);
  final paper = Color(dark ? 0xff322720 : 0xfffffaf2);
  final accent = Color(dark ? 0xffffb28e : 0xffa34420);
  final line = Color(dark ? 0xff594637 : 0xffe7d9c8);
  final wash = Color(dark ? 0xff44352b : 0xfff3e9db);
  final leaf = Color(dark ? 0xffbad799 : 0xff486338);
  final colors =
      ColorScheme.fromSeed(
        seedColor: const Color(0xffb0522b),
        brightness: dark ? Brightness.dark : Brightness.light,
      ).copyWith(
        primary: accent,
        secondary: leaf,
        surface: paper,
        onSurface: ink,
        outlineVariant: line,
        outline: Color(dark ? 0xffb49c87 : 0xff927761),
        onSurfaceVariant: Color(dark ? 0xffdbc7b2 : 0xff705a49),
        surfaceContainerLow: paper,
        surfaceContainerHighest: wash,
        surfaceContainer: wash,
        primaryContainer: Color(dark ? 0xff66351f : 0xfff8dfce),
        onPrimaryContainer: accent,
        secondaryContainer: Color(dark ? 0xff354630 : 0xffe6ecd9),
        onSecondaryContainer: leaf,
      );
  final type = ThemeData(brightness: colors.brightness).textTheme
      .apply(bodyColor: ink, displayColor: ink);
  final outline = OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: line),
  );
  return ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: Color(dark ? 0xff211a16 : 0xfff6efe5),
    textTheme: type.copyWith(
      titleLarge: TextStyle(
        color: ink,
        fontSize: 21,
        fontWeight: FontWeight.w700,
      ),
      titleMedium: TextStyle(
        color: ink,
        fontSize: 17,
        height: 1.35,
        fontWeight: FontWeight.w600,
      ),
      bodyMedium: TextStyle(color: ink, fontSize: 15, height: 1.48),
      labelLarge: TextStyle(
        color: ink,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: paper,
      scrolledUnderElevation: 0,
      centerTitle: false,
      foregroundColor: ink,
      titleTextStyle: TextStyle(
        fontFamily: "Roboto",
        color: ink,
        fontWeight: FontWeight.w700,
        fontSize: 22,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      elevation: 0,
      backgroundColor: paper,
      indicatorColor: colors.primaryContainer,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          size: 23,
          color: s.contains(WidgetState.selected)
              ? accent
              : colors.onSurfaceVariant,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: s.contains(WidgetState.selected)
              ? accent
              : colors.onSurfaceVariant,
        ),
      ),
    ),
    cardTheme: CardThemeData(
      color: paper,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: line),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      backgroundColor: paper,
      selectedColor: colors.secondaryContainer,
      side: BorderSide(color: line),
      labelStyle: TextStyle(
        fontFamily: "Roboto",
        color: ink,
        fontSize: 14,
        fontWeight: FontWeight.w500,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 44),
        padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 10),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        side: BorderSide(color: line),
        minimumSize: const Size(48, 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: paper,
      border: outline,
      enabledBorder: outline,
      focusedBorder: outline.copyWith(
        borderSide: BorderSide(color: accent, width: 2),
      ),
      contentPadding: const EdgeInsets.all(14),
    ),
    dividerTheme: DividerThemeData(color: line, thickness: 1, space: 20),
    expansionTileTheme: ExpansionTileThemeData(
      shape: const Border(),
      collapsedShape: const Border(),
      iconColor: accent,
    ),
  );
}

Duration motion(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: ms);

class PageArrival extends StatelessWidget {
  const PageArrival({super.key, required this.child, required this.forward});
  final Widget child;
  final bool forward;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: motion(context, 285),
    curve: const Cubic(.2, .8, .2, 1),
    child: child,
    builder: (_, v, w) => Opacity(
      opacity: v,
      child: Transform.translate(
        offset: Offset((forward ? 38 : -38) * (1 - v), 0),
        child: w,
      ),
    ),
  );
}

class Dock extends StatelessWidget {
  const Dock(this.child, {super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(10, 7, 10, 6),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      border: Border.symmetric(
        horizontal: BorderSide(color: Theme.of(context).dividerTheme.color!),
      ),
    ),
    child: child,
  );
}
