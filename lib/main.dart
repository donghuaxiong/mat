import 'dart:async';

import 'dart:io';

import 'package:flutter/material.dart';

import 'core/models.dart';
import 'core/workspace.dart';
import 'platform/photo_platform.dart';
import 'ui/desk_theme.dart';
import 'ui/workbench.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final work = Workspace(createPhotoPlatform());
  runApp(LuokuanApp(work: work));
  unawaited(work.restore());
}

class LuokuanApp extends StatelessWidget {
  const LuokuanApp({
    super.key,
    required this.work,
    this.systemIntegration = true,
  });
  final Workspace work;
  final bool systemIntegration;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: work,
    builder: (context, _) => MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Mat',
      theme: const DeskColors(false).theme,
      darkTheme: const DeskColors(true).theme,
      // Phones follow the reference app's dark canvas regardless of the
      // desktop preference; the mobile pages are designed on near-black.
      themeMode: Platform.isAndroid || Platform.isIOS
          ? ThemeMode.dark
          : switch (work.appearance) {
              Appearance.system => ThemeMode.system,
              Appearance.light => ThemeMode.light,
              Appearance.dark => ThemeMode.dark,
            },
      themeAnimationDuration: Duration.zero,
      home: Workbench(work: work, systemIntegration: systemIntegration),
    ),
  );
}
