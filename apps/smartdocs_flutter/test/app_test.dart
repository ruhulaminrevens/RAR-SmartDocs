import 'dart:ui' show Size, Offset;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart' show Material, SizedBox, SnackBar, TextField, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/ui/widgets/whats_new.dart';
import 'package:smartdocs/app.dart';
import 'package:smartdocs/ui/widgets/smart_folders.dart';
import 'package:smartdocs/cloud/cloud_account.dart';
import 'package:smartdocs/platform/bridge.dart';
import 'package:smartdocs/platform/bridge_memory.dart';

import 'support/fake_cloud.dart';

Future<void> pumpAt(WidgetTester tester, Size size, {bool demo = true, MemoryBridge? bridge}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SmartDocsApp(bridge: bridge ?? MemoryBridge(), startInDemo: demo));
  // Repeating "live" animations never settle, so pump a fixed time.
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  test('Smart folders use exact category boundaries and support years', () {
    expect(SmartFolder.travel.containsKey('passport'), isTrue);
    expect(SmartFolder.travel.containsKey('visa'), isTrue);
    expect(SmartFolder.money.containsKey('tax/2026'), isTrue);
    expect(SmartFolder.licenses.containsKey('trade-license/2026'), isTrue);
    expect(SmartFolder.licenses.containsKey('trade-license-copy'), isFalse);
    expect(SmartFolder.identity.containsKey('passport'), isFalse);
  });

  testWidgets('smart folders scope exports and clear on exit', (tester) async {
    await pumpAt(tester, const Size(1440, 1000));
    expect(find.text('3 files'), findsOneWidget);
    await tester.tap(find.text('Licences'));
    await tester.pumpAndSettle();
    expect(find.text('Export (3)'), findsOneWidget);
    await tester.tap(find.text('Exit folder'));
    await tester.pumpAndSettle();
    expect(find.text('Export (4)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone opens Travel and navigates without opening drawer', (tester) async {
    await pumpAt(tester, const Size(360, 780), demo: false);
    expect(find.text('Licences'), findsNothing);
    await tester.ensureVisible(find.text('Travel'));
    await tester.tap(find.text('Travel'));
    await tester.pumpAndSettle();
    expect(find.text('No files in Travel'), findsOneWidget);
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(find.text('Review queue is clear'), findsOneWidget);
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('All documents'), findsOneWidget);
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('Smart folders'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search chips combine with query and clear together', (tester) async {
    await pumpAt(tester, const Size(1440, 920));
    await tester.tap(find.text('Search documents'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Pending'));
    await tester.pump();
    expect(find.textContaining('4 results'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'xyz-no-result');
    await tester.pump();
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(find.textContaining('8 results'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact dashboard pairs metrics and shows the actual queue size', (tester) async {
    await pumpAt(tester, const Size(360, 800));
    final first = find.byKey(const ValueKey('metric-0'));
    final second = find.byKey(const ValueKey('metric-1'));
    expect(tester.getTopLeft(first).dy, tester.getTopLeft(second).dy);
    expect(find.descendant(of: second, matching: find.text('4')), findsOneWidget);
    expect(find.text('4 awaiting review'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone welcome opens restore and shows WhatsApp instructions', (tester) async {
    await pumpAt(tester, const Size(360, 800), demo: false);
    expect(find.text('Add files').hitTestable(), findsOneWidget);
    await tester.ensureVisible(find.text('WhatsApp attachments'));
    await tester.tap(find.text('WhatsApp attachments'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Share → SmartDocs'), findsOneWidget);
    await tester.ensureVisible(find.text('Backup & restore'));
    await tester.tap(find.text('Backup & restore'));
    await tester.pumpAndSettle();
    expect(find.text('Restore'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dark desktop opens storage, empty review and empty vault', (tester) async {
    final bridge = MemoryBridge()..writeSetting('theme', 'dark');
    await pumpAt(tester, const Size(1366, 900), demo: false, bridge: bridge);
    await tester.tap(find.text('Saved in this browser'));
    await tester.pumpAndSettle();
    expect(find.text('Export ZIP'), findsOneWidget);
    await tester.tap(find.text('Review queue'));
    await tester.pumpAndSettle();
    expect(find.text('Review queue is clear'), findsOneWidget);
    await tester.tap(find.text('Vault'));
    await tester.pumpAndSettle();
    expect(find.text('Your vault is empty'), findsOneWidget);
    expect(find.text('Add files'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty search results recover without closing search', (tester) async {
    await pumpAt(tester, const Size(390, 800));
    await tester.tap(find.byTooltip('Search documents'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField), 'no-results-xyz111');
    await tester.pump();
    await tester.tap(find.text('Show all documents'));
    await tester.pump();
    expect(find.text('No matching documents'), findsNothing);
    expect(find.byTooltip('Close search'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop: command center shows pipeline, KPIs and sample notice', (tester) async {
    await pumpAt(tester, const Size(1440, 1000));
    expect(find.textContaining('COMMAND CENTER'), findsOneWidget);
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

    await tester.ensureVisible(find.byKey(const ValueKey('approve-file')));
    await tester.tap(find.byKey(const ValueKey('approve-file')));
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
    expect(find.text('Trade License'), findsWidgets);

    await tester.tap(find.text('Example Holdings').first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('TL_EH_2026.pdf'), findsOneWidget);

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
      for (final label in const ['Review queue', 'Vault', 'Sources & storage', 'Members', 'Audit log', 'Command center']) {
        if (narrow) {
          await tester.tap(find.byTooltip('Open menu'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
        }
        await tester.tap(find.text(label).last);
        await tester.pump();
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

    await tester.pumpWidget(SmartDocsApp(bridge: MemoryBridge(), startInDemo: true));
    // Settles only if no animation keeps running.
    await tester.pumpAndSettle();
    expect(find.textContaining('COMMAND CENTER'), findsOneWidget);

    await tester.tap(find.text('Review queue'));
    await tester.pumpAndSettle();
    expect(find.text('Check before it is filed'), findsOneWidget);
  });

  testWidgets('my vault: empty start, add files, review and file one', (tester) async {
    final bridge = MemoryBridge()..writeSetting('workspace.v1', '{"kind":"company","name":"My Company"}');
    await pumpAt(tester, const Size(1440, 1000), demo: false, bridge: bridge);
    expect(find.text('প্রথম নথি যোগ করুন'), findsOneWidget);
    expect(find.textContaining('sample data'), findsNothing);

    bridge.nextPick = [
      PickedFile(name: 'Trade_License_2026.pdf', path: 'Trade_License_2026.pdf', mime: 'application/pdf', bytes: Uint8List.fromList(utf8.encode('a'))),
      PickedFile(name: 'photo.jpg', path: 'photo.jpg', mime: 'image/png', bytes: Uint8List.fromList(utf8.encode('b'))),
    ];
    await tester.tap(find.text('Add files').first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('2টা file যোগ হয়েছে'), findsOneWidget);
    expect(find.text('Live intake'), findsOneWidget);

    await tester.tap(find.text('Review queue'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('REVIEW QUEUE · 1 WAITING'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('approve-file')));
    await tester.tap(find.byKey(const ValueKey('approve-file')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Filed in your vault'), findsOneWidget);
    expect(find.text('REVIEW QUEUE · 0 WAITING'), findsOneWidget);

    await tester.tap(find.text('Vault'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('All documents'), findsOneWidget);
    expect(find.text('Trade License - 2026.pdf'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching between my vault and demo', (tester) async {
    await pumpAt(tester, const Size(1440, 1000), demo: false);
    expect(find.textContaining('sample data'), findsNothing);
    await tester.tap(find.byTooltip('Account & workspaces'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds:400));
    await tester.tap(find.text('Demo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('sample data'), findsOneWidget);
    await tester.tap(find.text('My vault'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('sample data'), findsNothing);
  });

  testWidgets('members: sign in by email link, then see the team', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final cloud = FakeCloud()..on('POST /auth/v1/otp', {});
    await tester.pumpWidget(SmartDocsApp(
      bridge: MemoryBridge(),
      cloudConfig: const CloudConfig(url: 'https://proj.supabase.test', key: 'sb_publishable_test'),
      cloudTransport: cloud,
    ));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('Members'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Email দিয়ে sign in'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'owner@example.test');
    await tester.tap(find.text('Send link'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Email দেখুন'), findsOneWidget);
    expect(cloud.calls, contains('POST /auth/v1/otp'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('setup: the server owner can enter a mail server', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final cloud = FakeCloud()
      ..on('GET /auth/v1/user', {'id': 'u1', 'email': 'owner@example.test'})
      ..on('GET /rest/v1/workspaces', [])
      ..on('POST /rest/v1/rpc/is_platform_admin', true)
      ..on('POST /rest/v1/rpc/get_mail_settings', []);
    final bridge = MemoryBridge()..pageUrl = 'https://files.example.test/#access_token=AT&expires_in=3600&refresh_token=RT';
    await tester.pumpWidget(SmartDocsApp(
      bridge: bridge, startInDemo: true,
      cloudConfig: const CloudConfig(url: 'https://proj.supabase.test', key: 'sb_publishable_test'),
      cloudTransport: cloud,
    ));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('sample data'),findsNothing);
    expect(find.text('Demo'),findsNothing);
    await tester.tap(find.byTooltip('Account & workspaces'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds:400));
    expect(find.text('Demo'),findsNothing);
    expect(find.text('Sign out'),findsOneWidget);
    await tester.tapAt(const Offset(20,200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds:400));
    await tester.tap(find.text('Sources & storage'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Email'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Email server (SMTP)'), findsOneWidget);
    await tester.ensureVisible(find.text('Hostinger'));
    await tester.tap(find.text('Hostinger'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byWidgetPredicate((w) => w is TextField && w.controller?.text == 'smtp.hostinger.com'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('setup: a signed-out owner can find the mail server tab', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SmartDocsApp(
      bridge: MemoryBridge(),
      cloudConfig: const CloudConfig(url: 'https://proj.supabase.test', key: 'sb_publishable_test'),
      cloudTransport: FakeCloud(),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Sources & storage'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Email'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Email server (SMTP)'), findsOneWidget);
    expect(find.text('Members'), findsNWidgets(2)); // sidebar + the button
    expect(tester.takeException(), isNull);
  });

  testWidgets('search opens exactly the document selected across folders', (tester) async {
    await pumpAt(tester, const Size(1440, 1000));
    await tester.tap(find.text('Search documents'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField), 'receipt ২০২৬');
    await tester.pump();
    await tester.tap(find.text('Trade_License_2026_fee_receipt.pdf'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    expect(find.text('receipt.pdf'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Demo never captures dropped originals into my vault', (tester) async {
    final bridge = MemoryBridge();
    await pumpAt(tester, const Size(390, 844), bridge: bridge);
    bridge.drop([PickedFile(name: 'Demo.pdf', path: 'Demo.pdf',
        mime: 'application/pdf', bytes: Uint8List.fromList([1, 2]))]);
    await tester.pump(const Duration(milliseconds: 500));
    expect(bridge.originals, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live start and search fit a narrow phone', (tester) async {
    await pumpAt(tester, const Size(360, 760), demo: false);
    await tester.tap(find.byTooltip('Search documents'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Add files to start searching'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('personal profile, appearance, backup and app on phone', (tester) async {
    final bridge = MemoryBridge();
    await pumpAt(tester, const Size(360,820), demo:false,bridge:bridge);
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pump();
      await tester.pump(const Duration(milliseconds:450));
      expect(tester.takeException(),isNull);
    }
    Future<void> choose(String label) async {
      await tap(find.byTooltip('Choose settings section'));
      await tap(find.text(label).last);
    }
    expect(tester.getSize(find.byKey(const ValueKey('workspace-header'))).height, lessThanOrEqualTo(58));
    await tap(find.byTooltip('Open menu'));
    await tap(find.text('Settings').last);
    await tester.enterText(find.byType(TextField).first,'Test Owner');
    await tap(find.text('Save'));
    expect(bridge.settings.values, contains('Test Owner'));
    await choose('Appearance');
    for (final label in ['Light','Dark','System default']) {
      await tap(find.text(label));
      expect(bridge.settings['theme'],label.split(' ').first.toLowerCase());
    }
    await choose('Backup');
    expect(find.text('Restore'),findsOneWidget);
    await choose('App');
    expect(find.text('Install app'),findsOneWidget);
    await choose('Workspace');
    expect(find.text('Add business'),findsOneWidget);
    expect(find.text('Personal · Free'),findsNothing);
    expect(find.byType(TextField),findsNothing);
    await tap(find.text('Add business'));
    await tester.enterText(find.byType(TextField).first, 'Example Co');
    await tap(find.text('Create vault'));
    expect(find.text('Example Co'),findsWidgets);
    expect(find.text('Active vault'),findsOneWidget);
    await tap(find.text('Personal').last);
    expect(find.text('Personal'),findsWidgets);
    expect(find.text('Active vault'),findsOneWidget);
    await tap(find.byTooltip('Rename vault'));
    await tester.enterText(find.byType(TextField).first, 'Family');
    await tap(find.text('Save'));
    expect(find.text('Family'),findsWidgets);
  });

  testWidgets('a sign-in link in another tab closes Demo and clears on logout', (tester) async {
    tester.view.physicalSize = const Size(1440, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bridge = MemoryBridge();
    final server = FakeCloud()
      ..on('GET /rest/v1/workspaces', [])
      ..on('POST /rest/v1/rpc/is_platform_admin', false);
    await tester.pumpWidget(SmartDocsApp(bridge:bridge,startInDemo:true,cloudTransport:server,
      cloudConfig: const CloudConfig(url:'https://proj.supabase.test',key:'test')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('sample data'),findsOneWidget);
    bridge.writeSetting('cloud.session.v1',jsonEncode({
      'userId':'u2','email':'signed@example.test','access':'test','refresh':'test',
      'expiresAt':DateTime.now().add(const Duration(hours:1)).toIso8601String(),
    }));
    bridge.sessionEvents.add(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds:400));
    expect(find.textContaining('sample data'),findsNothing);
    expect(find.text('Sign in'),findsNothing);
    expect(find.text('Document workspace'),findsOneWidget);
    bridge.writeSetting('cloud.session.v1','');
    bridge.sessionEvents.add(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds:400));
    expect(find.text('Sign in'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('desktop toast stays compact instead of spanning full viewport width', (tester) async {
    tester.view.physicalSize = const Size(1440, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bridge = MemoryBridge();
    await tester.pumpWidget(SmartDocsApp(bridge: bridge));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Sources & storage'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Export ZIP'));
    await tester.pump(const Duration(milliseconds: 300));
    final snack = find.byType(SnackBar);
    expect(snack, findsOneWidget);
    final surface = find.descendant(of: snack, matching: find.byType(Material)).first;
    final box = tester.getSize(surface);
    expect(box.width, lessThanOrEqualTo(480));
    expect(tester.takeException(), isNull);
  });

  testWidgets('on a phone the update bar is one slim line', (tester) async {
    tester.view.physicalSize = const Size(412 * 3, 880 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final bridge = MemoryBridge();
    await tester.pumpWidget(SmartDocsApp(bridge: bridge));
    await tester.pump(const Duration(milliseconds: 400));
    bridge.emitUpdate('0.4.8');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Update ready v0.4.8'), findsOneWidget);
    expect(find.textContaining('Clear cache'), findsNothing);
    expect(tester.getSize(find.byType(UpdateAvailableBanner)).height, lessThan(56));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('live update shows compact Update & reload popup and reload opens What\'s new once', (tester) async {
    tester.view.physicalSize = const Size(1440, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final bridge = MemoryBridge();
    await tester.pumpWidget(SmartDocsApp(bridge: bridge));
    await tester.pump(const Duration(milliseconds: 400));

    // Fresh empty visit does not interrupt with What's new modal.
    expect(find.text("What's new"), findsNothing);
    expect(find.text('Update'), findsNothing);

    // Simulated new release deployed -> bottom compact Update & reload popup appears.
    bridge.emitUpdate('0.3.6');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('New update ready v0.3.6'), findsOneWidget);
    expect(find.text('Update'), findsOneWidget);

    // Clicking Update & reload clears cache & marks whats_new.pending for next load.
    await tester.tap(find.text('Update'));
    await tester.pump();
    expect(bridge.cacheClearedAndReloaded, isTrue);
    expect(bridge.readSetting('whats_new.pending'), '1');

    // Simulated reload on the same bridge -> What's new dialog opens once with CURRENT badge.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(SmartDocsApp(bridge: bridge));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text("What's new"), findsOneWidget);
    expect(find.text('CURRENT'), findsOneWidget);

    // Close modal and reload again -> What's new must NOT show a second time.
    await tester.tap(find.text('Close'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text("What's new"), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(SmartDocsApp(bridge: bridge));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text("What's new"), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
