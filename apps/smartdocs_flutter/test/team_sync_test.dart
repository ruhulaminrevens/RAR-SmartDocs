import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/data/local_vault.dart';
import 'package:smartdocs/data/models.dart';
import 'package:smartdocs/data/team_sync.dart';
import 'package:smartdocs/platform/bridge.dart';
import 'package:smartdocs/platform/bridge_memory.dart';
import 'package:smartdocs/theme/app_theme.dart';
import 'package:smartdocs/ui/widgets/group_panel.dart';

PickedFile file(String name, String content) => PickedFile(
    name: name, path: name, mime: 'application/pdf', bytes: Uint8List.fromList(utf8.encode(content)));

/// One shared server for every "device" in a test, with the same role rules
/// as supabase/migrations/20261221000200_team_documents.sql.
class FakeServer {
  final rows = <String, Map<String, dynamic>>{};
  var clock = 0;
}

class FakeTeam extends ChangeNotifier implements TeamSync {
  FakeTeam(this.server, this.user, this.role, {this.companies = const []});
  final FakeServer server;
  final String user;
  String role;

  /// Extra sister companies (id, name) this person also belongs to.
  final List<(String, String)> companies;
  bool signedIn = true;
  bool offline = false;

  @override
  bool get teamSpacesKnown => true;

  @override
  List<TeamSpace> get teamSpaces =>
      signedIn
          ? [
              TeamSpace(id: 'ws1', name: 'Team Docs Ltd', kind: 'company', role: role),
              for (final (id, name) in companies) TeamSpace(id: id, name: name, kind: 'company', role: role),
            ]
          : const [];

  final otherRows = <String, Map<String, Map<String, dynamic>>>{};

  static const _restrictedCodes = {
    'nid', 'passport', 'birth', 'marriage', 'deed', 'visa', 'identity', 'health', 'bank',
  };

  bool _canSeeRow(Map<String, dynamic> r) {
    if (role == 'owner' || role == 'admin') return true;
    return !_restrictedCodes.contains(r['category_code']);
  }

  @override
  Future<List<Map<String, dynamic>>> searchAll({String query = '', DateTime? expiringBefore}) async {
    final all = [
      for (final r in server.rows.values) {...r, 'workspace_id': 'ws1'},
      for (final e in otherRows.entries)
        for (final r in e.value.values) {...r, 'workspace_id': e.key},
    ];
    return [
      for (final r in all)
        if (_canSeeRow(r) &&
            r['trashed_at'] == null &&
            (expiringBefore != null
                ? (r['expires_on'] != null && !DateTime.parse(r['expires_on'] as String).isAfter(expiringBefore))
                : '${r['file_name']} ${r['ocr_text']}'.toLowerCase().contains(query.toLowerCase())))
          r,
    ];
  }

  void signOut() {
    signedIn = false;
    notifyListeners();
  }

  Map<String, Map<String, dynamic>> _rows(String ws) => ws == 'ws1' ? server.rows : otherRows.putIfAbsent(ws, () => {});

  @override
  Future<List<Map<String, dynamic>>> pullDocuments(String workspaceId) async {
    if (offline) throw StateError('offline');
    return [for (final r in _rows(workspaceId).values) if (_canSeeRow(r)) Map.of(r)];
  }

