import 'domain/table.dart';

import 'package:material_ui/material_ui.dart';

import 'app/home.dart';
import 'design/theme.dart';

void main() => runApp(const HejialiApp());

class HejialiApp extends StatelessWidget {
  const HejialiApp({super.key, this.clock = chinaNow});
  final DateTime Function() clock;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '合家里',
    debugShowCheckedModeBanner: false,
    theme: familyTheme(),
    home: Home(clock: clock),
  );
}
