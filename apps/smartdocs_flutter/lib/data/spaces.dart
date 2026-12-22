part of 'local_vault.dart';

/// Browser-only directory. No implicit sharing, even when two names match.
class VaultSpace {
  const VaultSpace(this.id, this.name, this.kind, {this.role});
  final String id;
  final String name;
  final String kind;

  /// Set for team vaults (shared through the account): this person's role.
  final String? role;
  bool get team => role != null;
  String get detail {
    if (role != null) {
      return 'Team · ${const {'owner': 'Owner', 'admin': 'Admin', 'uploader': 'Uploader', 'viewer': 'Viewer'}[role] ?? role}';
    }
    final personal = kind == 'personal';
    final type = personal ? 'Personal' : 'Business';
    if (name.trim().toLowerCase() == type.toLowerCase()) return personal ? 'Free' : 'Local vault';
    return personal ? 'Personal · Free' : type;
  }
}

extension VaultDirectory on LiveRepository {
  String get _indexKey => 'spaces.v2.$_actor';
  String get _selectionKey => 'active.v2.$_actor';
  String get activeId => _space;
  String get profileKey => 'profile.v2.$_actor';
  String get displayName => bridge.readSetting(profileKey) ?? '';
  String get phone => bridge.readSetting('$profileKey.phone') ?? '';

  void editProfile(String name, String phone) {
    bridge.writeSetting(profileKey, name.trim());
    bridge.writeSetting('$profileKey.phone', phone.trim());
    _changed();
  }

  /// This device's own vaults, then the team vaults of the signed-in account.
  List<VaultSpace> get spaces => [
        ..._localSpaces,
        for (final t in _team?.teamSpaces ?? const <TeamSpace>[])
          VaultSpace('${TeamVault.teamPrefix}${t.id}', t.name, t.kind, role: t.role),
      ];

  List<VaultSpace> get _localSpaces {
    final ids = (jsonDecode(bridge.readSetting(_indexKey) ?? '["home"]') as List).cast<String>();
    return [for (final id in ids) _readSpace(id)];
  }

  VaultSpace _readSpace(String id) {
    if (id.startsWith(TeamVault.teamPrefix)) {
      final wid = id.substring(TeamVault.teamPrefix.length);
      for (final t in _team?.teamSpaces ?? const <TeamSpace>[]) {
        if (t.id == wid) return VaultSpace(id, t.name, t.kind, role: t.role);
      }
      return VaultSpace(id, 'Team vault', 'company', role: 'viewer');
    }
    final prefix = _prefixFor(id);
    final ws = jsonDecode(bridge.readSetting('${prefix}workspace.v1') ?? '{}') as Map;
    final legacy = prefix.isEmpty && bridge.readSetting('vault.v1') != null;
    final kind = ws['kind'] as String? ?? (legacy ? 'company' : 'personal');
    return VaultSpace(id, ws['name'] as String? ?? (kind == 'company' ? 'My Company' : 'Personal'), kind);
  }

  void activateAccount(String? userId) {
    final actor = userId == null ? 'guest' : sha256.convert(utf8.encode(userId)).toString();
    if (_actor == actor) return;
    _actor = actor;
    _activate(bridge.readSetting(_selectionKey) ?? 'home');
  }

  void switchSpace(String id) {
    if (_busy != null || _space == id || !spaces.any((w) => w.id == id)) return;
    bridge.writeSetting(_selectionKey, id);
    _activate(id);
  }

  void _activate(String id) {
    _space = id;
    _sisterCache = null;
    // A server-linked Drive is the person's, so it carries over to the new
    // vault; only an hour-long browser token belongs to one vault.
    if (!driveLinked) _token = null;
    _docs.clear();
    _decidedThisSession.clear();
    _duplicates = _duplicateBytes = 0;
    _load();
    _afterActivate();
    _changed();
  }

  VaultSpace ensureSpace(String name, String kind) {
    final clean = name.trim();
    if (clean.isEmpty || clean.length > 64 || !['personal','company'].contains(kind)) {
      throw ArgumentError('Please enter a valid workspace name.');
    }
    final all = _localSpaces;
    for (final w in all) {
      if (w.kind == kind && normalizeText(w.name).trim() == normalizeText(clean).trim()) return w;
    }
    final id = sha256.convert(utf8.encode('$kind:$clean:${DateTime.now().microsecondsSinceEpoch}')).toString();
    bridge.writeSetting('${_prefixFor(id)}workspace.v1', jsonEncode({'name': clean, 'kind': kind}));
    bridge.writeSetting(_indexKey, jsonEncode([...all.map((w) => w.id), id]));
    _sisterCache = null;
    _wrote();
    return VaultSpace(id, clean, kind);
  }

  VaultSpace? _businessRoute(PickedFile file, String text) {
    if (_wsKind != 'personal' || isTeamSpace) return null;
    final match = classify(fileName: file.name, text: text, categories: companyCategories);
    if (!['trade-license','bin','rjsc'].contains(match.category.code)) return null;
    final source = normalizeText('${file.name} ${text.substring(0, text.length.clamp(0, 20000))}');
    final explicit = RegExp(r'\b(trade lic(ense|ence)?|tradelicense|business identification|vat registration|rjsc|certificate of incorporation)\b|ট্রেড লাইসেন্স|বিআইএন').hasMatch(source)
        || RegExp(r'(^| )bin( |$)').hasMatch(normalizeText(file.name))
        || RegExp(r'\bbin\s*[:#]?\s*[0-9]{9}').hasMatch(source);
    if (!explicit || match.confidence < 80) return null;
    final names = RegExp(r'(?:company name|business name|name of (?:the )?(?:business|company|enterprise)|প্রতিষ্ঠানের নাম|ব্যবসার নাম)[ \t]*[:ঃ-][ \t]*([^\r\n|]{2,64})(?=[\r\n|]|$)', caseSensitive:false)
      .allMatches(text).map((m) => m[1]!.trim()).where((n) => RegExp(r'[A-Za-z\u0980-\u09ff]').hasMatch(n) && !RegExp(r'[/\\<>@]').hasMatch(n)).toSet();
    if (names.length > 1) return null;
    return ensureSpace(names.firstOrNull ?? 'My Company', 'company');
  }
}