  @override
  Future<Map<String, dynamic>> saveDocument(String workspaceId, Map<String, Object?> doc) async {
    if (offline) throw StateError('offline');
    if (!['owner', 'admin', 'uploader'].contains(role)) throw const TeamSyncDenied();
    final sha = doc['sha256'] as String;
    final rows = _rows(workspaceId);
    final old = rows[sha];
    final trash = doc['trashed'] as bool?;
    final targetCat = (doc['category_code'] as String?) ?? (old?['category_code'] as String?) ?? 'other-documents';
    if (role != 'owner' && role != 'admin' &&
        (_restrictedCodes.contains(targetCat) || (old != null && _restrictedCodes.contains(old['category_code'])))) {
      throw const TeamSyncDenied();
    }
    if (old != null && role == 'uploader' && old['added_by'] != user &&
        ((trash != null && trash != (old['trashed_at'] != null)) || old['status'] != 'waiting')) {
      throw const TeamSyncDenied();
    }
    String? nz(Object? v) => (v == null || v == '') ? null : '$v';
    final row = <String, dynamic>{
      ...?old,
      'sha256': sha,
      if (old == null) 'original_name': doc['original_name'],
      if (old == null) 'mime': doc['mime'],
      if (old == null) 'size_bytes': doc['size_bytes'],
      if (old == null) 'source': doc['source'],
      if (old == null) 'added_by': user,
      if (old == null) 'added_at': DateTime.utc(2026, 12, 21, 8).toIso8601String(),
      'file_name': doc['file_name'],
      'category_code': doc['category_code'],
      'year': nz(doc['year']),
      'expires_on': nz(doc['expires_on']),
      'status': doc['status'],
      'confidence': doc['confidence'],
      'ocr_text': doc['ocr_text'],
      'drive_file_id': nz(doc['drive_file_id']) ?? old?['drive_file_id'],
      'drive_link': nz(doc['drive_link']) ?? old?['drive_link'],
      'drive_verified': doc['drive_verified'],
      'trashed_at': trash == true ? (old?['trashed_at'] ?? DateTime.utc(2026, 12, 21, 9).toIso8601String()) : null,
    };
    rows[sha] = row;
    return Map.of(row);
  }

  @override
  Future<void> deleteDocument(String workspaceId, String sha256) async {
    final old = server.rows[sha256];
    if (old == null) return;
    if (_restrictedCodes.contains(old['category_code']) && role != 'owner' && role != 'admin') {
      throw const TeamSyncDenied();
    }
    if (!(role == 'owner' || role == 'admin' || (role == 'uploader' && old['added_by'] == user))) {
      throw const TeamSyncDenied();
    }
    if (old['trashed_at'] == null) throw StateError('not_in_trash');
    server.rows.remove(sha256);
  }
}

