import 'package:flutter/material.dart';

import 'data/local_vault.dart';
import 'data/repository.dart';
import 'platform/bridge.dart';
import 'theme/app_theme.dart';
import 'ui/shell.dart';

class SmartDocsApp extends StatefulWidget {
  const SmartDocsApp({super.key, this.bridge, this.startInDemo = false});

  /// Defaults to the platform's own bridge (the browser on web).
  final PlatformBridge? bridge;
  final bool startInDemo;

  @override
  State<SmartDocsApp> createState() => _SmartDocsAppState();
}

class _SmartDocsAppState extends State<SmartDocsApp> {
  late final LiveRepository _live = LiveRepository(widget.bridge ?? createBridge());
  final DocumentRepository _demo = SampleRepository();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RAR SmartDocs',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: AppShell(live: _live, demo: _demo, startInDemo: widget.startInDemo),
    );
  }
}
