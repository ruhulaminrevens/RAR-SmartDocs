part of 'local_vault.dart';

/// Multi-Cloud Storage Manager: per-vault Primary Storage, Secondary Backup
/// cloud mirror, Auto-Sync toggle, Backup Schedule reminder, and folder-organized
/// OneDrive filing with SHA-256 verification.
extension MultiCloudStorage on LiveRepository {
  CloudProvider get primaryStorage => CloudProvider.values
      .where((p) => p.name == bridge.readSetting('${_prefix}storage.primary'))
      .firstOrNull ??
      CloudProvider.googleDrive;

  void setPrimaryStorage(CloudProvider provider) {
    if (_busy != null) return;
    bridge.writeSetting('${_prefix}storage.primary', provider.name);
    if (provider != CloudProvider.local && secondaryStorage == provider) {
      bridge.writeSetting('${_prefix}storage.secondary', CloudProvider.local.name);
    }
    _changed();
  }

  CloudProvider get secondaryStorage {
    final stored = CloudProvider.values
        .where((p) => p.name == bridge.readSetting('${_prefix}storage.secondary'))
        .firstOrNull ??
        CloudProvider.local;
    if (stored != CloudProvider.local && stored == primaryStorage) {
      return CloudProvider.local;
    }
    return stored;
  }

  void setSecondaryStorage(CloudProvider provider) {
    if (_busy != null) return;
    if (provider != CloudProvider.local && provider == primaryStorage) return;
    bridge.writeSetting('${_prefix}storage.secondary', provider.name);
    _changed();
  }

  bool get autoSync => bridge.readSetting('${_prefix}storage.auto_sync') != 'false';

  void setAutoSync(bool enabled) {
    if (_busy != null) return;
    bridge.writeSetting('${_prefix}storage.auto_sync', enabled ? 'true' : 'false');
    _changed();
  }

  BackupSchedule get backupSchedule => BackupSchedule.values
      .where((s) => s.name == bridge.readSetting('${_prefix}backup.schedule'))
      .firstOrNull ??
      BackupSchedule.manual;

  void setBackupSchedule(BackupSchedule schedule) {
    if (_busy != null) return;
    bridge.writeSetting('${_prefix}backup.schedule', schedule.name);
    _changed();
  }

  /// True when a scheduled backup interval has elapsed since the last verified
  /// backup (local download or cloud backup).
  bool get isBackupDue {
    final schedule = backupSchedule;
    if (schedule == BackupSchedule.manual || _docs.where((d) => d.decision != Decision.rejected).isEmpty) {
      return false;
    }
    final raw = bridge.readSetting('${_prefix}backup.last_at');
    if (raw == null) return true;
    final last = DateTime.tryParse(raw);
    if (last == null) return true;
    return _clock().difference(last).inDays >= schedule.days;
  }

  String get backupScheduleStatus {
    final schedule = backupSchedule;
    if (schedule == BackupSchedule.manual) return 'Manual backup only';
    final raw = bridge.readSetting('${_prefix}backup.last_at');
    if (raw == null) return '${schedule.label} · Backup due now';
    final last = DateTime.tryParse(raw);
    if (last == null) return '${schedule.label} · Backup due now';
    final elapsed = _clock().difference(last).inDays;
    if (elapsed >= schedule.days) return '${schedule.label} · Overdue (${elapsed}d since last backup)';
    final left = schedule.days - elapsed;
    return '${schedule.label} · Next reminder in ${left}d';
  }

  void _recordBackupTimestamp() {
    try {
      bridge.writeSetting('${_prefix}backup.last_at', _clock().toUtc().toIso8601String());
    } catch (_) {}
  }

  bool get oneDriveConnected => _oneDriveToken != null || bridge.oneDriveRenewable;

