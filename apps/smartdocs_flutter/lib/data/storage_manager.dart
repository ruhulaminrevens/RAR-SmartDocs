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

  bool get oneDriveConnected => _oneDriveToken != null;
  bool get googleDriveConnected => _token != null;

  bool get _usesGoogleDrive =>
      primaryStorage == CloudProvider.googleDrive || secondaryStorage == CloudProvider.googleDrive;

  bool get _usesOneDrive =>
      primaryStorage == CloudProvider.oneDrive || secondaryStorage == CloudProvider.oneDrive;

  /// OneDrive AppFolder relative folder path: <Workspace>/<Category>/[Year].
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
      _oneDriveToken = token;
    } catch (e) {
      return 'OneDrive sign-in হয়নি ($e)।';
    }
    _changed();
    return syncToOneDrive();
  }

  Future<String?> disconnectOneDrive() async {
    if (_busy != null) return 'Wait for the current operation to finish.';
    _oneDriveToken = null;
    _changed();
    return 'OneDrive sync stopped. Existing OneDrive copies and permissions are unchanged.';
  }

  Future<String?> syncToOneDrive() async {
    if (_busy != null) return 'An operation is already in progress.';
    if (_oneDriveToken == null) return connectOneDrive();
    final pending = _filed.where((d) => !d.oneDriveVerified && d.local).toList();
    if (pending.isEmpty) return 'সব file OneDrive-এ আছে, যাচাইও হয়েছে।';
    var ok = 0, failed = 0;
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
        }
      }
    } finally {
      _setBusy(null);
    }
    return failed == 0
        ? '$okটা file OneDrive-এ folder অনুযায়ী রাখা ও SHA-256 যাচাই হয়েছে।'
        : '$okটা OneDrive-এ গেছে, $failedটা যায়নি। পরে আবার চেষ্টা করুন।';
  }

  Future<bool> _uploadOneDrive(LocalDoc d, {bool notify = true}) async {
    final bytes = await bridge.loadOriginal(_blob(d.id));
    if (bytes == null) {
      d.oneDriveError = 'original not on this device';
      _save();
      return false;
    }
    try {
      final r = await bridge.oneDriveUpload(
        token: _oneDriveToken!,
        folders: _oneDriveFolders(d),
        name: d.newName,
        mime: d.mime,
        bytes: bytes,
      );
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
      if ('$e'.contains('401')) _oneDriveToken = null;
    }
    _save();
    if (notify) _changed();
    return d.oneDriveVerified;
  }

  /// Syncs/migrates all unverified local filed documents to every configured and
  /// currently connected cloud provider (Google Drive, OneDrive, or both).
  Future<String?> syncAllClouds() async {
    if (_busy != null) return 'An operation is already in progress.';
    final wantGoogle = _token != null && (_usesGoogleDrive || !_usesOneDrive);
    final wantOneDrive = _oneDriveToken != null && (_usesOneDrive || !_usesGoogleDrive);
    if (!wantGoogle && !wantOneDrive) {
      return 'আগে Google Drive অথবা OneDrive connect করুন।';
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
    return messages.isEmpty ? null : messages.join(' · ');
  }

  Future<String?> openInOneDrive(String id) async {
    final d = _find(id);
    if (d?.oneDriveLink == null || d!.oneDriveLink!.isEmpty) {
      return 'এই file এখনো OneDrive-এ যায়নি।';
    }
    bridge.openLink(d.oneDriveLink!);
    return null;
  }
}
