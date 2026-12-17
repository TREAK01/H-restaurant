import 'app/pictures.dart';

import 'dart:io';

import 'package:flutter/services.dart';

import 'data/archive.dart';
import 'domain/table.dart';

import 'package:material_ui/material_ui.dart';

import 'app/home.dart';
import 'design/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Archive? archive;
  try {
    final path = await const MethodChannel('hejiali/local')
        .invokeMethod<String>('directory');
    if (path != null) archive = Archive(Directory(path));
  } on Exception {
    archive = null;
  }
  runApp(HejialiApp(archive: archive));
}

class HejialiApp extends StatelessWidget {
  const HejialiApp({super.key, this.clock = chinaNow, this.archive});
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
