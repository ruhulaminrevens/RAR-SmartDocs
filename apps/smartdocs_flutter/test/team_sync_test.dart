import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/data/local_vault.dart';
import 'package:smartdocs/data/team_sync.dart';
import 'package:smartdocs/platform/bridge.dart';
import 'package:smartdocs/platform/bridge_memory.dart';

PickedFile file(String name, String content) => PickedFile(
    name: name, path: name, mime: 'application/pdf', bytes: Uint8List.fromList(utf8.encode(content)));

/// One shared server for every "device" in a test, with the same role rules
/// as supabase/migrations/20261221000200_team_documents.sql.
class FakeServer {
  final rows = <String, Map<String, dynamic>>{};
  var clock = 0;
}

class FakeTeam extends ChangeNotifier implements TeamSync {
  FakeTeam(this.server, this.user, this.role);
  final FakeServer server;
  final String user;
  String role;
  bool signedIn = true;
  bool offline = false;

  @override
  bool get teamSpacesKnown => true;

  @override
  List<TeamSpace> get teamSpaces =>
      signedIn ? [TeamSpace(id: 'ws1', name: 'Team Docs Ltd', kind: 'company', role: role)] : const [];

  void signOut() {
    signedIn = false;
    notifyListeners();
  }

  @override
  Future<List<Map<String, dynamic>>> pullDocuments(String workspaceId) async {
    if (offline) throw StateError('offline');
    return [for (final r in server.rows.values) Map.of(r)];
  }

  @override
  Future<Map<String, dynamic>> saveDocument(String workspaceId, Map<String, Object?> doc) async {
    if (offline) throw StateError('offline');
    if (!['owner', 'admin', 'uploader'].contains(role)) throw const TeamSyncDenied();
    final sha = doc['sha256'] as String;
    final old = server.rows[sha];
    final trash = doc['trashed'] as bool?;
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
    server.rows[sha] = row;
    return Map.of(row);
  }

  @override
  Future<void> deleteDocument(String workspaceId, String sha256) async {
    final old = server.rows[sha256];
    if (old == null) return;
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
}