  /// Makes sure a OneDrive access token is ready: renews it silently from the
  /// kept refresh token when the hour has run out or none is in hand.
  Future<bool> _ensureOneDrive({bool force = false}) async {
    final fresh = _oneDriveToken != null && (_oneDriveUntil == null || _oneDriveUntil!.isAfter(_clock()));
    if (fresh && !force) return true;
    final scope = _prefix;
    final renewed = await bridge.oneDriveRenew();
    if (scope != _prefix) return false;
    if (renewed != null) {
      _useOneDriveToken(renewed);
      return true;
    }
    if (_oneDriveToken != null && (force || !fresh)) {
      _oneDriveToken = null;
      _oneDriveUntil = null;
      _forgetCloud('onedrive');
      _changed();
    }
    return false;
  }

  void _useOneDriveToken(String token) {
    _oneDriveToken = token;
    _oneDriveUntil = _clock().add(const Duration(minutes: 55));
    _keepCloud('onedrive', {'token': token, 'until': _oneDriveUntil!.toIso8601String()});
  }
  bool get googleDriveConnected => _token != null;
  bool get webDavConnected => _webDavSession != null;
  bool get dropboxConnected => _dropboxToken != null;

  /// Saved non-secret WebDAV server URL & username hints (password is never saved).
  String get webDavSavedUrl => bridge.readSetting('${_prefix}webdav.url') ?? '';
  String get webDavSavedUser => bridge.readSetting('${_prefix}webdav.user') ?? '';
  String get dropboxAccountLabel => _dropboxAccount ?? 'Connected';

  bool get _usesOneDrive =>
      primaryStorage == CloudProvider.oneDrive || secondaryStorage == CloudProvider.oneDrive;

  bool get _usesWebDav =>
      primaryStorage == CloudProvider.webDav || secondaryStorage == CloudProvider.webDav;

  bool get _usesDropbox =>
      primaryStorage == CloudProvider.dropbox || secondaryStorage == CloudProvider.dropbox;

  bool _shouldSync(CloudProvider p) {
    final active = {
      if (primaryStorage != CloudProvider.local) primaryStorage,
      if (secondaryStorage != CloudProvider.local) secondaryStorage,
    };
    if (active.isEmpty) return true;
    return active.contains(p);
  }

  /// OneDrive AppFolder relative folder path: `Workspace/Category/[Year]`.
  /// Stored inside OneDrive's Apps/RAR SmartDocs approot.
  List<String> _oneDriveFolders(LocalDoc d) {
    final c = _cat(d);
    return [_wsName, c.folder, if (c.perYear && d.year != null) d.year!];
  }

  Future<StorageQuota?> localStorageQuota() => bridge.storageQuota();

  Future<String?> connectOneDrive() async {
    if (!bridge.oneDriveConfigured) {
      return 'OneDrive যুক্ত করার সুবিধা এই environment-এ চালু নেই।';
    }
    try {
      final scope = _prefix;
      final token = await bridge.oneDriveSignIn();
      if (scope != _prefix || !allowDrops) return 'Workspace changed. Please reconnect.';
      _useOneDriveToken(token);
    } catch (e) {
      return 'OneDrive sign-in হয়নি ($e)।';
    }
    _changed();
    return syncToOneDrive();
  }

  Future<String?> disconnectOneDrive() async {
    if (_busy != null) return 'Wait for the current operation to finish.';
    _oneDriveToken = null;
    _oneDriveUntil = null;
    _forgetCloud('onedrive');
    bridge.oneDriveForget();
    _changed();
    return 'OneDrive sync stopped. Existing OneDrive copies and permissions are unchanged.';
  }

