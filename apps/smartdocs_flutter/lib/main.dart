import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import 'app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // On the web, keep the accessibility tree on from the start so screen
  // readers and keyboard users get real buttons without a hidden toggle.
  if (kIsWeb) SemanticsBinding.instance.ensureSemantics();
  runApp(const SmartDocsApp());
}
