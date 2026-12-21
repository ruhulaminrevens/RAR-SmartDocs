part of 'local_vault.dart';

const _limit = 128 * 1024 * 1024;
const _metadataLimit = 8 * 1024 * 1024;

/// Length-prefixed JSON followed by original bytes. No archive paths, executable
/// links, session credentials or provider state are imported from backups.
enum BackupTarget {
  microsoft('OneDrive'), google('Google Drive'), both('Both clouds');
  const BackupTarget(this.label);
  final String label;
}

extension VaultBackup on LiveRepository {
  BackupTarget get backupTarget => BackupTarget.values.where(
    (t) => t.name == bridge.readSetting('${_prefix}backup.target')).firstOrNull ?? BackupTarget.microsoft;

  void chooseBackupTarget(BackupTarget target) {
    if (_busy != null || teamWorkspaceId != null) return;
    bridge.writeSetting('${_prefix}backup.target',target.name);
    _changed();
  }

  String lastVerified(String provider) =>
      bridge.readSetting('${_prefix}backup.verified.$provider') ?? 'No verified snapshot yet';

  Future<String?> backupToCloud(Future<bool> Function(Uint8List) microsoft) async {
    final destination = backupTarget;
    final google = destination != BackupTarget.microsoft;
    final token = _token;
    final source = _prefix;
    if (google && token == null) return 'Connect Google Drive under Storage first.';
    return backup(upload:(bytes) async {
      final results = <String>[];
      void record(String key,String name) {
        try {
          bridge.writeSetting('${source}backup.verified.$key',
            '${_clock().toLocal().toString().split(".").first} · ${bytes.length} bytes');
          results.add('$name verified');
        } catch (_) {
          results.add('$name verified (history unavailable)');
        }
      }
      if (google && source == _prefix && token == _token) {
        try {
          final copy = await bridge.driveUpload(token:token!,
            folders:['RAR SmartDocs',_wsName,'Backups'],
            name:'SmartDocs-${_clock().millisecondsSinceEpoch}.smartdocs',
            mime:'application/octet-stream',bytes:bytes);
          if (copy.md5 != md5.convert(bytes).toString()) {
            results.add('Google Drive checksum mismatch');
          } else {
            record('google','Google Drive');
          }
        } catch (_) {
          results.add('Google Drive not verified. Reconnect and retry.');
        }
      }
      if (source != _prefix) return 'Vault changed. Check backup history.';
      if (destination != BackupTarget.google) {
        try {
          if (await microsoft(bytes)) {
            record('microsoft','OneDrive');
          } else {
            results.add('OneDrive cancelled');
          }
        } catch (_) {
          results.add('OneDrive not verified. Check consent, pop-ups and storage.');
        }
      }
      return results.join(' · ');
    });
  }

  Future<String?> backup({bool jsonFile = false, Future<String?> Function(Uint8List)? upload}) async {
    if ((jsonFile || upload != null) && teamWorkspaceId != null) return 'Select a local vault for cloud or JSON backup.';
    if (_busy != null) return 'Please finish the current operation.';
    final source = _prefix;
    final docs = _docs.where((d) => d.decision != Decision.rejected).toList();
    if (docs.isEmpty) return 'No documents to back up.';
    _setBusy('Preparing backup…');
    try {
      final header = utf8.encode(jsonEncode({
        'format': 'SmartDocs/1', 'kind': _wsKind, 'name': _wsName,
        'files': [for (final d in docs) d.toJson()
          ..removeWhere((k, _) => k.startsWith('cloud') || k == 'syncHash' || k == 'history' || k == 'path')]
      }));
      final data = BytesBuilder(copy: false);
      data.add((ByteData(4)..setUint32(0, header.length)).buffer.asUint8List());
      data.add(header);
      if (header.length > _metadataLimit || docs.length > 5000 ||
          docs.fold<int>(data.length, (n, d) => n + d.size) > _limit) {
        return 'Backup exceeds 128 MiB or the metadata limit. Export smaller ZIP selections.';
      }
      for (final d in docs) {
        if (source != _prefix) return 'Vault changed. Try again.';
        final bytes = await bridge.loadOriginal(_blob(d.id));
        if (bytes == null || bytes.length != d.size || sha256.convert(bytes).toString() != d.id) {
          return 'Missing or damaged original. No incomplete backup was saved.';
        }
        data.add(bytes);
      }
      if (source != _prefix) return 'Vault changed. Try again.';
      if (upload != null) return await upload(data.takeBytes());
      if (jsonFile) {
        if (data.length > 90 * 1024 * 1024) return 'Use the binary backup for large vaults.';
        final payload = data.takeBytes();
        final output = utf8.encode(jsonEncode({
          'schema': 'SmartDocs-JSON/1',
          'database': jsonDecode(utf8.decode(header)),
          'originalsBase64': base64Encode(Uint8List.sublistView(payload, header.length + 4)),
        }));
        if (output.length > _limit) return 'JSON exceeds 128 MiB.';
        bridge.download('SmartDocs-${_clock().millisecondsSinceEpoch}.json',
          Uint8List.fromList(output), 'application/json');
        return 'Exported ${docs.length} documents. Keep this JSON private.';
      }
      bridge.download('SmartDocs-${_safeSegment(_wsName)}-${_clock().millisecondsSinceEpoch}.smartdocs',
        data.takeBytes(), 'application/octet-stream');
      return 'Backup prepared · ${docs.length} files. Keep this unencrypted file private.';
    } finally {
      _setBusy(null);
    }
  }

