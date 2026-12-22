import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/data/local_vault.dart';
import 'package:smartdocs/data/models.dart';
import 'package:smartdocs/data/repository.dart';
import 'package:smartdocs/domain/scan_pdf.dart';
import 'package:smartdocs/platform/bridge.dart';
import 'package:smartdocs/platform/bridge_memory.dart';
import 'package:smartdocs/theme/app_theme.dart';
import 'package:smartdocs/ui/screens/review.dart';
import 'package:smartdocs/ui/widgets/filing_dialog.dart';

PickedFile photo(String name, String content) =>
    PickedFile(name: name, path: name, mime: 'image/jpeg', bytes: Uint8List.fromList(utf8.encode(content)));

final fakeJpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(64, 7), 0xFF, 0xD9]);

void main() {
  final now = DateTime(2026, 12, 22, 10);
  late MemoryBridge bridge;
  late LiveRepository repo;

  setUp(() {
    bridge = MemoryBridge();
    repo = LiveRepository(bridge, clock: () => now);
    repo.setWorkspace(name: 'Example Traders', kind: 'company');
  });
  tearDown(() => repo.dispose());

  test('an A4 PDF keeps the picture whole, upright or wide', () {
    final tall = buildA4Pdf(ScanPage(jpeg: fakeJpeg, width: 1240, height: 1754));
    final text = latin1.decode(tall);
    expect(text, startsWith('%PDF-1.4'));
    expect(text, contains('/MediaBox [0 0 595.28 841.89]'));
    expect(text, contains('/Width 1240 /Height 1754'));
    expect(latin1.decode(fakeJpeg), isIn([text.substring(text.indexOf('stream\n', text.indexOf('/DCTDecode')) + 7,
        text.indexOf('stream\n', text.indexOf('/DCTDecode')) + 7 + fakeJpeg.length)]));
    final wide = latin1.decode(buildA4Pdf(ScanPage(jpeg: fakeJpeg, width: 3000, height: 2000)));
    expect(wide, contains('/MediaBox [0 0 841.89 595.28]'));
  });

  test('rename uses the name typed, cleans it, and blank goes back to automatic', () async {
    await repo.addPicked([photo('IMG-20251121-WA0036.jpg', 'tin')]);
    final id = repo.reviewQueue().single.id;
    final auto = repo.reviewQueue().single.newName;
    expect(await repo.renameDocument(id, '  Owner TIN: copy?.jpg '), contains('Owner TIN copy.jpg'));
    expect(repo.reviewQueue().single.newName, 'Owner TIN copy.jpg');
    // Approving keeps the person's name.
    await repo.approve(id, categoryCode: 'tin', year: '2018');
    expect(repo.documents().single.fileName, 'Owner TIN copy.jpg');
    await repo.renameDocument(id, '');
    expect(repo.documents().single.fileName, isNot('Owner TIN copy.jpg'));
    expect(auto, isNotEmpty);
  });

  test('a renamed filed document moves its Drive copy instead of uploading again', () async {
    bridge.driveClientId = 'test';
    await repo.connectCloud();
    await repo.addPicked([photo('IMG-20251121-WA0036.jpg', 'tin')]);
    final id = repo.reviewQueue().single.id;
    await repo.approve(id, categoryCode: 'tin', year: '2018');
    final uploads = bridge.uploads;
    await repo.renameDocument(id, 'Father TIN');
    expect(bridge.uploads, uploads);
    expect(bridge.driveMoves.values.single.name, 'Father TIN.jpg');
  });

  test('Fix page swaps the photo for an A4 PDF and keeps the photo in Trash', () async {
    await repo.addPicked([photo('IMG-20251121-WA0036.jpg', 'tin photo')]);
    final oldId = repo.reviewQueue().single.id;
    await repo.approve(oldId, categoryCode: 'tin', year: '2018');
    await repo.renameDocument(oldId, 'Father TIN');

    bridge.nextFixedPage = null; // the person cancelled
    expect(await repo.fixPage(oldId), isNull);
    expect(repo.documents().single.id, oldId);

    bridge.nextFixedPage = FixedPage(jpeg: fakeJpeg, width: 1240, height: 1754);
    final note = await repo.fixPage(oldId);
    expect(note, contains('Trash'));
    final doc = repo.documents().single;
    expect(doc.id, isNot(oldId));
    expect(doc.mime, 'application/pdf');
    expect(doc.fileName, 'Father TIN.pdf');
    expect(doc.categoryCode, 'tin');
    expect(doc.year, '2018');
    final bytes = await repo.preview(doc.id);
    expect(latin1.decode(bytes!.sublist(0, 8)), '%PDF-1.4');
    expect(repo.trash().single.id, oldId);
    expect(doc.history.first.title, 'Page fixed');

    // The photo can come back.
    await repo.restoreFromTrash(oldId);
    expect(repo.documents().length, 2);
  });

  test('Fix page can keep a JPG, and only works on photos', () async {
    await repo.addPicked([photo('IMG-1.jpg', 'a')]);
    final id = repo.reviewQueue().single.id;
    bridge.nextFixedPage = FixedPage(jpeg: fakeJpeg, width: 900, height: 1200, asPdf: false);
    await repo.fixPage(id);
    final item = repo.reviewQueue().single;
    expect(item.mime, 'image/jpeg');
    expect(item.newName, endsWith('.jpg'));
    expect(item.decision, Decision.waiting);

    await repo.addPicked([PickedFile(name: 'deed.pdf', path: 'deed.pdf', mime: 'application/pdf', bytes: Uint8List.fromList([1, 2, 3]))]);
    final pdf = repo.reviewQueue().firstWhere((q) => q.mime == 'application/pdf');
    expect(await repo.fixPage(pdf.id), contains('ছবি'));
    expect(DocumentRepository.canFixPage('image/png'), isTrue);
    expect(DocumentRepository.canFixPage('image/heic'), isFalse);
  });

  test('Text opens the viewer ready to select and copy', () async {
    await repo.addPicked([photo('IMG-2.jpg', 'b')]);
    await repo.openPreview(repo.reviewQueue().single.id, textMode: true);
    expect(bridge.previews.single, endsWith('[text]'));
  });

  testWidgets('Edit offers Fix page, Text and Name, and returns the typed name', (tester) async {
    FilingEdit? got;
    var textOpened = false;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Builder(builder: (context) => Scaffold(body: Center(child: TextButton(
        onPressed: () async => got = await showDialog<FilingEdit>(context: context, builder: (_) => FilingDetailsDialog(
          repository: repo,
          categoryCode: 'tin',
          year: '2018',
          expiry: null,
          fileName: 'TIN - 2018.jpg',
          canFixPage: true,
          onText: () => textOpened = true,
        )),
        child: const Text('open'),
      )))),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Fix page'), findsOneWidget);
    expect(find.text('TIN - 2018'), findsOneWidget);
    await tester.tap(find.text('Text'));
    expect(textOpened, isTrue);
    await tester.enterText(find.widgetWithText(TextField, 'TIN - 2018'), 'Father TIN');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(got?.name, 'Father TIN');
    expect(got?.fixPage, isFalse);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fix page'));
    await tester.pumpAndSettle();
    expect(got?.fixPage, isTrue);
  });

  testWidgets('Rename asks for a file name and keeps the extension', (tester) async {
    String? got = 'unset';
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Builder(builder: (context) => Scaffold(body: Center(child: TextButton(
        onPressed: () async => got = await showRenameDialog(context, 'TIN - 2018.pdf'),
        child: const Text('open'),
      )))),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('File name'), findsOneWidget);
    expect(find.text('.pdf'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Father TIN');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(got, 'Father TIN');
  });

  testWidgets('Review shows one big-view button and renames from the file name box', (tester) async {
    tester.view.physicalSize = const Size(412 * 3, 1800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await repo.addPicked([photo('IMG-20251121-WA0036.jpg', 'tin')]);
    String? note;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(body: ListenableBuilder(listenable: repo, builder: (_, __) =>
          ReviewScreen(repository: repo, run: (action) async { note = await action(); }))),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('বড় করে'), findsNothing);
    expect(find.byTooltip('Full screen preview'), findsOneWidget);
    await tester.tap(find.byTooltip('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Father TIN');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repo.reviewQueue().single.newName, 'Father TIN.jpg');
    expect(note, contains('Father TIN.jpg'));
    expect(find.text('Father TIN.jpg'), findsOneWidget);
  });
}
