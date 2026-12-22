part of 'local_vault.dart';

/// Team vaults: a cloud workspace shown as a vault. Every member sees the
/// same document list on every device. Only the list and its details (name,
/// type, dates, status, read text, Drive link) are shared through the
/// server; each file's bytes stay on the device that added it and in that
/// person's own Google Drive.
///
/// Sync is simple and safe: pull every row, take the server's version of
/// anything not changed here since the last sync, then push what did change
/// here. A change the server refuses (role) is undone on the next pull.
extension TeamVault on LiveRepository {
  static const teamPrefix = 'cloud:';

  /// Connects the vault to the signed-in account's team workspaces.
  set team(TeamSync? value) {
    if (identical(_team, value)) return;
    _team?.removeListener(_teamListener);
    _team = value;
    _team?.addListener(_teamListener);
    _onTeam();
  }

  bool get isTeamSpace => _space.startsWith(teamPrefix);
  String? get teamWorkspaceId => isTeamSpace ? _space.substring(teamPrefix.length) : null;

  TeamSpace? get _teamSpace {
    final id = teamWorkspaceId;
    if (id == null) return null;
    for (final t in _team?.teamSpaces ?? const <TeamSpace>[]) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// owner, admin, uploader or viewer in a team vault; null elsewhere.
  String? get teamRole => _teamSpace?.role;

  /// Whether this person may add or change documents in the active vault.
  bool get canEditVault => !isTeamSpace || (_teamSpace?.canEdit ?? false);

  /// Only workspace owners and admins may view or manage sensitive/restricted
  /// document categories (NID, Passport, Bank, Medical, Deed, Visa, Birth/Marriage)
  /// in a team vault. Enforced at the database level via RLS & RPCs too.
  bool get canAccessRestrictedInTeam =>
      !isTeamSpace || teamRole == 'owner' || teamRole == 'admin';

  String get viewerNote => 'এই team vault-এ আপনি শুধু দেখতে পারেন (Viewer)। নথি যোগ বা বদলাতে owner-কে role বদলাতে বলুন।';

  String get restrictedRoleNote =>
      'সংবেদনশীল নথি (NID, Passport, Bank, Medical, Deed, Visa) শুধু Team Owner ও Admin দেখতে ও যোগ করতে পারেন।';

  /// Last sync problem in the active team vault, for a quiet note.
  String? get teamError => isTeamSpace ? _teamError : null;

  void _onTeam() {
    final team = _team;
    if (isTeamSpace) {
      final known = team == null || team.teamSpacesKnown;
      final here = _teamSpace;
      if (known && here == null) {
        // Signed out, or no longer a member: back to this device's own vault.
        _activate('home');
        return;
      }
      if (here != null && (here.name != _wsName || here.kind != _wsKind)) {
        _wsName = here.name;
        _wsKind = here.kind;
      }
      _schedulePull(Duration.zero);
    }
    _changed();
  }

  /// Called after the active vault changes (see spaces.dart).
  void _afterActivate() {
    _pushTimer?.cancel();
    _pullTimer?.cancel();
    _teamError = null;
    if (!isTeamSpace) return;
    final here = _teamSpace;
    if (here != null) {
      _wsName = here.name;
      _wsKind = here.kind;
    }
    _schedulePull(Duration.zero);
  }

  void _teamChangedLocally() {
    if (!isTeamSpace || _team == null || !teamAutoSync) return;
    _pushTimer?.cancel();
    _pushTimer = Timer(const Duration(milliseconds: 600), () => syncTeam());
  }

  void _schedulePull(Duration after) {
    if (!isTeamSpace || _team == null || !teamAutoSync) return;
    _pullTimer?.cancel();
    _pullTimer = Timer(after, () async {
      await syncTeam();
      // Keep the list fresh while this vault is open.
      _schedulePull(const Duration(seconds: 45));
    });
  }

  /// How many team vaults (companies) this person has.
  int get teamCount => _team?.teamSpaces.length ?? 0;

  List<GroupHit> _hits(List<Map<String, dynamic>> rows) {
    final names = {for (final t in _team?.teamSpaces ?? const <TeamSpace>[]) t.id: t};
    return [
      for (final r in rows)
        if (names[r['workspace_id']] case final t?)
          GroupHit(
            spaceId: '$teamPrefix${t.id}',
            company: t.name,
            docId: r['sha256'] as String,
            fileName: (r['file_name'] as String?) ?? '',
            type: categoryByCode(categoriesFor(t.kind), (r['category_code'] as String?) ?? otherCode).en,
            expires: DateTime.tryParse((r['expires_on'] as String?) ?? ''),
          ),
    ];
  }

  /// Search every company at once (name and read text).
  Future<List<GroupHit>> groupSearch(String query) async {
    final team = _team;
    if (team == null) return const [];
    return _hits(await team.searchAll(query: query));
  }

  /// Filed documents in every company that expire within [days] (or already have).
  Future<List<GroupHit>> groupRenewals({int days = 90}) async {
    final team = _team;
    if (team == null) return const [];
    return _hits(await team.searchAll(expiringBefore: _clock().add(Duration(days: days))));
  }

  /// Opens a company's vault and brings in its latest list.
  Future<void> openCompany(String spaceId) async {
    if (_space != spaceId) switchSpace(spaceId);
    await syncTeam();
  }

  /// Group routing: a document added to a company vault that clearly names
  /// another of this person's companies goes to that company's team vault.
  /// Needs the full company name in the file name or text; the longest name
  /// wins, and two different companies named means it stays here.
  VaultSpace? _companyRoute(PickedFile file, String text) {
    if (_wsKind != 'company') return null;
    // Sister companies: shared team vaults and this device's own business vaults.
    final candidates = <VaultSpace>[
      for (final t in _team?.teamSpaces ?? const <TeamSpace>[])
        if (t.kind == 'company' && t.canEdit) VaultSpace('$teamPrefix${t.id}', t.name, t.kind, role: t.role),
      for (final w in _localSpaces)
        if (w.kind == 'company' && w.id != _space) w,
    ];
    if (candidates.isEmpty) return null;
    String words(String s) =>
        normalizeText(s).replaceAll(RegExp(r'[^\p{L}\p{N}\p{M}]+', unicode: true), ' ').trim();
    final head = text.length > 20000 ? text.substring(0, 20000) : text;
    final hay = ' ${words('${file.name} $head')} ';
    bool named(String name) {
      final n = words(name);
      return n.length >= 5 && hay.contains(' $n ');
    }

    final hits = [for (final t in candidates) if (named(t.name)) t]
      ..sort((a, b) => words(b.name).length.compareTo(words(a.name).length));
    if (hits.isEmpty) return null;
    final best = hits.first;
    final bestWords = words(best.name);
    // Another company named that is not part of the best name: unclear.
    if (hits.skip(1).any((t) => !' $bestWords '.contains(' ${words(t.name)} '))) return null;
    // This vault's own company is named at least as fully: keep it here.
    if (named(_wsName) && words(_wsName).length >= bestWords.length) return null;
    if (best.id == _space) return null;
    return best;
  }

  /// Vault-level policy controlling whether OCR text is synced to Supabase.
  /// Defaults to [OcrSyncPolicy.nonSensitiveOnly] so restricted categories
  /// (NID, Passport, Bank, Medical, Deed, Visa, Birth/Marriage) stay local.
  OcrSyncPolicy get ocrSyncPolicy => OcrSyncPolicy.values
      .where((p) => p.name == bridge.readSetting('${_prefix}privacy.ocr_sync'))
      .firstOrNull ??
      OcrSyncPolicy.nonSensitiveOnly;

  void setOcrSyncPolicy(OcrSyncPolicy policy) {
    if (_busy != null) return;
    bridge.writeSetting('${_prefix}privacy.ocr_sync', policy.name);
    _teamChangedLocally();
    _changed();
  }

  /// True when [d]'s OCR text must stay on this device and NOT be sent to Supabase.
  bool isOcrPrivateForTeam(LocalDoc d) {
    if (d.ocrPrivate) return true;
    return switch (ocrSyncPolicy) {
      OcrSyncPolicy.none => true,
      OcrSyncPolicy.nonSensitiveOnly => _cat(d).restricted,
      OcrSyncPolicy.all => false,
    };
  }

  /// Toggles per-document OCR privacy. When enabled, OCR text stays local and
  /// is scrubbed from Supabase on the next team sync.
  Future<String?> setDocumentOcrPrivate(String id, bool keepLocal) async {
    if (HeadView._elsewhere(id)) return _changeAt([id], (r, own) => r.setDocumentOcrPrivate(own.single, keepLocal));
    final d = _find(id);
    if (d == null) return null;
    if (!canEditVault) return viewerNote;
    if (d.ocrPrivate == keepLocal) return null;
    d.ocrPrivate = keepLocal;
    d.log(
      keepLocal ? 'OCR kept local-only' : 'OCR sharing allowed',
      keepLocal ? 'Extracted text will not be synced to Supabase' : 'Follows vault OCR privacy policy',
      _clock(),
    );
    _save();
    _changed();
    return keepLocal
        ? 'এই নথির OCR লেখা শুধু এই device-এ থাকবে; Supabase-এ sync হবে না।'
        : 'এই নথির OCR privacy vault-এর নিয়ম অনুযায়ী চলবে।';
  }

  Map<String, Object?> _payload(LocalDoc d) {
    String cut(String s, int n) => s.length <= n ? s : s.substring(0, n);
    String day(DateTime t) =>
        '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
    return {
      'sha256': d.id,
      'original_name': cut(d.originalName, 255),
      'file_name': cut(d.newName, 255),
      'mime': cut(d.mime, 100),
      'size_bytes': d.size,
      'category_code': d.categoryCode,
      'year': d.year ?? '',
      'expires_on': d.expiry == null ? '' : day(d.expiry!),
      'status': d.decision.name,
      'confidence': d.confidence.clamp(0, 100),
      'source': d.source.name,
      'ocr_text': isOcrPrivateForTeam(d) ? '' : cut(d.text, 4000),
      'drive_file_id': d.cloudId ?? '',
      'drive_link': d.cloudLink ?? '',
      'drive_verified': d.cloudVerified,
      'trashed': d.trashedAt != null,
    };
  }

  String _hashOf(LocalDoc d) => sha256.convert(utf8.encode(jsonEncode(_payload(d)))).toString();

  void _applyRow(LocalDoc d, Map<String, dynamic> r) {
    d.newName = (r['file_name'] as String?) ?? d.newName;
    d.categoryCode = (r['category_code'] as String?) ?? d.categoryCode;
    d.year = r['year'] as String?;
    final exp = r['expires_on'] as String?;
    d.expiry = exp == null ? null : DateTime.tryParse(exp);
    d.decision = Decision.values.firstWhere((x) => x.name == r['status'], orElse: () => d.decision);
    d.confidence = (r['confidence'] as num?)?.toInt() ?? d.confidence;
    final remoteText = r['ocr_text'] as String?;
    if (remoteText != null && (remoteText.isNotEmpty || !d.local || !isOcrPrivateForTeam(d))) {
      d.text = remoteText;
    }
    final link = r['drive_link'] as String?;
    if (link != null && link.isNotEmpty) {
      d.cloudLink = link;
      d.cloudId = (r['drive_file_id'] as String?) ?? d.cloudId;
      d.cloudVerified = (r['drive_verified'] as bool?) ?? d.cloudVerified;
    }
    final trashed = r['trashed_at'] as String?;
    if (trashed == null) {
      d.trashedAt = null;
    } else {
      d.trashedAt ??= DateTime.tryParse(trashed)?.toLocal() ?? _clock();
    }
  }

  LocalDoc _docFromRow(Map<String, dynamic> r) {
    final added = DateTime.tryParse((r['added_at'] as String?) ?? '')?.toLocal() ?? _clock();
    final name = (r['original_name'] as String?) ?? 'document';
    final d = LocalDoc(
      id: r['sha256'] as String,
      originalName: name,
      path: name,
      mime: (r['mime'] as String?) ?? '',
      size: (r['size_bytes'] as num?)?.toInt() ?? 0,
      addedAt: added,
      source: IntakeSource.values.firstWhere((x) => x.name == r['source'], orElse: () => IntakeSource.upload),
      categoryCode: (r['category_code'] as String?) ?? otherCode,
      confidence: 0,
      decision: Decision.waiting,
      newName: name,
      text: '',
      autoFiled: false,
      local: false,
    );
    _applyRow(d, r);
    d.log('Added by the team', 'File is on the device of the person who added it', added);
    return d;
  }

  /// Puts [d] in the vault or in Trash, matching its trashedAt.
  void _place(LocalDoc d) {
    _docs.remove(d);
    _trash.remove(d);
    if (d.trashedAt == null) {
      _docs.add(d);
    } else {
      _trash.insert(0, d);
    }
  }

  /// Pulls the team's list and pushes changes made here. Safe to call often.
  Future<String?> syncTeam() async {
    final team = _team;
    final ws = teamWorkspaceId;
    if (team == null || ws == null) return null;
    if (_syncing) {
      _syncAgain = true;
      return null;
    }
    final scope = _prefix;
    _syncing = true;
    var denied = 0;
    try {
      final rows = await team.pullDocuments(ws);
      if (scope != _prefix) return null;
      final mine = {for (final d in [..._docs, ..._trash]) d.id: d};
      final seen = <String>{};
      for (final r in rows) {
        final id = r['sha256'] as String?;
        if (id == null) continue;
        seen.add(id);
        final local = mine[id];
        if (local == null) {
          final d = _docFromRow(r);
          d.syncHash = _hashOf(d);
          _place(d);
        } else if (local.syncHash == null || _hashOf(local) == local.syncHash) {
          _applyRow(local, r);
          local.syncHash = _hashOf(local);
          _place(local);
        }
      }
      for (final d in mine.values) {
        if (!seen.contains(d.id) && d.syncHash != null) {
          // If the user was demoted from owner/admin, RLS hides restricted rows;
          // remove from team list without wiping local originals on their device.
          _docs.remove(d);
          _trash.remove(d);
          if (d.local && (canAccessRestrictedInTeam || !_cat(d).restricted)) {
            await bridge.deleteOriginal(_blob(d.id));
          }
        }
      }
      if (canEditVault) {
        for (final d in [..._docs, ..._trash]) {
          if (d.syncHash != null && _hashOf(d) == d.syncHash) continue;
          if (!canAccessRestrictedInTeam && _cat(d).restricted) {
            denied++;
            continue;
          }
          try {
            final row = await team.saveDocument(ws, _payload(d));
            if (scope != _prefix) return null;
            _applyRow(d, row);
            d.syncHash = _hashOf(d);
            _place(d);
          } on TeamSyncDenied {
            denied++;
            d.syncHash = null; // the server's version wins on the next pull
          }
        }
      }
      _teamError = null;
    } catch (e) {
      if (scope != _prefix) return null;
      _teamError = 'Team vault sync হয়নি। Internet ফিরলে নিজে থেকে আবার চেষ্টা করবে।';
      return _teamError;
    } finally {
      _syncing = false;
      if (scope == _prefix) {
        _persist();
        _persistTrash();
        _changed();
      }
      if (_syncAgain) {
        _syncAgain = false;
        _teamChangedLocally();
      }
    }
    return denied == 0 ? null : '$deniedটা বদল team vault-এ রাখা যায়নি, কারণ আপনার role-এ অনুমতি নেই।';
  }
}
