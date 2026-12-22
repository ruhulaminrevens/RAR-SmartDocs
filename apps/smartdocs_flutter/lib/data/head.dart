part of 'local_vault.dart';

/// One vault in the Head view, with what it holds.
class VaultSummary {
  const VaultSummary({required this.space, required this.filed, required this.waiting, required this.expiring});
  final VaultSpace space;
  final int filed;
  final int waiting;

  /// Filed documents that have expired or expire within 60 days.
  final int expiring;
}

/// The person's main Personal vault is the head of all vaults on this device:
/// while it is open, the screens show every vault's documents together, each
/// with the vault it belongs to. The files stay in their own vaults, and a
/// change to one is written there.
///
/// A document of another vault is known here as "vaultId::documentId", since
/// two companies may hold the same file.
extension HeadView on LiveRepository {
  static const _mark = '::';

  /// Every vault's documents are shown together now.
  bool get showsAll => _sisters.isNotEmpty;

  /// The other local vaults while the head is open, read-only; else empty.
  List<LiveRepository> get _sisters {
    final writes = LiveRepository._writes[bridge] ?? 0;
    final kept = _sisterCache;
    if (kept != null && _sisterWrites == writes) return kept;
    _sisterWrites = writes;
    return _sisterCache = _readSisters();
  }

  List<LiveRepository> _readSisters() {
    if (!_ownsPage || isTeamSpace) return const [];
    final all = _localSpaces;
    if (all.where((w) => w.kind == 'personal').firstOrNull?.id != _space) return const [];
    return [
      for (final w in all)
        if (w.id != _space) LiveRepository._reader(bridge, _clock, _actor, w.id).._decidedThisSession = _decidedThisSession,
    ];
  }

  /// This vault and, in the Head view, the others.
  List<LiveRepository> get _vaults => [this, ..._sisters];

  /// The id the screens use for [d].
  String _viewId(LocalDoc d) => '$_viewPrefix${d.id}';

  /// The vault to name beside a document; empty when only one is shown.
  String get _shownSpace => _viewPrefix.isNotEmpty || showsAll ? _space : '';

  static bool _elsewhere(String id) => id.contains(_mark);

  static (String space, String id) _split(String id) {
    final cut = id.indexOf(_mark);
    return cut < 0 ? ('', id) : (id.substring(0, cut), id.substring(cut + _mark.length));
  }

  /// Reads a document of another vault.
  Future<T?> _readAt<T>(String id, Future<T?> Function(LiveRepository vault, String id) read) async {
    final (space, own) = _split(id);
    final vault = _sisters.where((r) => r._space == space).firstOrNull;
    return vault == null ? null : read(vault, own);
  }

  /// Changes documents in the vaults that hold them, one vault at a time.
  /// The app stays busy meanwhile, so none of them can be opened or written
  /// from two places at once.
  Future<String?> _changeAt(Iterable<String> ids, Future<String?> Function(LiveRepository vault, List<String> ids) change) async {
    if (_busy != null) return 'An operation is already in progress.';
    final groups = <String, List<String>>{};
    for (final id in ids) {
      final (space, own) = _split(id);
      (groups[space] ??= []).add(own);
    }
    final notes = <(String, String)>[];
    final mine = groups.remove('');
    if (mine != null) {
      final note = await change(this, mine);
      if (note != null) notes.add((_wsName, note));
    }
    for (final MapEntry(key: id, value: own) in groups.entries) {
      final space = _localSpaces.where((w) => w.id == id).firstOrNull;
      if (space == null) continue;
      if (_busy != null) return 'An operation is already in progress.';
      _setBusy('Updating ${space.name}…');
      final vault = _open(id);
      vault.addListener(() {
        if (vault._busy != null) _setBusy(vault._busy, progress: vault._busyProgress);
      });
      final prefix = '$id$_mark';
      vault._decidedThisSession = {
        for (final d in _decidedThisSession)
          if (d.startsWith(prefix)) d.substring(prefix.length),
      };
      try {
        final note = await change(vault, own);
        if (note != null) notes.add((space.name, note));
        _decidedThisSession.addAll(vault._decidedThisSession.map((d) => '$prefix$d'));
      } finally {
        vault.dispose();
        _setBusy(null);
      }
    }
    if (notes.isEmpty) return null;
    return notes.length == 1 ? notes.single.$2 : [for (final (name, note) in notes) '$name: $note'].join(' ');
  }

  /// Another vault on this device, opened for writing.
  LiveRepository _open(String spaceId) {
    final vault = LiveRepository._target(bridge, _clock, _actor, spaceId);
    if (_token != null) vault._token = _token;
    return vault;
  }

  /// The vault that holds all of [ids], for its categories. Null when they
  /// come from more than one.
  LiveRepository? ownerOf(Iterable<String> ids) {
    final spaces = {for (final id in ids) _split(id).$1};
    if (spaces.length != 1) return null;
    if (spaces.single.isEmpty) return this;
    return _sisters.where((r) => r._space == spaces.single).firstOrNull;
  }

  /// The vaults on this device that [ids] can be moved into.
  List<VaultSpace> moveTargetsFor(Iterable<String> ids) {
    if (isTeamSpace) return const [];
    final from = {for (final id in ids) _split(id).$1}.map((s) => s.isEmpty ? _space : s).toSet();
    return [for (final w in _localSpaces) if (from.length != 1 || w.id != from.single) w];
  }

  /// What each vault holds, the head first. Empty outside the Head view.
  List<VaultSummary> summaries() {
    if (!showsAll) return const [];
    return [
      for (final r in _vaults)
        VaultSummary(
          space: r._readSpace(r._space),
          filed: r._filed.length,
          waiting: r._waiting.length,
          expiring: r._ownRenewals().length,
        ),
    ];
  }

  /// Adds picked files to another vault without leaving the Head view.
  Future<String?> addFilesTo(String spaceId) async {
    if (spaceId == _space) return addFiles();
    final scope = _prefix;
    final batch = await bridge.pickBatch();
    if (batch == null || batch.files.isEmpty || _busy != null || scope != _prefix) {
      batch?.dispose();
      return batch == null || batch.files.isEmpty ? null : 'Workspace changed. Pick the files again.';
    }
    return _changeAt(['$spaceId$_mark'], (r, _) => r.addPickedBatch(batch));
  }

  /// This vault's own review count, without the other vaults.
  int get ownWaiting => _waiting.length;

  /// Sends the vault of document [id] to Google Drive again.
  Future<String?> retryCloud(String id) =>
      _elsewhere(id) ? _changeAt([id], (r, _) => r.syncToCloud()) : syncToCloud();
}
