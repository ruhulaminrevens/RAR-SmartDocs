/// Keeping Google Drive connected for days (ADR 0015).
///
/// A browser-only Google token lasts about an hour. When the person is signed
/// in to SmartDocs, Drive is instead linked once through the `drive-token`
/// Edge Function, which keeps Google's refresh token in Supabase Vault and
/// hands the app a fresh hour-long token whenever it asks.
library;

class DriveGrant {
  const DriveGrant({required this.token, required this.expiresIn, this.email = ''});

  final String token;
  final Duration expiresIn;

  /// The Google account that was linked, when Google said.
  final String email;
}

/// Why the server could not give a token; [relink] means Google no longer
/// accepts the saved link and the person has to connect Drive once more.
class DriveLinkError implements Exception {
  const DriveLinkError(this.code, [this.message = '']);

  final String code;
  final String message;

  bool get relink => code == 'relink' || code == 'not_linked' || code == 'no_refresh_token';

  @override
  String toString() => message.isEmpty ? code : message;
}

abstract class DriveLink {
  /// Signed in to SmartDocs, so Drive can be linked through the server.
  bool get canLinkDrive;

  /// Exchanges the one-time code from Google's popup and keeps the link.
  Future<DriveGrant> linkDrive(String code);

  /// A fresh token for the linked Drive, or null when none is linked.
  Future<DriveGrant?> driveToken();

  /// Revokes the link at Google and forgets it on the server.
  Future<void> unlinkDrive();
}
