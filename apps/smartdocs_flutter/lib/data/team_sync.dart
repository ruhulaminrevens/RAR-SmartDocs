import 'package:flutter/foundation.dart';

/// A cloud workspace the signed-in person belongs to, shown as a team vault.
class TeamSpace {
  const TeamSpace({required this.id, required this.name, required this.kind, required this.role});

  final String id;
  final String name;
  final String kind;

  /// owner, admin, uploader or viewer.
  final String role;

  bool get canEdit => role == 'owner' || role == 'admin' || role == 'uploader';
}

/// The server keeps the role check; this says the change was not allowed.
class TeamSyncDenied implements Exception {
  const TeamSyncDenied();
}

/// What the vault needs from the server to share a document list with the
/// team. File bytes never go through here: only the list and its details.
abstract class TeamSync implements Listenable {
  /// Team vaults for the signed-in person. Empty when signed out.
  List<TeamSpace> get teamSpaces;

  /// False while the list of team vaults is still loading after sign-in.
  bool get teamSpacesKnown;

  /// Every document row of the workspace (snake_case keys, as stored).
  Future<List<Map<String, dynamic>>> pullDocuments(String workspaceId);

  /// Adds or changes one document; returns the stored row.
  /// Throws [TeamSyncDenied] when the person's role does not allow it.
  Future<Map<String, dynamic>> saveDocument(String workspaceId, Map<String, Object?> doc);

  /// Deletes a document that is already in Trash.
  Future<void> deleteDocument(String workspaceId, String sha256);

  /// Across every team vault this person belongs to: documents whose name or
  /// read text contains [query], or (with [expiringBefore]) filed documents
  /// that expire before that day. Rows carry workspace_id.
  Future<List<Map<String, dynamic>>> searchAll({String query = '', DateTime? expiringBefore});
}

/// A document found across the group, for the "All companies" panel.
class GroupHit {
  const GroupHit({required this.spaceId, required this.company, required this.docId, required this.fileName,
      required this.type, this.expires});

  final String spaceId;
  final String company;
  final String docId;
  final String fileName;
  final String type;
  final DateTime? expires;
}
