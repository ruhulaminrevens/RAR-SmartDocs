import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/app.dart';
import 'package:smartdocs/data/local_vault.dart';
import 'package:smartdocs/data/models.dart';
import 'package:smartdocs/domain/releases.dart';
import 'package:smartdocs/platform/bridge.dart';
import 'package:smartdocs/platform/bridge_memory.dart';
import 'package:smartdocs/ui/widgets/document_search.dart';

PickedFile file(String name) =>
    PickedFile(name: name, path: name, mime: 'application/pdf', bytes: Uint8List.fromList(utf8.encode(name)));

/// Personal with one paper, Alpha with one filed and one waiting, Beta with
/// one filed. Personal is open.
Future<(MemoryBridge, LiveRepository, VaultSpace, VaultSpace)> family() async {
  final bridge = MemoryBridge();
  final repo = LiveRepository(bridge);
  final alpha = repo.ensureSpace('Alpha Trading', 'company');
  final beta = repo.ensureSpace('Beta Traders', 'company');
  Future<void> put(String space, String name, {bool filed = true}) async {
    repo.switchSpace(space);
    await repo.addPicked([file(name)]);
    if (filed) await repo.moveDocuments([repo.reviewQueue().last.id], 'other-documents');
  }

  await put(alpha.id, 'alpha paper.pdf');
  await put(alpha.id, 'alpha waiting.pdf', filed: false);
  await put(beta.id, 'beta paper.pdf');
  await put('home', 'my paper.pdf');
  return (bridge, repo, alpha, beta);
}

VaultDocument named(LiveRepository repo, String original) =>
    repo.documents().firstWhere((d) => d.originalName == original);

/// What each vault really holds, read afresh from storage.
Map<String, List<String>> stored(MemoryBridge bridge, List<VaultSpace> spaces) {
  final repo = LiveRepository(bridge);
  final out = <String, List<String>>{};
  for (final s in spaces) {
    repo.switchSpace(s.id);
    out[s.id] = [
      for (final d in repo.documents())
        if (d.spaceId.isEmpty || d.spaceId == s.id) d.originalName,
    ]..sort();
  }
  repo.dispose();
  return out;
}

