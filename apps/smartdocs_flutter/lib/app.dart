import 'package:flutter/material.dart';

import 'cloud/cloud_account.dart';
import 'data/local_vault.dart';
import 'data/repository.dart';
import 'platform/bridge.dart';
import 'theme/app_theme.dart';
import 'ui/shell.dart';
import 'ui/widgets/motion.dart';

class SmartDocsApp extends StatefulWidget {
  const SmartDocsApp({super.key, this.bridge, this.startInDemo = false, this.cloudConfig = CloudConfig.fromEnvironment, this.cloudTransport});

  /// Defaults to the platform's own bridge (the browser on web).
  final PlatformBridge? bridge;
  final bool startInDemo;
  final CloudConfig cloudConfig;
  final CloudTransport? cloudTransport;

  @override
  State<SmartDocsApp> createState() => _SmartDocsAppState();
}

class _SmartDocsAppState extends State<SmartDocsApp> {
  late final PlatformBridge _bridge = widget.bridge ?? createBridge();
  late final LiveRepository _live = LiveRepository(_bridge)
    ..team = _cloud
    ..driveLink = _cloud;
  late final CloudAccount _cloud = CloudAccount(_bridge, config: widget.cloudConfig, transport: widget.cloudTransport);
  final DocumentRepository _demo = SampleRepository();

  late ThemeMode _mode = ThemeMode.values.where((v) => v.name == _bridge.readSetting('theme')).firstOrNull ?? ThemeMode.dark;
  void _theme(ThemeMode value) {
    _bridge.writeSetting('theme', value.name);
    setState(() => _mode = value);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RAR SmartDocs',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const AppScrollBehavior(),
      theme: buildAppTheme(light: true),
      darkTheme: buildAppTheme(),
      themeMode: _mode,
      home: AppShell(mode: _mode, onTheme: _theme, live: _live, demo: _demo, cloud: _cloud, startInDemo: widget.startInDemo),
    );
  }
}