  Future<String?> syncToOneDrive() async {
    if (_busy != null) return 'An operation is already in progress.';
    if (!await _ensureOneDrive()) return connectOneDrive();
    final pending = _filed.where((d) => !d.oneDriveVerified && d.local).toList();
    if (pending.isEmpty) return 'সব file OneDrive-এ আছে, যাচাইও হয়েছে।';
    var ok = 0, failed = 0;
    String? reason;
    try {
      for (var i = 0; i < pending.length; i++) {
        _setBusy('OneDrive-এ রাখছি ${i + 1} of ${pending.length}: ${pending[i].newName}');
        if (_oneDriveToken == null) {
          failed += pending.length - i;
          break;
        }
        if (await _uploadOneDrive(pending[i], notify: false)) {
          ok++;
        } else {
          failed++;
          final e = pending[i].oneDriveError;
          if (reason == null && e != null) reason = oneDriveProblemText(e);
        }
      }
    } finally {
      _setBusy(null);
    }
    return failed == 0
        ? '$okটা file OneDrive-এ folder অনুযায়ী রাখা ও SHA-256 যাচাই হয়েছে।'
        : '$okটা OneDrive-এ গেছে, $failedটা যায়নি। ${reason ?? 'পরে আবার চেষ্টা করুন।'}';
  }

  Future<bool> _uploadOneDrive(LocalDoc d, {bool notify = true}) async {
    final bytes = await bridge.loadOriginal(_blob(d.id));
    if (bytes == null) {
      d.oneDriveError = 'original not on this device';
      _save();
      return false;
    }
    try {
      if (!await _ensureOneDrive()) throw StateError('OneDrive 401 sign-in ended');
      Future<CloudUpload> send() => bridge.oneDriveUpload(
            token: _oneDriveToken!,
            folders: _oneDriveFolders(d),
            name: d.newName,
            mime: d.mime,
            bytes: bytes,
          );
      CloudUpload r;
      try {
        r = await send();
      } catch (e) {
        // The hour ran out mid-way: renew once and send again.
        if (!'$e'.contains('401') || !await _ensureOneDrive(force: true)) rethrow;
        r = await send();
      }
      d.oneDriveId = r.fileId;
      d.oneDriveLink = r.link;
      d.oneDriveVerified = r.sha256.toLowerCase() == d.id;
      d.oneDriveError = d.oneDriveVerified ? null : 'checksum did not match';
      d.log(
        d.oneDriveVerified ? 'Verified in OneDrive' : 'OneDrive copy did not match',
        'sha256 ${d.id.substring(0, 6)}…${d.id.substring(d.id.length - 4)}',
        _clock(),
      );
    } catch (e) {
      d.oneDriveError = '$e';
      d.oneDriveVerified = false;
      d.log('OneDrive-এ যায়নি', oneDriveProblemText('$e'), _clock());
      if ('$e'.contains('401')) {
        _oneDriveToken = null;
        _oneDriveUntil = null;
        _forgetCloud('onedrive');
      }
    }
    _save();
    if (notify) _changed();
    return d.oneDriveVerified;
  }

  // ---- WebDAV / Nextcloud (Self-hosted / Office NAS) ----------------------

  Future<String?> connectWebDav({
    required String serverUrl,
    required String username,
    required String password,
    bool allowLocalhost = false,
  }) async {
    if (_busy != null) return 'An operation is already in progress.';
    final Uri uri;
    try {
      uri = validateWebDavUrl(serverUrl, allowLocalhost: allowLocalhost);
    } catch (e) {
      return '$e'.replaceFirst('FormatException: ', '');
    }
    final session = WebDavSession(baseUrl: uri, username: username.trim(), password: password);
    _setBusy('Verifying WebDAV / Nextcloud connection…');
    try {
      await webDavClient.verify(session);
      _webDavSession = session;
      bridge.writeSetting('${_prefix}webdav.url', uri.toString());
      bridge.writeSetting('${_prefix}webdav.user', session.username);
      // Kept on this device so a reload does not disconnect; Disconnect wipes it.
      _keepCloud('webdav', {'url': uri.toString(), 'user': session.username, 'password': password});
    } catch (e) {
      return 'WebDAV / Nextcloud connect হয়নি ($e)। Server CORS ও App Password দেখুন।';
    } finally {
      _setBusy(null);
    }
    _changed();
    return syncToWebDav();
  }