void main() {
  late FakeServer server;
  final now = DateTime(2026, 12, 21, 14);

  LiveRepository device(FakeTeam team) {
    final repo = LiveRepository(MemoryBridge(), clock: () => now)
      ..teamAutoSync = false
      ..team = team;
    repo.switchSpace('cloud:ws1');
    addTearDown(repo.dispose);
    return repo;
  }

  setUp(() => server = FakeServer());

  test('team vault shows up as a vault and opens by name', () {
    final a = device(FakeTeam(server, 'alice', 'owner'));
    expect(a.isTeamSpace, isTrue);
    expect(a.workspace.name, 'Team Docs Ltd');
    expect(a.spaces.last.detail, 'Team · Owner');
  });

  test('a document added on one device appears on another, without its file', () async {
    final a = device(FakeTeam(server, 'alice', 'owner'));
    final b = device(FakeTeam(server, 'bob', 'uploader'));
    await a.addPicked([file('Trade_License_2026.pdf', 'tl')]);
    await a.syncTeam();
    expect(server.rows, hasLength(1));

    await b.syncTeam();
    final doc = b.documents().single;
    expect(doc.fileName, a.documents().single.fileName);
    expect(doc.hasOriginal, isFalse);
    expect(await b.downloadOriginal(doc.id), contains('device-এ আছে'));
  });

  test('a review on one device reaches the other', () async {
    final a = device(FakeTeam(server, 'alice', 'owner'));
    final b = device(FakeTeam(server, 'bob', 'uploader'));
    await a.addPicked([file('photo.pdf', 'p')]);
    await a.syncTeam();
    await b.syncTeam();
    final id = b.reviewQueue().single.id;
    await b.approve(id, categoryCode: 'tin', year: '2026');
    await b.syncTeam();
    await a.syncTeam();
    expect(a.documents().single.docType, 'TIN');
    expect(a.waitingCount, 0);
  });

  test('Trash and delete forever reach every device', () async {
    final a = device(FakeTeam(server, 'alice', 'owner'));
    final b = device(FakeTeam(server, 'bob', 'viewer'));
    await a.addPicked([file('Trade_License_2026.pdf', 'tl')]);
    await a.syncTeam();
    final id = a.documents().single.id;
    await a.removeFromVault(id);
    await a.syncTeam();
    await b.syncTeam();
    expect(b.documents(), isEmpty);
    expect(b.trash().single.id, id);

    expect(await a.deleteForever(id), isNotNull);
    expect(server.rows, isEmpty);
    await b.syncTeam();
    expect(b.trash(), isEmpty);
  });

  test('a viewer only looks', () async {
    final v = device(FakeTeam(server, 'vera', 'viewer'));
    expect(v.canEditVault, isFalse);
    expect(await v.addPicked([file('a.pdf', 'a')]), contains('Viewer'));
    expect(v.isEmpty, isTrue);
  });

  test('a change the role does not allow is undone on the next pull', () async {
    final a = device(FakeTeam(server, 'alice', 'owner'));
    final b = device(FakeTeam(server, 'bob', 'uploader'));
    await a.addPicked([file('Trade_License_2026.pdf', 'tl')]);
    await a.syncTeam();
    await b.syncTeam();
    final id = b.documents().single.id;
    await b.removeFromVault(id); // not his, and already filed
    expect(await b.syncTeam(), contains('অনুমতি নেই'));
    await b.syncTeam();
    expect(b.documents().single.id, id);
    expect(b.trash(), isEmpty);
    expect(server.rows[id]!['trashed_at'], isNull);
  });

  test('adding the same file on another device keeps it there too', () async {
    final a = device(FakeTeam(server, 'alice', 'owner'));
    final b = device(FakeTeam(server, 'bob', 'uploader'));
    await a.addPicked([file('Trade_License_2026.pdf', 'tl')]);
    await a.syncTeam();
    await b.syncTeam();
    await b.addPicked([file('copy.pdf', 'tl')]);
    expect(b.documents().single.hasOriginal, isTrue);
    expect(server.rows, hasLength(1));
  });

  test('offline: the change waits and goes up later', () async {
    final team = FakeTeam(server, 'alice', 'owner');
    final a = device(team);
    team.offline = true;
    await a.addPicked([file('Trade_License_2026.pdf', 'tl')]);
    expect(await a.syncTeam(), contains('sync হয়নি'));
    expect(a.documents(), hasLength(1));
    team.offline = false;
    await a.syncTeam();
    expect(server.rows, hasLength(1));
  });

  test('signing out leaves the team vault for this device\'s own vault', () {
    final team = FakeTeam(server, 'alice', 'owner');
    final a = device(team);
    team.signOut();
    expect(a.isTeamSpace, isFalse);
    expect(a.activeId, 'home');
    expect(a.spaces.where((s) => s.team), isEmpty);
  });

  test('nothing from the team is stored in this device\'s own vault', () async {
    final team = FakeTeam(server, 'alice', 'owner');
    final a = device(team);
    await a.addPicked([file('Trade_License_2026.pdf', 'tl')]);
    a.switchSpace('home');
    expect(a.documents(), isEmpty);
    expect(a.isEmpty, isTrue);
  });

  group('company group', () {
    FakeTeam groupTeam() => FakeTeam(server, 'alice', 'owner', companies: const [
          ('ws2', 'North Example Ltd'),
          ('ws3', 'South Example Ltd'),
          ('ws4', 'Delta Example Corp'),
        ]);

    test('a document naming a sister company goes to that company', () async {
      final team = groupTeam();
      final a = device(team);
      final bridge = a.bridge as MemoryBridge;
      bridge.texts['tl.pdf'] = 'Trade License 2026. Name of the business: North Example Ltd';
      final msg = await a.addPicked([file('tl.pdf', 'x')]);
      expect(msg, contains('North Example Ltd'));
      expect(team.otherRows['ws2'], hasLength(1));
      expect(server.rows, isEmpty);
    });

    test('a document naming two companies stays where it was added', () async {
      final team = groupTeam();
      final a = device(team);
      (a.bridge as MemoryBridge).texts['inv.pdf'] = 'Invoice from South Example Ltd to Delta Example Corp';
      await a.addPicked([file('inv.pdf', 'x')]);
      await a.syncTeam();
      expect(server.rows, hasLength(1));
      expect(team.otherRows.values.every((m) => m.isEmpty), isTrue);
    });

    test('a shorter name inside a longer one does not count as a second company', () async {
      final team = FakeTeam(server, 'alice', 'owner', companies: const [('ws2', 'North Example Ltd'), ('ws5', 'North')]);
      final a = device(team);
      (a.bridge as MemoryBridge).texts['tl.pdf'] = 'Trade License: North Example Ltd';
      await a.addPicked([file('tl.pdf', 'x')]);
      expect(team.otherRows['ws2'], hasLength(1));
    });

    test('personal vaults never send documents to a company', () async {
      final team = groupTeam();
      final repo = LiveRepository(MemoryBridge(), clock: () => now)
        ..teamAutoSync = false
        ..team = team;
      addTearDown(repo.dispose);
      repo.switchSpace(repo.ensureSpace('Family', 'personal').id);
      (repo.bridge as MemoryBridge).texts['salary.pdf'] = 'Salary certificate, Delta Example Corp';
      await repo.addPicked([file('salary.pdf', 'x')]);
      expect(repo.documents().length + repo.reviewQueue().length, 1);
      expect(team.otherRows.values.every((m) => m.isEmpty), isTrue);
    });

    test('search and renewals cover every company', () async {
      final team = groupTeam();
      final a = device(team);
      team.otherRows['ws3'] = {
        'c' * 64: {'sha256': 'c' * 64, 'file_name': 'BIN Certificate.pdf', 'category_code': 'bin', 'ocr_text': 'bin 123456789',
          'expires_on': '2027-01-10', 'status': 'filed', 'trashed_at': null},
      };
      final found = await a.groupSearch('123456789');
      expect(found.single.company, 'South Example Ltd');
      expect(found.single.spaceId, 'cloud:ws3');
      final soon = await a.groupRenewals();
      expect(soon.single.fileName, 'BIN Certificate.pdf');
      await a.openCompany('cloud:ws3');
      expect(a.workspace.name, 'South Example Ltd');
      expect(a.documents().single.fileName, 'BIN Certificate.pdf');
    });
  });

  testWidgets('All companies panel fits a phone and opens a document', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final team = FakeTeam(server, 'alice', 'owner', companies: const [('ws3', 'South Example Ltd')]);
    team.otherRows['ws3'] = {
      'c' * 64: {'sha256': 'c' * 64, 'file_name': 'Trade License 2026 with a long name.pdf', 'category_code': 'trade-license',
        'ocr_text': '', 'expires_on': '2027-01-10', 'status': 'filed', 'trashed_at': null},
    };
    final repo = LiveRepository(MemoryBridge(), clock: () => now)
      ..teamAutoSync = false
      ..team = team;
    addTearDown(repo.dispose);
    String? opened;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(body: SingleChildScrollView(child: GroupPanel(live: repo, now: () => now, onOpen: (s, d) => opened = '$s/$d'))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Trade License 2026 with a long name.pdf'), findsOneWidget);
    expect(find.text('20 days'), findsOneWidget);
    await tester.tap(find.text('Trade License 2026 with a long name.pdf'));
    expect(opened, 'cloud:ws3/${'c' * 64}');
    expect(tester.takeException(), isNull);
  });

  group('sensitive document OCR privacy and role-based access', () {
    test('default policy keeps restricted category OCR local for admin while hiding row from uploader and viewer', () async {
      final owner = device(FakeTeam(server, 'alice', 'owner'));
      final admin = device(FakeTeam(server, 'carol', 'admin'));
      final uploader = device(FakeTeam(server, 'dave', 'uploader'));
      final viewer = device(FakeTeam(server, 'bob', 'viewer'));
      (owner.bridge as MemoryBridge).texts['NID_card.pdf'] = 'National ID 1990123456789 confidential';
      await owner.addPicked([file('NID_card.pdf', 'nid-bytes')]);
      final id = owner.reviewQueue().single.id;
      await owner.approve(id, categoryCode: 'nid');
      await owner.syncTeam();

      expect(server.rows[id]!['ocr_text'], '');
      expect(owner.documents().single.searchText, contains('1990123456789'));
      expect(owner.documents().single.ocrProtectedByPolicy, isTrue);

      await admin.syncTeam();
      expect(admin.documents().single.fileName, owner.documents().single.fileName);
      expect(admin.documents().single.searchText, isNot(contains('1990123456789')));

      await uploader.syncTeam();
      expect(uploader.documents(), isEmpty);

      await viewer.syncTeam();
      expect(viewer.documents(), isEmpty);
      expect(await viewer.groupSearch('NID'), isEmpty);
    });

    test('uploader cannot file into restricted categories and demoted admin keeps local original bytes', () async {
      final uploaderTeam = FakeTeam(server, 'dave', 'uploader');
      final uploader = device(uploaderTeam);
      await uploader.addPicked([file('unknown.pdf', 'u-bytes')]);
      final revId = uploader.reviewQueue().single.id;
      final blocked = await uploader.approve(revId, categoryCode: 'passport');
      expect(blocked, contains('Team Owner ও Admin'));
      expect(uploader.documents(), isEmpty);

      // Admin adds NID, syncs, then is demoted to uploader: row leaves team list but local original stays intact.
      final adminTeam = FakeTeam(server, 'carol', 'admin');
      final admin = device(adminTeam);
      await admin.addPicked([file('NID_card.pdf', 'carol-nid')]);
      final nidId = admin.reviewQueue().single.id;
      await admin.approve(nidId, categoryCode: 'nid');
      await admin.syncTeam();
      expect(admin.documents(), hasLength(1));

      adminTeam.role = 'uploader';
      await admin.syncTeam();
      expect(admin.documents(), isEmpty);
      expect((admin.bridge as MemoryBridge).originals, isNotEmpty);
    });

    test('per-document keep OCR local scrubs previously synced text on next sync', () async {
      final a = device(FakeTeam(server, 'alice', 'owner'));
      final b = device(FakeTeam(server, 'bob', 'viewer'));
      (a.bridge as MemoryBridge).texts['Trade_License_2026.pdf'] = 'Trade License secret clause 9988';
      await a.addPicked([file('Trade_License_2026.pdf', 'tl-bytes')]);
      await a.syncTeam();
      final id = a.documents().single.id;
      expect(server.rows[id]!['ocr_text'], contains('9988'));

      final msg = await a.setDocumentOcrPrivate(id, true);
      expect(msg, contains('device-এ থাকবে'));
      await a.syncTeam();
      expect(server.rows[id]!['ocr_text'], '');
      expect(a.documents().single.searchText, contains('9988'));

      await b.syncTeam();
      expect(b.documents().single.searchText, isNot(contains('9988')));
    });

    test('vault-level OcrSyncPolicy.none prevents all OCR text sync and persists', () async {
      final a = device(FakeTeam(server, 'alice', 'owner'));
      a.setOcrSyncPolicy(OcrSyncPolicy.none);
      (a.bridge as MemoryBridge).texts['BIN_certificate.pdf'] = 'BIN 112233445';
      await a.addPicked([file('BIN_certificate.pdf', 'bin-bytes')]);
      await a.syncTeam();
      final id = a.documents().single.id;
      expect(server.rows[id]!['ocr_text'], '');
      expect(a.documents().single.searchText, contains('112233445'));
      expect(a.ocrSyncPolicy, OcrSyncPolicy.none);
    });
  });
}
