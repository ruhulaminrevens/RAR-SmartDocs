import 'package:flutter/material.dart';

import 'data/repository.dart';
import 'theme/app_theme.dart';
import 'ui/shell.dart';

class SmartDocsApp extends StatelessWidget {
  const SmartDocsApp({super.key, this.repository = const SampleRepository()});

  final DocumentRepository repository;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RAR SmartDocs',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: AppShell(repository: repository),
    );
  }
}