  Future<String?> disconnectWebDav() async {
    if (_busy != null) return 'Wait for the current operation to finish.';
    _webDavSession = null;
    _forgetCloud('webdav');
    _changed();
    return 'WebDAV / Nextcloud disconnected. Saved password removed from this device; server files unchanged.';
  }

  Future<String?> syncToWebDav() async {
    if (_busy != null) return 'An operation is already in progress.';
    if (_webDavSession == null) return 'Connect WebDAV / Nextcloud under Storage first.';
    final pending = _filed.where((d) => !d.webDavVerified && d.local).toList();
    if (pending.isEmpty) return 'সব file WebDAV / Nextcloud-এ আছে, যাচাইও হয়েছে।';
    var ok = 0, failed = 0;
    try {
      for (var i = 0; i < pending.length; i++) {
        _setBusy('WebDAV-এ রাখছি ${i + 1} of ${pending.length}: ${pending[i].newName}');
        if (_webDavSession == null) {
          failed += pending.length - i;
          break;
        }
        if (await _uploadWebDav(pending[i], notify: false)) {
          ok++;
        } else {
          failed++;
        }
      }
    } finally {
      _setBusy(null);
    }
    return failed == 0
        ? '$okটা file WebDAV / Nextcloud-এ folder অনুযায়ী রাখা ও SHA-256 যাচাই হয়েছে।'
        : '$okটা WebDAV-এ গেছে, $failedটা যায়নি। পরে আবার চেষ্টা করুন।';
  }

  Future<bool> _uploadWebDav(LocalDoc d, {bool notify = true}) async {
    final session = _webDavSession;
    if (session == null) return false;
    final bytes = await bridge.loadOriginal(_blob(d.id));
    if (bytes == null) {
      d.webDavError = 'original not on this device';
      _save();
      return false;
    }
    try {
      final r = await webDavClient.upload(
        session: session,
        folders: _folders(d),
        name: d.newName,
        mime: d.mime,
        bytes: bytes,
      );
      d.webDavLink = r.link;
      d.webDavVerified = r.sha256.toLowerCase() == d.id;
      d.webDavError = d.webDavVerified ? null : 'checksum did not match';
      d.log(
        d.webDavVerified ? 'Verified in WebDAV / Nextcloud' : 'WebDAV copy did not match',
        'sha256 ${d.id.substring(0, 6)}…${d.id.substring(d.id.length - 4)}',
        _clock(),
      );
    } catch (e) {
      d.webDavError = '$e';
      if ('$e'.contains('401')) {
        _webDavSession = null;
        _forgetCloud('webdav');
      }
    }
    _save();
    if (notify) _changed();
    return d.webDavVerified;
  }

  // ---- Dropbox (API v2 with content_hash verification) --------------------

  Future<String?> connectDropbox(String accessToken) async {
    if (_busy != null) return 'An operation is already in progress.';
    final clean = accessToken.trim();
    if (clean.length < 16) return 'Enter a valid Dropbox access token.';
    _setBusy('Verifying Dropbox session…');
    try {
      final label = await dropboxClient.verifyToken(clean);
      _dropboxToken = clean;
      _dropboxAccount = label;
      _keepCloud('dropbox', {'token': clean, 'account': label});
    } catch (e) {
      return 'Dropbox connect হয়নি ($e)।';
    } finally {
      _setBusy(null);
    }
    _changed();
    return syncToDropbox();
  }

  Future<String?> disconnectDropbox() async {
    if (_busy != null) return 'Wait for the current operation to finish.';
    _dropboxToken = null;
    _dropboxAccount = null;
    _forgetCloud('dropbox');
    _changed();
    return 'Dropbox disconnected. Token cleared from memory; Dropbox files unchanged.';
  }

