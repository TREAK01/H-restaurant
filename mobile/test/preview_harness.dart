// Isolated regression fixture. Never imported by the app.
import 'package:material_ui/material_ui.dart';
import 'package:hejiali/app/pictures.dart';
import 'package:hejiali/data/archive.dart';
import 'package:hejiali/domain/table.dart';
import 'package:hejiali/app/home.dart';
import 'package:hejiali/design/theme.dart';

class PreviewHarness extends StatelessWidget {
  const PreviewHarness({super.key, this.clock = chinaNow, this.archive});
  final Archive? archive;
  final DateTime Function() clock;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '合家里',
    builder: (_, child) => Pictures(archive: archive, child: child!),
    debugShowCheckedModeBanner: false,
    theme: familyTheme(),
    darkTheme: familyTheme(dark: true),
    home: Home(clock: clock, archive: archive),
  );
}
