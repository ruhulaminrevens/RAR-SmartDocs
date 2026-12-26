import 'dart:ui' show Size;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/app.dart';
import 'package:smartdocs/domain/assistant.dart';
import 'package:smartdocs/platform/bridge_memory.dart';

// Synthetic documents only: no real names, numbers or files.
final today = DateTime(2026, 12, 26);
final facts = AssistantFacts(
  vault: 'Example Family',
  waiting: 2,
  cloudName: 'Google Drive',
  cloudConnected: true,
  inCloud: 5,
  waitingForCloud: 1,
  renewals: const [
    AssistantRenewal(title: 'Passport', company: 'Example Family', daysLeft: 20),
    AssistantRenewal(title: 'Trade License 2026', company: 'Example Trading', daysLeft: -3),
  ],
  docs: [
    AssistantDoc(id: 'p1', title: 'Passport - Person A.pdf', category: 'Passport', categoryBn: 'পাসপোর্ট',
        folder: 'passport', expiry: DateTime(2027, 1, 15), text: 'machine readable zone sample'),
    AssistantDoc(id: 'n1', title: 'NID - Person A.jpg', category: 'NID', categoryBn: 'জাতীয় পরিচয়পত্র', folder: 'nid'),
    AssistantDoc(id: 't1', title: 'Trade License 2026.pdf', category: 'Trade License', categoryBn: 'ট্রেড লাইসেন্স',
        company: 'Example Trading', folder: 'trade-license/2026', expiry: DateTime(2026, 12, 23)),
    AssistantDoc(id: 'r1', title: 'Electric bill Nov.pdf', category: 'Receipts & Bills', categoryBn: 'রসিদ ও বিল',
        folder: 'receipts/2026', text: 'electricity bill november'),
    const AssistantDoc(id: 'q1', title: 'scan_0041.pdf', category: 'Visa', categoryBn: 'ভিসা', review: true),
  ],
);

void main() {
  group('assistant answers from the vault', () {
    test('finds a document by its Bangla category name and says where it is', () {
      final bot = DocAssistant(facts, today: today);
      final r = bot.answer('আমার পাসপোর্টটা কোথায়?');
      expect(r.docs.map((d) => d.id), ['p1']);
      expect(r.text, contains('passport'));
      expect(r.missed, isFalse);
    });

    test('English and romanized questions, and words from the read text', () {
      final bot = DocAssistant(facts, today: today);
      expect(bot.answer('where is my trade license?').docs.map((d) => d.id), ['t1']);
      expect(bot.answer('nid kothay').docs.map((d) => d.id), ['n1']);
      expect(bot.answer('electricity bill').docs.map((d) => d.id), ['r1']);
      expect(bot.answer('visa কোথায়').text, contains('Review queue'));
    });

    test('a follow-up about "it" uses the document just shown', () {
      final bot = DocAssistant(facts, today: today);
      bot.answer('passport কোথায়');
      final r = bot.answer('এটার মেয়াদ কবে শেষ?');
      expect(r.docs.single.id, 'p1');
      expect(r.text, contains('15 Jan 2027'));
      expect(r.text, contains('20 দিন'));
    });

    test('expiry of a named document, past or coming', () {
      final bot = DocAssistant(facts, today: today);
      expect(bot.answer('trade license-এর মেয়াদ').text, contains('শেষ হয়ে গেছে'));
      expect(bot.answer('passport expiry').text, contains('বাকি'));
    });

    test('"what is expiring" lists the renewals, the ones already past first', () {
      final r = DocAssistant(facts, today: today).answer('কোনটার মেয়াদ শেষ হচ্ছে?');
      expect(r.text, contains('2 টার মেয়াদ'));
      expect(r.text.indexOf('Trade License'), lessThan(r.text.indexOf('Passport')));
      expect(r.text, contains('1 টার শেষ হয়ে গেছে'));
    });

    test('review queue, cloud copies and counts', () {
      final bot = DocAssistant(facts, today: today);
      expect(bot.answer('review-এ কয়টা?').text, contains('2 টা file'));
      expect(bot.answer('cloud-এ সব গেছে?').text, contains('1 টা এখনো যায়নি'));
      expect(bot.answer('মোট কয়টা document আছে?').text, contains('4 টা document filed'));
    });

    test('something it cannot find is said plainly and marked missed', () {
      final r = DocAssistant(facts, today: today).answer('insurance policy কোথায়?');
      expect(r.docs, isEmpty);
      expect(r.missed, isTrue);
      expect(r.text, contains('পাইনি'));
    });

    test('greeting and help', () {
      final bot = DocAssistant(facts, today: today);
      expect(bot.answer('hi').text, contains('Example Family'));
      expect(bot.answer('help').text, contains('বাইরে কোথাও যায় না'));
    });

    test('an empty vault says how to start', () {
      final r = DocAssistant(const AssistantFacts(vault: 'Empty', docs: []), today: today).answer('passport কোথায়');
      expect(r.text, contains('Add files'));
    });
  });

  testWidgets('the assistant opens from the corner and an answer opens the document', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SmartDocsApp(bridge: MemoryBridge(), startInDemo: true));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('Assistant'));
    await tester.pumpAndSettle();
    expect(find.textContaining('কিছু বাইরে যায় না'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Example Holdings trade license কোথায়?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(find.text('Example_Holdings_Trade_License_2026.pdf'), findsWidgets);
    await tester.tap(find.text('Example_Holdings_Trade_License_2026.pdf').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('কিছু বাইরে যায় না'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