  Future<String?> syncToDropbox() async {
    if (_busy != null) return 'An operation is already in progress.';
    if (_dropboxToken == null) return 'Connect Dropbox under Storage first.';
    final pending = _filed.where((d) => !d.dropboxVerified && d.local).toList();
    if (pending.isEmpty) return 'সব file Dropbox-এ আছে, যাচাইও হয়েছে।';
    var ok = 0, failed = 0;
    try {
      for (var i = 0; i < pending.length; i++) {
        _setBusy('Dropbox-এ রাখছি ${i + 1} of ${pending.length}: ${pending[i].newName}');
        if (_dropboxToken == null) {
          failed += pending.length - i;
          break;
        }
        if (await _uploadDropbox(pending[i], notify: false)) {
          ok++;
        } else {
          failed++;
        }
      }
    } finally {
      _setBusy(null);
    }
    return failed == 0
        ? '$okটা file Dropbox-এ folder অনুযায়ী রাখা ও content_hash যাচাই হয়েছে।'
        : '$okটা Dropbox-এ গেছে, $failedটা যায়নি। পরে আবার চেষ্টা করুন।';
  }

  Future<bool> _uploadDropbox(LocalDoc d, {bool notify = true}) async {
    final token = _dropboxToken;
    if (token == null) return false;
    final bytes = await bridge.loadOriginal(_blob(d.id));
    if (bytes == null) {
      d.dropboxError = 'original not on this device';
      _save();
      return false;
    }
    try {
      final r = await dropboxClient.upload(
        token: token,
        folders: _folders(d),
        name: d.newName,
        bytes: bytes,
      );
      final expectedHash = dropboxContentHash(bytes);
      d.dropboxPath = r.pathDisplay;
      d.dropboxVerified = r.contentHash == expectedHash;
      d.dropboxError = d.dropboxVerified ? null : 'content_hash did not match';
      d.log(
        d.dropboxVerified ? 'Verified in Dropbox' : 'Dropbox copy did not match',
        'hash ${expectedHash.substring(0, 6)}…${expectedHash.substring(expectedHash.length - 4)}',
        _clock(),
      );
    } catch (e) {
      d.dropboxError = '$e';
      if ('$e'.contains('401')) {
        _dropboxToken = null;
        _dropboxAccount = null;
        _forgetCloud('dropbox');
      }
    }
    _save();
    if (notify) _changed();
    return d.dropboxVerified;
  }

  // ---- Multi-cloud orchestration ------------------------------------------

  Future<void> _autoSyncConnectedClouds() async {
    if (_token != null && _shouldSync(CloudProvider.googleDrive)) await syncToCloud();
    if (oneDriveConnected && _shouldSync(CloudProvider.oneDrive)) await syncToOneDrive();
    if (_webDavSession != null && _shouldSync(CloudProvider.webDav)) await syncToWebDav();
    if (_dropboxToken != null && _shouldSync(CloudProvider.dropbox)) await syncToDropbox();
  }

  Future<String?> _uploadToConnectedClouds(LocalDoc d) async {
    // Drive access may have lapsed a moment ago: renew it first, so the file
    // goes now instead of waiting for a tap on Sync.
    if (_token == null && _shouldSync(CloudProvider.googleDrive)) await _refreshDrive();
    final wantDrive = _token != null && _shouldSync(CloudProvider.googleDrive);
    if (oneDriveConnected && _shouldSync(CloudProvider.oneDrive)) await _ensureOneDrive();
    final wantOne = _oneDriveToken != null && _shouldSync(CloudProvider.oneDrive);
    final wantDav = _webDavSession != null && _shouldSync(CloudProvider.webDav);
    final wantDbx = _dropboxToken != null && _shouldSync(CloudProvider.dropbox);
    final count = [wantDrive, wantOne, wantDav, wantDbx].where((b) => b).length;
    if (count == 0) return null;
    final failures = <String>[];
    _setBusy(count > 1 ? 'Verifying cloud copies…' : 'Verifying cloud copy…');
    try {
      if (wantDrive && !await _upload(d)) failures.add('Drive');
      if (wantOne && !await _uploadOneDrive(d)) failures.add('OneDrive');
      if (wantDav && !await _uploadWebDav(d)) failures.add('WebDAV');
      if (wantDbx && !await _uploadDropbox(d)) failures.add('Dropbox');
    } finally {
      _setBusy(null);
    }
    if (failures.isNotEmpty) return 'Saved locally. ${failures.join(" & ")} verification failed.';
    return null;
  }