  Future<String?> restore(Future<bool> Function(String, int) confirm, {Future<Uint8List?> Function()? cloudPick}) async {
    if (_busy != null) return 'Please finish the current operation.';
    _setBusy('Checking backup…');
    try {
      final source = _prefix;
      if (cloudPick != null && teamWorkspaceId != null) return 'Select a local vault.';
      final picked = await (cloudPick ?? bridge.pickBackup)();
      if (_prefix != source) return 'Vault changed. Try again.';
      if (picked == null) return null;
      var data = picked;

      if (data.length < 5 || data.length > _limit) throw const FormatException();
      if (data.first == 123) {
        if (teamWorkspaceId != null) return 'Select a local vault for JSON import.';
        final json = jsonDecode(utf8.decode(data)) as Map;
        if (json['schema'] != 'SmartDocs-JSON/1') throw const FormatException();
        final manifest = utf8.encode(jsonEncode(json['database']));
        if (manifest.length > _metadataLimit) throw const FormatException();
        final binary = BytesBuilder(copy: false)
          ..add((ByteData(4)..setUint32(0, manifest.length)).buffer.asUint8List())
          ..add(manifest)
          ..add(base64Decode(json['originalsBase64'] as String));
        data = binary.takeBytes();
      }
      final length = ByteData.sublistView(data).getUint32(0);
      if (length > _metadataLimit || length + 4 > data.length) throw const FormatException();
      var offset = 4 + length;
      final header = jsonDecode(utf8.decode(data.sublist(4, offset))) as Map;
      if (header['format'] != 'SmartDocs/1') throw const FormatException();
      if (header['kind'] != _wsKind) return 'Select a matching Personal or Business vault before restoring.';
      final files = header['files'] as List;
      if (files.isEmpty || files.length > 5000) throw const FormatException();
      final pending = <LocalDoc, Uint8List>{};
      final seen = {..._docs.map((d) => d.id), ..._trash.map((d) => d.id)};
      for (final file in files) {
        final clean = Map<String, dynamic>.from(file as Map)
          ..removeWhere((k, _) => const {'local','syncHash','trashedAt','path','history'}.contains(k));
        final d = LocalDoc.fromJson(clean);
        if (d.size < 1 || d.size > 50 * 1024 * 1024 || offset + d.size > data.length ||
            d.originalName.length > 512 || d.originalName.isEmpty ||
            RegExp(r'[/\\\x00-\x1f]').hasMatch(d.originalName) ||
            !RegExp(r'\.(pdf|png|jpe?g|webp|gif|bmp|tiff?|hei[cf]|vcf)$',caseSensitive:false).hasMatch(d.originalName) ||
            !RegExp(r'^(application/(pdf|octet-stream)|image/(jpeg|png|webp|gif|bmp|tiff|heic|heif)|text/(x-)?vcard)$').hasMatch(d.mime) ||
            !categories.any((c) => c.code == d.categoryCode) ||
            (d.year != null && !RegExp(r'^[0-9]{4}$').hasMatch(d.year!)) ||
            d.confidence < 0 || d.confidence > 100 || d.text.length > 4000 ||
            d.decision == Decision.rejected) {
          throw const FormatException();
        }
        final bytes = Uint8List.sublistView(data, offset, offset + d.size);
        offset += d.size;
        if (sha256.convert(bytes).toString() != d.id) throw const FormatException();
        if (seen.add(d.id)) {
          d.cloudId = d.cloudLink = d.cloudError = null;
          d.cloudVerified = false;
          d.history.clear();
          d.log('Restored', 'Local copy · SHA-256 checked', _clock());
          d.newName = _name(d, _cat(d));
          pending[d] = bytes;
        }
      }
      if (offset != data.length) throw const FormatException();
      if (pending.isEmpty) return 'All files already present. No changes.';
      if (!await confirm(header['name'] as String, pending.length)) return null;
      if (source != _prefix) return 'Vault changed. Try again.';
      final saved = <String>[];
      try {
        for (final e in pending.entries) {
          await bridge.saveOriginal(_blob(e.key.id), e.value);
          saved.add(e.key.id);
        }
        _docs.addAll(pending.keys);
        _save();
        _token = null;
      } catch (_) {
        _docs.removeWhere(pending.containsKey);
        for (final id in saved) {
          await bridge.deleteOriginal(_blob(id));
        }
        return 'Restore failed. Check browser storage.';
      }
      return 'Restored ${pending.length} · skipped ${files.length - pending.length}. Reconnect Drive after review.';
    } catch (_) {
      return 'Invalid or damaged backup. No documents imported.';
    } finally {
      _setBusy(null);
    }
  }
}
