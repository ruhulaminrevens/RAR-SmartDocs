import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/ui/widgets/motion.dart';

void main() {
  testWidgets('a mouse wheel notch glides instead of jumping', (tester) async {
    final controller = ScrollController();
    await tester.pumpWidget(MaterialApp(
      home: SingleChildScrollView(
        controller: controller,
        child: SmoothWheel(controller: controller, child: const SizedBox(height: 4000)),
      ),
    ));
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    pointer.hover(const Offset(200, 200));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final mid = controller.offset;
    expect(mid, greaterThan(0));
    expect(mid, lessThan(115));
    await tester.pumpAndSettle();
    expect(controller.offset, closeTo(115, 0.5));
  });

  testWidgets('a reveal keeps its section state after it finishes', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Material(child: Reveal(delay: Duration(milliseconds: 100), child: ExpansionTile(
        title: Text('More'), children: [Text('Hidden detail')],
      ))),
    ));
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Hidden detail'), findsOneWidget);
  });

  testWidgets('reduced motion shows sections at once', (tester) async {
    await tester.pumpWidget(const MediaQuery(
      data: MediaQueryData(disableAnimations: true),
      child: MaterialApp(home: Reveal(delay: Duration(milliseconds: 300), child: Text('Now'))),
    ));
    final fade = tester.widget<FadeTransition>(find.ancestor(of: find.text('Now'), matching: find.byType(FadeTransition)).first);
    expect(fade.opacity.value, 1);
  });
}