void main() {
  test('Personal shows every company, and a company shows only its own', () async {
    final (_, repo, alpha, beta) = await family();
    expect(repo.showsAll, isTrue);
    expect({for (final d in repo.documents()) d.originalName: d.entity},
        {'my paper.pdf': 'Personal', 'alpha paper.pdf': 'Alpha Trading', 'beta paper.pdf': 'Beta Traders'});
    expect(repo.waitingCount, 1);
    expect(repo.reviewQueue().where((r) => r.decision == Decision.waiting).single.space, 'Alpha Trading');
    expect(repo.kpis().first.value, '3');
    expect(repo.pipeline().first.count, 4);
    expect(repo.recentActivity(limit: 50).map((a) => a.space).toSet(), {'Personal', 'Alpha Trading', 'Beta Traders'});
    expect(repo.intake().map((i) => i.space).toSet(), {'Personal', 'Alpha Trading', 'Beta Traders'});
    expect([for (final s in repo.summaries()) (s.space.name, s.filed, s.waiting)],
        [('Personal', 1, 0), ('Alpha Trading', 1, 1), ('Beta Traders', 1, 0)]);
    expect(repo.folders().where((f) => f.depth == 1).map((f) => f.key), ['@home', '@${alpha.id}', '@${beta.id}']);
    expect(repo.storage().filesInVault, 1, reason: 'cloud copies are counted per vault');

    repo.switchSpace(alpha.id);
    expect(repo.showsAll, isFalse);
    expect(repo.documents().single.originalName, 'alpha paper.pdf');
    expect(repo.documents().single.spaceId, isEmpty);
    expect(repo.waitingCount, 1);
  });

  test('changes made from Personal are kept in the company', () async {
    final (bridge, repo, alpha, beta) = await family();
    final waiting = repo.reviewQueue().firstWhere((r) => r.decision == Decision.waiting);
    await repo.approve(waiting.id, categoryCode: 'trade-license', year: '2026');
    expect(repo.waitingCount, 0);
    expect(repo.reviewQueue().any((r) => r.id == waiting.id && r.decision == Decision.filed), isTrue);
    await repo.renameDocument(named(repo, 'beta paper.pdf').id, 'Beta deed');
    expect(named(repo, 'beta paper.pdf').fileName, 'Beta deed.pdf');
    expect(await repo.preview(named(repo, 'beta paper.pdf').id), utf8.encode('beta paper.pdf'));
    expect(repo.busyMessage, isNull);

    final alphaDoc = named(repo, 'alpha paper.pdf').id;
    await repo.removeMany([alphaDoc, named(repo, 'my paper.pdf').id]);
    expect(repo.trash().map((d) => d.entity).toSet(), {'Alpha Trading', 'Personal'});
    await repo.restoreFromTrash(alphaDoc);
    expect(repo.trash(), hasLength(1));
    await repo.restoreFromTrash(repo.trash().single.id);
    expect(stored(bridge, [repo.spaces.first, alpha, beta]), {
      'home': ['my paper.pdf'],
      alpha.id: ['alpha paper.pdf', 'alpha waiting.pdf'],
      beta.id: ['beta paper.pdf'],
    });
  });

  test('Empty trash clears the Trash it lists, and nothing else', () async {
    final (bridge, repo, alpha, beta) = await family();
    await repo.removeMany([named(repo, 'alpha paper.pdf').id, named(repo, 'my paper.pdf').id]);
    await repo.emptyTrash();
    expect(repo.trash(), isEmpty);
    expect(stored(bridge, [repo.spaces.first, alpha, beta]),
        {'home': <String>[], alpha.id: <String>[], beta.id: ['beta paper.pdf']});
    expect(repo.waitingCount, 1);
  });

  test('files move between any two vaults and into the open Personal', () async {
    final (bridge, repo, alpha, beta) = await family();
    final personal = repo.spaces.first;
    // From two vaults at once, into a third.
    await repo.moveToVault([named(repo, 'alpha paper.pdf').id, named(repo, 'my paper.pdf').id], beta.id);
    expect(stored(bridge, [personal, alpha, beta]), {
      'home': <String>[],
      alpha.id: <String>[],
      beta.id: ['alpha paper.pdf', 'beta paper.pdf', 'my paper.pdf'],
    });
    // Into the vault on screen: a later save there must not lose it.
    await repo.moveToVault([named(repo, 'beta paper.pdf').id], 'home');
    await repo.renameDocument(named(repo, 'beta paper.pdf').id, 'Now mine');
    expect(named(repo, 'beta paper.pdf').entity, 'Personal');
    expect(await repo.preview(named(repo, 'beta paper.pdf').id), utf8.encode('beta paper.pdf'));
    expect(await repo.preview(named(repo, 'my paper.pdf').id), utf8.encode('my paper.pdf'));
    expect(stored(bridge, [personal, alpha, beta]), {
      'home': ['beta paper.pdf'],
      alpha.id: <String>[],
      beta.id: ['alpha paper.pdf', 'my paper.pdf'],
    });
    expect(repo.moveTargetsFor([named(repo, 'my paper.pdf').id]).map((w) => w.id), ['home', alpha.id]);
  });

  test('files added to a company from Personal are kept there', () async {
    final (bridge, repo, alpha, beta) = await family();
    bridge.nextPick = [file('new beta.pdf')];
    await repo.addFilesTo(beta.id);
    expect(repo.waitingCount, 2);
    expect(repo.reviewQueue().last.space, 'Beta Traders');
    expect(repo.busyMessage, isNull);
    expect(repo.activeId, 'home');
    expect(bridge.settings['active.v2.guest'], 'home');
    expect(alpha.id, isNot(beta.id));
  });

  test('the same file in two companies stays two documents', () async {
    final (bridge, repo, alpha, beta) = await family();
    repo.switchSpace(beta.id);
    await repo.addPicked([file('alpha paper.pdf')]);
    await repo.moveDocuments([repo.reviewQueue().last.id], 'other-documents');
    repo.switchSpace('home');
    final both = repo.documents().where((d) => d.originalName == 'alpha paper.pdf').toList();
    expect(both.map((d) => d.id).toSet(), hasLength(2));
    // Moving onto the copy that is there leaves both alone.
    await repo.moveToVault([both.firstWhere((d) => d.spaceId == alpha.id).id], beta.id);
    expect(repo.documents().where((d) => d.originalName == 'alpha paper.pdf'), hasLength(2));
    await repo.removeFromVault(both.firstWhere((d) => d.spaceId == beta.id).id);
    expect(stored(bridge, [alpha, beta]), {alpha.id: ['alpha paper.pdf'], beta.id: ['beta paper.pdf']});
  });

  test('a company\'s own categories, export and search work from Personal', () async {
    final (bridge, repo, alpha, _) = await family();
    final doc = named(repo, 'alpha paper.pdf');
    final made = repo.ownerOf([doc.id])!.createCategory('Alpha contracts').category!;
    await repo.moveDocuments([doc.id], made.code);
    expect(named(repo, 'alpha paper.pdf').docType, 'Alpha contracts');
    expect(repo.ownerOf([doc.id, named(repo, 'my paper.pdf').id]), isNull);
    final hits = DocumentHit.from(repo);
    expect(hits, hasLength(4));
    expect(hits.firstWhere((h) => h.id == doc.id).subtitle, startsWith('Alpha Trading · '));
    await repo.exportSelection(null);
    final names = ZipDecoder().decodeBytes(bridge.lastDownload!).files.map((f) => f.name.split('/')[1]).toSet();
    expect(names, {'Personal', 'Alpha Trading', 'Beta Traders'});
    expect(alpha.id, doc.spaceId);
  });

  for (final (label, size) in [('desktop', const Size(1440, 1000)), ('phone', const Size(360, 800))]) {
    testWidgets('the company of each file is shown · $label', (tester) async {
      final (bridge, _, _, beta) = (await tester.runAsync(family))!;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      bridge.writeSetting('whats_new.seen', currentAppVersion);
      Future<void> settle() async {
        for (var i = 0; i < 3; i++) {
          await tester.pump(const Duration(milliseconds: 450));
        }
        expect(tester.takeException(), isNull);
      }

      await tester.pumpWidget(SmartDocsApp(bridge: bridge));
      await settle();
      expect(find.text('Personal & companies'), findsOneWidget);
      final row = find.byKey(ValueKey('company-${beta.id}'));
      await tester.ensureVisible(row);
      await tester.tap(row);
      await settle();
      expect(find.text('Beta Traders'), findsWidgets);
      expect(find.text('Alpha Trading'), label == 'phone' ? findsNothing : findsOneWidget);
      expect(find.text('Belongs to'), findsOneWidget);
      expect(bridge.settings['active.v2.guest'], 'home');
    });
  }
}
