import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/app.dart';
import 'package:smartdocs/data/local_vault.dart';
import 'package:smartdocs/domain/releases.dart';
import 'package:smartdocs/platform/bridge.dart';
import 'package:smartdocs/platform/bridge_memory.dart';
import 'package:smartdocs/ui/widgets/pictures.dart';

PickedFile file(String name) =>
    PickedFile(name: name, path: name, mime: 'application/pdf', bytes: Uint8List.fromList(utf8.encode(name)));

/// A plain blue picture of the given size.
Future<Uint8List> picture(int w, int h) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, w * 1.0, h * 1.0), Paint()..color = const Color(0xFF0000FF));
  final image = await recorder.endRecording().toImage(w, h);
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

/// Two companies, each with one filed document, and the first one open.
Future<(MemoryBridge, LiveRepository, VaultSpace, VaultSpace)> twoCompanies() async {
  final bridge = MemoryBridge();
  final repo = LiveRepository(bridge);
  final first = repo.ensureSpace('Alpha Trading', 'company');
  final second = repo.ensureSpace('Beta Traders', 'company');
  for (final (space, name) in [(second, 'beta paper.pdf'), (first, 'alpha paper.pdf')]) {
    repo.switchSpace(space.id);
    await repo.addPicked([file(name)]);
    for (final item in repo.reviewQueue().toList()) {
      await repo.moveDocuments([item.id], 'other-documents');
    }
    expect(repo.documents(), hasLength(1));
  }
  return (bridge, repo, first, second);
}

Future<void> open(WidgetTester tester, MemoryBridge bridge, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  bridge.writeSetting('whats_new.seen', currentAppVersion);
  await tester.pumpWidget(SmartDocsApp(bridge: bridge));
  await settle(tester);
}

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  await tester.pump(const Duration(milliseconds: 450));
}

Future<void> press(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await settle(tester);
  expect(tester.takeException(), isNull);
}

void main() {
  for (final (label, size) in [('desktop', const Size(1440, 1000)), ('tablet', const Size(900, 1000)), ('phone', const Size(360, 800))]) {
    testWidgets('the header switches company and stays on the page · $label', (tester) async {
      final (bridge, _, _, second) = (await tester.runAsync(twoCompanies))!;
      await open(tester, bridge, size);
      await press(tester, label == 'phone' ? find.text('Files') : label == 'tablet' ? find.byTooltip('Open menu') : find.text('Vault').first);
      if (label == 'tablet') await press(tester, find.text('Vault').last);
      expect(find.textContaining('alpha paper'), findsWidgets);

      await press(tester, find.byKey(const ValueKey('space-switcher')));
      expect(find.text('Personal'), findsWidgets);
      expect(find.text('Add or manage'), findsOneWidget);
      await press(tester, find.text('Beta Traders').last);
      expect(find.text('All documents'), findsOneWidget);
      expect(find.textContaining('beta paper'), findsWidgets);
      expect(find.textContaining('alpha paper'), findsNothing);
      expect(bridge.settings['active.v2.guest'], second.id);
    });
  }

  testWidgets('Move offers another company beside the categories', (tester) async {
    final (bridge, _, _, second) = (await tester.runAsync(twoCompanies))!;
    await open(tester, bridge, const Size(1440, 1000));
    await press(tester, find.text('Vault').first);
    await press(tester, find.byTooltip('More actions').last);
    await press(tester, find.text('Move'));
    expect(find.text('Category'), findsOneWidget);
    await press(tester, find.text('Company').last);
    await press(tester, find.text('Beta Traders').last);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await settle(tester);
    final after = LiveRepository(bridge);
    expect(after.documents(), isEmpty);
    after.switchSpace(second.id);
    expect(after.documents(), hasLength(2));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 7)); // the notice goes by itself
  });

  testWidgets('the account menu is short and leads to the companies', (tester) async {
    final (bridge, _, _, _) = (await tester.runAsync(twoCompanies))!;
    await open(tester, bridge, const Size(1440, 1000));
    await press(tester, find.byTooltip('Account'));
    expect(find.text('Beta Traders'), findsNothing);
    expect(find.text('Appearance'), findsNothing);
    expect(find.byType(PopupMenuItem<String>), findsNWidgets(5));
    await press(tester, find.text('Profile & companies'));
    expect(find.text('Your companies'), findsOneWidget);
    expect(find.text('Beta Traders'), findsOneWidget);
    expect(find.text('Upload photo'), findsOneWidget);
    await press(tester, find.text('Beta Traders'));
    expect(find.text('Business · এখন খোলা'), findsOneWidget);
    expect(find.text('Your companies'), findsOneWidget); // still on the profile
  });

  test('pictures become small squares; what is not a picture is refused', () async {
    for (final logo in [true, false]) {
      final png = await squarePicture(await picture(900, 300), logo: logo);
      final image = (await (await ui.instantiateImageCodec(png)).getNextFrame()).image;
      expect((image.width, image.height), (256, 256));
      final corner = (await image.toByteData())!.getUint32(0);
      expect(corner & 0xFF, logo ? 0 : 255, reason: 'a logo keeps its shape, a photo fills the square');
    }
    expect(squarePicture(Uint8List.fromList([1, 2, 3]), logo: true), throwsA(anything));
  });

  test('photo and logos stay per account and vault, and can be replaced or removed', () async {
    final (bridge, repo, first, second) = await twoCompanies();
    final before = bridge.originals.length;
    bridge.nextPicture = await picture(40, 40);
    expect(await choosePicture(repo, first.id), contains('Logo'));
    bridge.nextPicture = await picture(400, 200);
    expect(await choosePicture(repo, PictureStore.profileSlot), contains('photo'));
    expect(repo.picture(first.id), isNotNull);
    expect(repo.picture(second.id), isNull);
    expect(repo.documents(), hasLength(1)); // not mixed up with documents

    // Read back after a restart.
    final again = LiveRepository(bridge);
    expect(again.picture(first.id), isNull);
    await Future<void>.delayed(Duration.zero);
    expect(again.picture(first.id), repo.picture(first.id));

    // Same picture again is harmless; a new one replaces the old bytes.
    await repo.setPicture(first.id, repo.picture(first.id));
    expect(repo.picture(first.id), isNotNull);
    await repo.setPicture(first.id, await picture(10, 10));
    expect(bridge.originals.length, before + 2);

    repo.activateAccount('someone-else');
    expect(repo.hasPicture(PictureStore.profileSlot), isFalse);
    repo.activateAccount(null);
    await repo.setPicture(first.id, null);
    await repo.setPicture(PictureStore.profileSlot, null);
    expect(repo.hasPicture(first.id), isFalse);
    expect(bridge.originals.length, before);

    bridge.nextPicture = Uint8List.fromList([1, 2, 3]);
    expect(await choosePicture(repo, first.id), contains('পড়া যাচ্ছে না'));
    bridge.nextPicture = null;
    expect(await choosePicture(repo, first.id), isNull);
  });

  test('moving to a company takes the own category along', () async {
    final (bridge, repo, _, second) = await twoCompanies();
    final own = repo.createCategory('Branch Papers').category!;
    final id = repo.documents().single.id;
    await repo.moveDocuments([id], own.code);
    await repo.moveToVault([id], second.id);
    final after = LiveRepository(bridge)..switchSpace(second.id);
    final moved = after.documents().firstWhere((d) => d.id == id);
    expect(moved.docType, 'Branch Papers');
    expect(await after.preview(id) ?? await after.bridge.loadOriginal('v2.guest.${second.id}.$id'), isNotNull);
  });
}