  /// Syncs/migrates all unverified local filed documents to every configured and
  /// currently connected cloud provider (Google Drive, OneDrive, WebDAV, Dropbox).
  Future<String?> syncAllClouds() async {
    if (_busy != null) return 'An operation is already in progress.';
    final wantGoogle = _token != null && _shouldSync(CloudProvider.googleDrive);
    final wantOneDrive = oneDriveConnected && _shouldSync(CloudProvider.oneDrive);
    final wantWebDav = _webDavSession != null && _shouldSync(CloudProvider.webDav);
    final wantDropbox = _dropboxToken != null && _shouldSync(CloudProvider.dropbox);
    if (!wantGoogle && !wantOneDrive && !wantWebDav && !wantDropbox) {
      return 'আগে Google Drive, OneDrive, WebDAV অথবা Dropbox connect করুন।';
    }
    final messages = <String>[];
    if (wantGoogle) {
      final m = await syncToCloud();
      if (m != null) messages.add(m);
    }
    if (wantOneDrive) {
      final m = await syncToOneDrive();
      if (m != null) messages.add(m);
    }
    if (wantWebDav) {
      final m = await syncToWebDav();
      if (m != null) messages.add(m);
    }
    if (wantDropbox) {
      final m = await syncToDropbox();
      if (m != null) messages.add(m);
    }
    return messages.isEmpty ? null : messages.join(' · ');
  }

  Future<String?> openInOneDrive(String id) async {
    if (HeadView._elsewhere(id)) return _readAt(id, (r, own) => r.openInOneDrive(own));
    final d = _find(id);
    if (d?.oneDriveLink == null || d!.oneDriveLink!.isEmpty) {
      return 'এই file এখনো OneDrive-এ যায়নি।';
    }
    bridge.openLink(d.oneDriveLink!);
    return null;
  }

  // ---- Keeping connections across reloads and app updates ----------------
  // Each vault keeps its own cloud sessions on this device. Tokens that run
  // out are kept only until their end; Disconnect removes them at once.

  String _cloudKey(String provider) => '${_prefix}$provider.session.v1';

  void _keepCloud(String provider, Map<String, String> session) =>
      bridge.writeSetting(_cloudKey(provider), jsonEncode(session));

  void _forgetCloud(String provider) => bridge.writeSetting(_cloudKey(provider), '{}');

  Map<String, dynamic>? _readCloud(String provider) {
    try {
      final raw = bridge.readSetting(_cloudKey(provider));
      if (raw == null) return null;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final until = DateTime.tryParse((m['until'] as String?) ?? '');
      if (until != null && !until.isAfter(_clock())) return null;
      return m.isEmpty ? null : m;
    } catch (_) {
      return null;
    }
  }

  void _restoreClouds() {
    final od = _readCloud('onedrive');
    if (_oneDriveToken == null && od?['token'] is String) {
      _oneDriveToken = od!['token'] as String;
      _oneDriveUntil = DateTime.tryParse((od['until'] as String?) ?? '');
    }
    final db = _readCloud('dropbox');
    if (_dropboxToken == null && db?['token'] is String) {
      _dropboxToken = db!['token'] as String;
      _dropboxAccount = db['account'] as String?;
    }
    final dav = _readCloud('webdav');
    if (_webDavSession == null && dav?['url'] is String) {
      try {
        _webDavSession = WebDavSession(
          baseUrl: Uri.parse(dav!['url'] as String),
          username: (dav['user'] as String?) ?? '',
          password: (dav['password'] as String?) ?? '',
        );
      } catch (_) {
        _forgetCloud('webdav');
      }
    }
  }
}
