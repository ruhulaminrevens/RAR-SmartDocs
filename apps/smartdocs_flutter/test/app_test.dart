import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/app.dart';

Future<void> pumpAt(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SmartDocsApp());
  // Repeating "live" animations never settle, so pump a fixed time.
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('desktop: command center shows pipeline, KPIs and sample notice', (tester) async {
    await pumpAt(tester, const Size(1440, 1000));
    expect(find.text('COMMAND CENTER'), findsOneWidget);
    expect(find.text("Today's intake pipeline"), findsOneWidget);
    expect(find.text('Verified in vault'), findsOneWidget);
    expect(find.text('Live intake'), findsOneWidget);
    expect(find.textContaining('sample data'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop: approve a document in the review queue', (tester) async {
    await pumpAt(tester, const Size(1440, 1000));
    await tester.tap(find.text('Review queue'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Check before it is filed'), findsOneWidget);
    expect(find.text('Example_Trading_Trade_License_2026.jpg'), findsOneWidget);
    expect(find.text('REVIEW QUEUE · 4 WAITING'), findsOneWidget);

    await tester.ensureVisible(find.text('Approve & file'));
    await tester.tap(find.text('Approve & file'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Filed and verified in Google Drive'), findsOneWidget);
    expect(find.text('REVIEW QUEUE · 3 WAITING'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop: vault lists documents and switches selection', (tester) async {
    await pumpAt(tester, const Size(1440, 1000));
    await tester.tap(find.text('Vault'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Trade License · 2026'), findsWidgets);
    expect(find.text('TRADE LIC'), findsOneWidget);

    await tester.tap(find.text('Example Holdings').first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('TL_NZ_2026.pdf'), findsOneWidget);

    await tester.tap(find.byTooltip('List view'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Example Holdings · Expires'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(1024, 768), Size(800, 1000), Size(390, 844)]) {
    testWidgets('layout fits at ${size.width.toInt()} px on every screen', (tester) async {
      await pumpAt(tester, size);
      expect(tester.takeException(), isNull);

      final narrow = size.width < 1024;
      for (final label in const ['Review queue', 'Vault', 'Command center']) {
        if (narrow) {
          await tester.tap(find.byTooltip('Open menu'));
          await tester.pump(const Duration(milliseconds: 400));
        }
        await tester.tap(find.text(label).last);
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull, reason: '$label at $size');
      }
    });
  }

  testWidgets('reduced motion stops looping animations', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const SmartDocsApp());
    // Settles only if no animation keeps running.
    await tester.pumpAndSettle();
    expect(find.text('COMMAND CENTER'), findsOneWidget);

    await tester.tap(find.text('Review queue'));
    await tester.pumpAndSettle();
    expect(find.text('Check before it is filed'), findsOneWidget);
  });
}
