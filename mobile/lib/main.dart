import 'package:material_ui/material_ui.dart';

import 'app/online.dart';
import 'design/theme.dart';

void main() => runApp(const HejialiApp());

class HejialiApp extends StatelessWidget {
  const HejialiApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '合家里',
    debugShowCheckedModeBanner: false,
    theme: familyTheme(),
    darkTheme: familyTheme(dark: true),
    home: const Online(),
  );
}
