import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import 'app.dart';

/// Kept for the life of the app so the accessibility tree stays on.
SemanticsHandle? webSemantics;

void main() {
  runApp(const SmartDocsApp());
  // On the web, turn the accessibility tree on from the start so screen
  // readers and keyboard users get real buttons without Flutter's hidden
  // "Enable accessibility" toggle (flutter.dev web accessibility guide).
  if (kIsWeb) webSemantics = SemanticsBinding.instance.ensureSemantics();
}
