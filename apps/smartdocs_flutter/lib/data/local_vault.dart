/// The real vault: files the user adds in this browser. Originals stay on
/// the device (IndexedDB), the document list is kept in local storage, and
/// filed documents are copied to the user's own Google Drive and checked
/// with Drive's md5 checksum. Nothing goes to an app server.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show Listenable;

import '../cloud/storage_providers.dart';
import '../domain/calendar.dart';
import '../domain/categories.dart';
import '../domain/classifier.dart';
import '../domain/office_text.dart';
import '../domain/scan_pdf.dart';
import '../platform/bridge.dart';
import 'drive_link.dart';
import 'models.dart';
import 'repository.dart';
import 'team_sync.dart';

part 'spaces.dart';
part 'backup.dart';
part 'head.dart';
part 'pictures.dart';
part 'team.dart';
part 'storage_manager.dart';

class LocalDoc {
  LocalDoc({
    required this.id,
    required this.originalName,
    required this.path,
    required this.mime,
    required this.size,
    required this.addedAt,
    required this.source,
    required this.categoryCode,
    required this.confidence,
    required this.decision,
    required this.newName,
    this.year,
    this.expiry,
    this.text = '',
    this.autoFiled = false,
    this.cloudId,
    this.cloudLink,
    this.cloudVerified = false,
    this.cloudError,
    this.oneDriveId,
    this.oneDriveLink,
    this.oneDriveVerified = false,
    this.oneDriveError,
    this.webDavLink,
    this.webDavVerified = false,
    this.webDavError,
    this.dropboxPath,
    this.dropboxVerified = false,
    this.dropboxError,
    this.trashedAt,
    this.local = true,
    this.ocrPrivate = false,
    this.syncHash,
    this.cloudMovePending = false,
    this.customName,
    List<Map<String, String>>? history,
  }) : history = history ?? [];

  final String id; // sha256 of the bytes
  final String originalName;
  final String path;
  final String mime;
  final int size;
  final DateTime addedAt;
  final IntakeSource source;
  String categoryCode;
  int confidence;
  Decision decision;
  String newName;
  String? year;
  DateTime? expiry;
  String text;
  bool autoFiled;
  String? cloudId;
  String? cloudLink;
  bool cloudVerified;
  String? cloudError;
  String? oneDriveId;
  String? oneDriveLink;
  bool oneDriveVerified;
  String? oneDriveError;
  String? webDavLink;
  bool webDavVerified;
  String? webDavError;
  String? dropboxPath;
  bool dropboxVerified;
  String? dropboxError;
  DateTime? trashedAt;

  /// The file's bytes are kept on this device. False for documents a team
  /// member added on another device.
  bool local;

  /// When true, OCR text is never sent to Supabase during team vault sync.
  bool ocrPrivate;

  /// Team vault: fingerprint of the details last agreed with the server, or
  /// null when this document was never synced.
  String? syncHash;

  /// The Drive copy still sits under its old name or folder; the next time
  /// Drive is reachable it is moved, not uploaded again.
  bool cloudMovePending;

  /// A name the person typed (without extension), used instead of the
  /// automatic one; null means automatic.
  String? customName;
  final List<Map<String, String>> history;

  void log(String title, String detail, DateTime when) =>
      history.insert(0, {'title': title, 'detail': detail, 'when': when.toIso8601String()});

  Map<String, Object?> toJson() => {
        'id': id,
        'originalName': originalName,
        'path': path,
        'mime': mime,
        'size': size,
        'addedAt': addedAt.toIso8601String(),
        'source': source.name,
        'categoryCode': categoryCode,
        'confidence': confidence,
        'decision': decision.name,
        'newName': newName,
        'year': year,
        'expiry': expiry?.toIso8601String(),
        'text': text,
        'autoFiled': autoFiled,
        'cloudId': cloudId,
        'cloudLink': cloudLink,
        'cloudVerified': cloudVerified,
        'cloudError': cloudError,
        if (oneDriveId != null) 'oneDriveId': oneDriveId,
        if (oneDriveLink != null) 'oneDriveLink': oneDriveLink,
        if (oneDriveVerified) 'oneDriveVerified': true,
        if (oneDriveError != null) 'oneDriveError': oneDriveError,
        if (webDavLink != null) 'webDavLink': webDavLink,
        if (webDavVerified) 'webDavVerified': true,
        if (webDavError != null) 'webDavError': webDavError,
        if (dropboxPath != null) 'dropboxPath': dropboxPath,
        if (dropboxVerified) 'dropboxVerified': true,
        if (dropboxError != null) 'dropboxError': dropboxError,
        if (trashedAt != null) 'trashedAt': trashedAt!.toIso8601String(),
        if (!local) 'local': false,
        if (ocrPrivate) 'ocrPrivate': true,
        if (syncHash != null) 'syncHash': syncHash,
        if (cloudMovePending) 'cloudMove': true,
        if (customName != null) 'customName': customName,
        'history': history,
      };

  static LocalDoc fromJson(Map<String, dynamic> j) => LocalDoc(
        id: j['id'] as String,
        originalName: j['originalName'] as String,
        path: (j['path'] as String?) ?? j['originalName'] as String,
        mime: (j['mime'] as String?) ?? '',
        size: (j['size'] as num?)?.toInt() ?? 0,
        addedAt: DateTime.parse(j['addedAt'] as String),
        source: IntakeSource.values.firstWhere((s) => s.name == j['source'], orElse: () => IntakeSource.upload),
        categoryCode: (j['categoryCode'] as String?) ?? otherCode,
        confidence: (j['confidence'] as num?)?.toInt() ?? 0,
        decision: Decision.values.firstWhere((d) => d.name == j['decision'], orElse: () => Decision.waiting),
        newName: (j['newName'] as String?) ?? j['originalName'] as String,
        year: j['year'] as String?,
        expiry: j['expiry'] == null ? null : DateTime.tryParse(j['expiry'] as String),
        text: (j['text'] as String?) ?? '',
        autoFiled: (j['autoFiled'] as bool?) ?? false,
        cloudId: j['cloudId'] as String?,
        cloudLink: j['cloudLink'] as String?,
        cloudVerified: (j['cloudVerified'] as bool?) ?? false,
        cloudError: j['cloudError'] as String?,
        oneDriveId: j['oneDriveId'] as String?,
        oneDriveLink: j['oneDriveLink'] as String?,
        oneDriveVerified: (j['oneDriveVerified'] as bool?) ?? false,
        oneDriveError: j['oneDriveError'] as String?,
        webDavLink: j['webDavLink'] as String?,
        webDavVerified: (j['webDavVerified'] as bool?) ?? false,
        webDavError: j['webDavError'] as String?,
        dropboxPath: j['dropboxPath'] as String?,
        dropboxVerified: (j['dropboxVerified'] as bool?) ?? false,
        dropboxError: j['dropboxError'] as String?,
        trashedAt: j['trashedAt'] == null ? null : DateTime.tryParse(j['trashedAt'] as String),
        local: (j['local'] as bool?) ?? true,
        ocrPrivate: (j['ocrPrivate'] as bool?) ?? false,
        syncHash: j['syncHash'] as String?,
        cloudMovePending: (j['cloudMove'] as bool?) ?? false,
        customName: j['customName'] as String?,
        history: [
          for (final h in (j['history'] as List? ?? const []))
            {for (final e in (h as Map).entries) '${e.key}': '${e.value}'},
        ],
      );
}

const _monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Turns a cloud upload error into one plain sentence for the owner.
String cloudProblemText(String raw) {
  final e = raw.toLowerCase();
  if (e.contains('original not on this device')) {
    return 'আসল file-টা এই browser-এ নেই, তাই cloud-এ পাঠানো যায়নি। যে device থেকে যোগ করেছেন সেখান থেকে sync করুন।';
  }
  if (e.contains('checksum')) return 'Drive-এর copy আর আসল file মেলেনি। আবার পাঠালে ঠিক হবে।';
  if (e.contains('401')) return 'Google-এর অনুমতির সময় শেষ হয়ে গিয়েছিল। আবার connect করে পাঠান।';
  if (e.contains('storagequotaexceeded') || e.contains('quota')) return 'Google Drive-এ জায়গা নেই।';
  if (e.contains('403')) return 'Google Drive এই file রাখতে দেয়নি (অনুমতি বা সীমা)। একটু পরে আবার চেষ্টা করুন।';
  if (e.contains('404')) return 'Drive-এ গন্তব্য folder-টা পাওয়া যায়নি (মুছে বা সরানো হয়েছে)। আবার পাঠালে নতুন folder বানাবে।';
  if (e.contains('413') || e.contains('too large')) return 'File-টা Drive-এ এক বারে পাঠানোর জন্য খুব বড়।';
  if (e.contains('failed to fetch') || e.contains('offline') || e.contains('network') || e.contains('timeout')) {
    return 'Internet বা Google-এর সাথে যোগাযোগ কেটে গিয়েছিল। Retry চাপুন।';
  }
  final short = raw.length > 140 ? '${raw.substring(0, 140)}…' : raw;
  return 'Drive-এ পাঠানো যায়নি: $short';
}

/// Turns a OneDrive upload error into one plain sentence for the owner.
String oneDriveProblemText(String raw) {
  final e = raw.toLowerCase();
  if (e.contains('original not on this device')) return cloudProblemText(raw);
  if (e.contains('checksum') || e.contains('mismatch') || e.contains('did not match')) {
    return 'OneDrive-এর copy আর আসল file মেলেনি। আবার পাঠালে ঠিক হবে।';
  }
  if (e.contains('401')) return 'OneDrive-এর অনুমতির সময় শেষ। Connect চেপে আবার Microsoft account বেছে নিন।';
  if (e.contains('quota') || e.contains('507') || e.contains('insufficientstorage')) return 'OneDrive-এ জায়গা নেই।';
  if (e.contains('403') || e.contains('accessdenied')) {
    return 'OneDrive এই file রাখতে দেয়নি (অনুমতি বা account-এর নিয়ম)। Disconnect করে আবার Connect করুন।';
  }
  if (e.contains('409') || e.contains('nameal') || e.contains('invalidrequest')) {
    return 'OneDrive এই নাম বা folder নিতে পারেনি। File-এর নাম একটু বদলে আবার চেষ্টা করুন।';
  }
  if (e.contains('429') || e.contains('503') || e.contains('throttl')) return 'OneDrive এখন ব্যস্ত। একটু পরে Sync now চাপুন।';
  if (e.contains('download link') || e.contains('read-back')) return 'OneDrive-এ file গেছে, কিন্তু যাচাই করা যায়নি। Sync now চাপুন।';
  if (e.contains('failed to fetch') || e.contains('network') || e.contains('offline') || e.contains('timeout')) {
    return 'Internet বা OneDrive-এর সাথে যোগাযোগ কেটে গিয়েছিল। Sync now চাপুন।';
  }
  final short = raw.length > 140 ? '${raw.substring(0, 140)}…' : raw;
  return 'OneDrive-এ পাঠানো যায়নি: $short';
}

String formatDay(DateTime d) => '${d.day} ${_monthNames[d.month - 1]} ${d.year}';

String formatWhen(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  return '${d.day} ${_monthNames[d.month - 1]}, $h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
}

String formatSize(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  if (bytes >= 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  if (bytes >= 1024) return '${(bytes / 1024).round()} KB';
  return '$bytes B';
}

class LiveRepository extends DocumentRepository {
  LiveRepository(
    this.bridge, {
    DateTime Function()? clock,
    WebDavClient? webDavClient,
    DropboxClient? dropboxClient,
  })  : _clock = clock ?? DateTime.now,
        _webDavClient = webDavClient,
        _dropboxClient = dropboxClient {
    _space = bridge.readSetting(_selectionKey) ?? 'home';
    _ownsPage = true;
    _load();
    // Drive copies left unfinished by a hidden or closed page go on by
    // themselves when the app is back on screen (the web bridge also says so
    // once, a few seconds after start).
    _shownSub = bridge.pageShown.listen((_) {
      _sisterCache = null; // another tab may have changed them
      unawaited(_resumeCloudCopies());
    });

    _drops = bridge.drops.listen((files) async {
      if (!allowDrops) {
        notice.value = 'Demo mode · Switch to My vault before dropping files.';
        return;
      }
      try {
        final m = await addPicked(files);
        if (m != null) notice.value = m;
      } catch (_) {
        notice.value = 'Import stopped. Check browser storage and retry.';
      }
    });
  }

  LiveRepository._target(this.bridge, this._clock, this._actor, this._space) {
    _load();
  }

  /// Another vault's documents, for showing only (see head.dart).
  LiveRepository._reader(this.bridge, this._clock, this._actor, this._space) : _viewPrefix = '$_space::' {
    _read();
  }

  String _actor = 'guest';
  String _space = 'home';
  String _prefixFor(String id) => _actor == 'guest' && id == 'home' ? '' : 'v2.$_actor.$id.';
  String get _prefix => _prefixFor(_space);
  String _blob(String id) => '$_prefix$id';
  void _changed() => notifyListeners();

  bool allowDrops = true;
  StreamSubscription<List<PickedFile>>? _drops;

  /// Only the vault the app shows keeps the screen awake; a sister vault that
  /// files a routed document for it must not switch that off.
  bool _ownsPage = false;
  bool _keptWorking = false;
  bool _keepOffPending = false;
  bool _disposed = false;
  StreamSubscription<void>? _shownSub;
  DateTime? _lastResume;
  Timer? _cloudPump;

  /// A Drive connect or sync the user started is running; a resume waits.
  int _cloudFlows = 0;

  @override
  void dispose() {
    _drops?.cancel();
    _shownSub?.cancel();
    _disposed = true;
    if (_keptWorking) bridge.keepWorking(false);
    _pushTimer?.cancel();
    _pullTimer?.cancel();
    _team?.removeListener(_teamListener);
    _driveTimer?.cancel();
    _cloudPump?.cancel();
    final link = _driveLink;
    final Object? linked = link;
    if (linked is Listenable) linked.removeListener(_driveLinkChanged);
    super.dispose();
  }

  // Team vault state (see team.dart).
  TeamSync? _team;
  Timer? _pushTimer;
  Timer? _pullTimer;
  bool _syncing = false;
  bool _syncAgain = false;

  /// Background pulls and pushes for team vaults (tests turn them off).
  bool teamAutoSync = true;
  String? _teamError;
  late final void Function() _teamListener = () => _onTeam();

  final PlatformBridge bridge;
  final DateTime Function() _clock;

  String get _docsKey => '${_prefix}vault.v1';
  String get _wsKey => '${_prefix}workspace.v1';
  String get _dupKey => '${_prefix}duplicates.v1';
  String get _trashKey => '${_prefix}trash.v1';

  /// How long removed documents stay in Trash before they go for good.
  static const trashDays = 30;

  final List<LocalDoc> _docs = [];
  final List<LocalDoc> _trash = [];
  Set<String> _decidedThisSession = {};

  // Head view (see head.dart).
  String _viewPrefix = '';
  List<LiveRepository>? _sisterCache;
  int _sisterWrites = 0;

  /// How often a vault that is not on screen was written, per device storage.
  static final _writes = Expando<int>();
  void _wrote() {
    if (!_ownsPage) _writes[bridge] = (_writes[bridge] ?? 0) + 1;
  }

  // Profile photo and vault logos already read (see pictures.dart).
  final Map<String, Uint8List> _pictures = {};
  final Set<String> _pictureReads = {};
  late String _wsName;
  late String _wsKind;
  int _duplicates = 0;
  int _duplicateBytes = 0;
  String? _busy;
  String? _token;
  String? _oneDriveToken;
  DateTime? _oneDriveUntil;
  WebDavSession? _webDavSession;
  String? _dropboxToken;
  String? _dropboxAccount;
  WebDavClient? _webDavClient;
  DropboxClient? _dropboxClient;

  WebDavClient get webDavClient => _webDavClient ??= WebDavClient();
  set webDavClient(WebDavClient client) => _webDavClient = client;

  DropboxClient get dropboxClient => _dropboxClient ??= DropboxClient();
  set dropboxClient(DropboxClient client) => _dropboxClient = client;

  // ---- persistence --------------------------------------------------------

  void _load() {
    _read();
    _purgeTrash();
    _syncKnownFileHints();
    _restoreDrive();
    _restoreClouds();
    unawaited(_refreshDrive());
    _kickCloud();
  }

  void _read() {
    final current = _readSpace(_space);
    _wsKind = current.kind;
    _wsName = current.name;
    final dup = bridge.readSetting(_dupKey);
    if (dup != null) {
      final m = jsonDecode(dup) as Map<String, dynamic>;
      _duplicates = (m['count'] as num?)?.toInt() ?? 0;
      _duplicateBytes = (m['bytes'] as num?)?.toInt() ?? 0;
    }
    final raw = bridge.readSetting(_docsKey);
    if (raw != null) {
      for (final j in jsonDecode(raw) as List) {
        _docs.add(LocalDoc.fromJson(j as Map<String, dynamic>));
      }
    }
    _trash.clear();
    final trashed = bridge.readSetting(_trashKey);
    if (trashed != null) {
      for (final j in jsonDecode(trashed) as List) {
        _trash.add(LocalDoc.fromJson(j as Map<String, dynamic>));
      }
    }
  }

  // Google gives a Drive token for about an hour. It is kept with the vault
  // so a reload or an app update does not ask to connect again; once it runs
  // out, the next Drive step asks Google again (usually without a prompt).
  String get _driveKey => '${_prefix}drive.session.v1';
  static const _driveLife = Duration(minutes: 55);

  void _restoreDrive() {
    if (_token != null) return;
    try {
      final raw = bridge.readSetting(_driveKey);
      if (raw == null) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final until = DateTime.tryParse((m['until'] as String?) ?? '');
      final token = m['token'] as String?;
      if (token != null && token.isNotEmpty && until != null && until.isAfter(_clock())) _token = token;
    } catch (_) {
      // A broken entry is ignored; the user can connect again.
    }
  }

  void _rememberDrive(String token, [Duration life = _driveLife]) => bridge.writeSetting(
        _driveKey,
        jsonEncode({'token': token, 'until': _clock().add(life).toIso8601String()}),
      );

  void _dropDrive() {
    _token = null;
    bridge.writeSetting(_driveKey, '{}');
    unawaited(_refreshDrive());
  }

  // ---- Lasting Drive link through the server (ADR 0015) -------------------
  DriveLink? _driveLink;
  Timer? _driveTimer;
  Future<bool>? _refreshing;

  /// The server answered that its Drive part is not set up yet.
  bool _driveServerMissing = false;

  /// The Google account whose Drive is linked, when known.
  String? driveAccount;

  /// The current Drive access came from the server link, so it renews itself.
  bool driveLinked = false;

  /// The server answered that this person has no lasting Drive link yet.
  bool driveLinkMissing = false;

  DriveLink? get driveLink => _driveLink;
  set driveLink(DriveLink? value) {
    final old = _driveLink;
    final Object? before = old;
    if (before is Listenable) before.removeListener(_driveLinkChanged);
    _driveLink = value;
    // Sign-in comes back a moment after the app starts: ask again then, or
    // a lasting link would look missing until someone presses a button.
    final Object? now = value;
    if (now is Listenable) now.addListener(_driveLinkChanged);
    // Even with a saved browser token, ask: a server link renews by itself.
    unawaited(_refreshDrive());
  }

  bool _couldLink = false;
  void _driveLinkChanged() {
    final can = driveCanStayLinked;
    if (can && !_couldLink && !driveLinked) unawaited(_refreshDrive());
    _couldLink = can;
  }

  /// True when Drive can stay connected for days (signed in to SmartDocs).
  bool get driveCanStayLinked => _driveLink?.canLinkDrive ?? false;

  /// Asks the server for a fresh Drive token. False when Drive is not linked
  /// for this person, or the server cannot be reached.
  Future<bool> _refreshDrive() {
    final link = _driveLink;
    if (link == null || !link.canLinkDrive) return Future.value(false);
    return _refreshing ??= () async {
      final scope = _prefix;
      try {
        final grant = await link.driveToken();
        if (grant == null) {
          driveLinkMissing = true;
          notifyListeners();
          return false;
        }
        // The link belongs to the person, not to one vault: a vault switched
        // meanwhile gets the same fresh access.
        if (scope != _prefix && _disposed) return false;
        _useDriveGrant(grant);
        return true;
      } on DriveLinkError catch (e) {
        if (e.code == 'not_configured') _driveServerMissing = true;
        return false;
      } catch (_) {
        return false;
      } finally {
        _refreshing = null;
      }
    }();
  }

  void _useDriveGrant(DriveGrant grant) {
    _token = grant.token;
    driveLinked = true;
    driveLinkMissing = false;
    if (grant.email.isNotEmpty) driveAccount = grant.email;
    var life = grant.expiresIn - const Duration(minutes: 5);
    if (life < const Duration(minutes: 1)) life = const Duration(minutes: 1);
    _rememberDrive(grant.token, life);
    _driveTimer?.cancel();
    _driveTimer = Timer(life, () => unawaited(_refreshDrive()));
    notifyListeners();
    // Fresh access: anything still waiting for Drive goes now.
    _kickCloud();
  }

  /// Sends files that still wait for Drive as soon as nothing else runs.
  void _kickCloud() {
    if (_disposed) return;
    scheduleMicrotask(() => unawaited(_resumeCloudCopies(force: true).whenComplete(_armPump)));
  }

  /// A file that missed its moment (no access yet, app busy) is tried again
  /// within a minute instead of waiting for a tap on Sync. Armed only while
  /// something still waits for Drive.
  void _armPump() {
    if (_disposed || _cloudPump != null || !autoSync || !_shouldSync(CloudProvider.googleDrive)) return;
    if (_token == null && !driveCanStayLinked) return;
    if (!_filed.any((d) => d.local && !d.cloudVerified && d.cloudId == null && _retryable(d.cloudError))) return;
    _cloudPump = Timer(const Duration(seconds: 45), () {
      _cloudPump = null;
      unawaited(_resumeCloudCopies(force: true).whenComplete(_armPump));
    });
  }

  /// The file whose Drive copy is being sent right now.
  String? _sendingId;

  static bool _retryable(String? error) {
    if (error == null) return true;
    final e = error.toLowerCase();
    return e.contains('failed to fetch') ||
        e.contains('offline') ||
        e.contains('network') ||
        e.contains('load failed') ||
        e.contains('timeout') ||
        e.contains('aborted') ||
        e.contains('401') ||
        e.contains('drive 5');
  }

  /// Drive copies that a hidden, frozen or closed page left unfinished go
  /// on by themselves when the app is back, without a tap. Files that never
  /// reached Drive only: a copy that is there but did not match is left for
  /// the Drive button, so no second copy is made behind the user's back.
  Future<void> _resumeCloudCopies({bool force = false}) async {
    if (!_ownsPage || _disposed || _busy != null || _cloudFlows > 0) return;
    if (!allowDrops || !canEditVault || !autoSync) return;
    if (!_shouldSync(CloudProvider.googleDrive)) return;
    final now = _clock();
    if (!force && _lastResume != null && now.difference(_lastResume!) < const Duration(minutes: 1)) return;
    bool waiting(LocalDoc d) => d.local && !d.cloudVerified && d.cloudId == null && _retryable(d.cloudError);
    if (!_filed.any(waiting)) return;
    final scope = _prefix;
    if (_token == null && !await _refreshDrive()) return;
    if (_busy != null || _cloudFlows > 0 || _disposed || scope != _prefix) return;
    final left = _filed.where(waiting).toList();
    if (left.isEmpty) return;
    _lastResume = now;
    var ok = 0;
    try {
      for (var i = 0; i < left.length; i++) {
        if (_cancelRequested || _token == null || scope != _prefix) break;
        _setBusy(
          'Drive-এ রাখা আবার চলছে ${i + 1} of ${left.length}: ${left[i].newName}',
          progress: i / left.length,
          cancelable: left.length > 1,
        );
        if (i > 0) await bridge.yieldTask();
        if (await _upload(left[i], notify: false)) ok++;
      }
    } finally {
      _setBusy(null);
    }
    if (ok > 0 && scope == _prefix) notice.value = '$okটা file-এর Drive copy বাকি ছিল, এখন রাখা হয়েছে।';
  }

  void _syncKnownFileHints() {
    if (!_ownsPage) return;
    bridge.setKnownFileHints([
      for (final d in _docs)
        if (d.decision != Decision.rejected) '${d.originalName.toLowerCase()}|${d.size}',
    ]);
  }

  /// Deletes Trash items older than [trashDays], and their saved originals.
  void _purgeTrash() {
    // A team vault's Trash belongs to the team: only a delete reaches it.
    if (isTeamSpace) return;
    final cutoff = _clock().subtract(const Duration(days: trashDays));
    final old = _trash.where((d) => d.trashedAt == null || d.trashedAt!.isBefore(cutoff)).toList();
    if (old.isEmpty) return;
    final kept = {for (final d in _docs) d.id};
    for (final d in old) {
      _trash.remove(d);
      if (!kept.contains(d.id)) unawaited(bridge.deleteOriginal(_blob(d.id)));
    }
    _saveTrash();
  }

  void _saveTrash() {
    _persistTrash();
    _teamChangedLocally();
  }

  void _persistTrash() {
    bridge.writeSetting(_trashKey, jsonEncode([for (final d in _trash) d.toJson()]));
    _wrote();
  }

  void _save() {
    _persist();
    _teamChangedLocally();
  }

  void _persist() {
    if (bridge.readSetting(_wsKey) == null) {
      bridge.writeSetting(_wsKey, jsonEncode({'name': _wsName, 'kind': _wsKind}));
    }
    bridge.writeSetting(_dupKey, jsonEncode({'count': _duplicates, 'bytes': _duplicateBytes}));
    bridge.writeSetting(_docsKey, jsonEncode([for (final d in _docs) d.toJson()]));
    _wrote();
    _syncKnownFileHints();
  }

  void setWorkspace({required String name, required String kind}) {
    _wsName = name.trim().isEmpty ? _wsName : name.trim();
    _wsKind = kind == 'personal' ? 'personal' : 'company';
    _sisterCache = null;
    bridge.writeSetting(_wsKey, jsonEncode({'name': _wsName, 'kind': _wsKind}));
    for (final d in _docs) {
      d.newName = _name(d, categoryByCode(categories, d.categoryCode));
    }
    _save();
    notifyListeners();
  }

  // ---- read model ---------------------------------------------------------

  @override
  bool get isSample => false;

  @override
  Workspace get workspace => Workspace(
        name: _wsName,
        kind: _wsKind,
        activeSeats: 1,
        seatLimit: 10,
      );

  @override
  List<DocCategory> get categories {
    final base = categoriesFor(_wsKind);
    final mine = customCategories;
    if (mine.isEmpty) return base;
    return [
      ...base.where((c) => c.code != otherCode),
      ...mine,
      base.firstWhere((c) => c.code == otherCode),
    ];
  }

  String get _customKey => '${_prefix}categories.v1';
  String? _customScope;
  List<DocCategory> _custom = const [];

  @override
  List<DocCategory> get customCategories {
    if (_customScope != _prefix) {
      _customScope = _prefix;
      _custom = const [];
      try {
        final raw = bridge.readSetting(_customKey);
        if (raw != null) {
          _custom = [
            for (final m in (jsonDecode(raw) as List).cast<Map<String, dynamic>>())
              _customCategory(m['code'] as String, m['name'] as String),
          ];
        }
      } catch (_) {
        _custom = const [];
      }
    }
    return _custom;
  }

  static DocCategory _customCategory(String code, String name) => DocCategory(
        code: code,
        en: name,
        bn: name,
        // The name itself is a keyword, so later files named like it land here.
        keywords: [name.toLowerCase()],
      );

  @override
  ({DocCategory? category, String? error}) createCategory(String name) {
    if (!canEditVault) return (category: null, error: viewerNote);
    final clean = name.replaceAll(RegExp(r'[\\/:*?"<>|#%{}~]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.length < 2 || clean.length > 40) {
      return (category: null, error: 'Category-র নাম ২ থেকে ৪০ অক্ষরের মধ্যে দিন।');
    }
    final same = categories.where((c) => c.en.toLowerCase() == clean.toLowerCase() || c.bn == clean).firstOrNull;
    if (same != null) return (category: same, error: null);
    // Codes stay plain ASCII (team sync checks them); a Bangla-only name
    // gets a short fingerprint instead.
    var slug = clean.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    if (slug.isEmpty) slug = sha256.convert(utf8.encode(clean)).toString().substring(0, 8);
    if (slug.length > 50) slug = slug.substring(0, 50);
    var code = 'my-$slug';
    for (var i = 2; categories.any((c) => c.code == code); i++) {
      code = 'my-$slug-$i';
    }
    final made = _customCategory(code, clean);
    _custom = [...customCategories, made];
    bridge.writeSetting(_customKey, jsonEncode([for (final c in _custom) {'code': c.code, 'name': c.en}]));
    _wrote();
    notifyListeners();
    return (category: made, error: null);
  }

  // Drawn pages are kept for a while so scrolling the vault stays fast.
  final _pageCache = <String, Future<List<Uint8List>>>{};

  @override
  Future<List<Uint8List>> pdfPages(String id, {int maxPages = 3, int width = 900}) {
    final vault = HeadView._elsewhere(id) ? ownerOf([id]) : this;
    if (vault == null) return Future.value(const []);
    final key = '$id/$maxPages/$width';
    final hit = _pageCache.remove(key);
    if (hit != null) return _pageCache[key] = hit; // most recent last
    final d = vault._find(HeadView._split(id).$2);
    if (d == null || !(d.mime == 'application/pdf' || d.originalName.toLowerCase().endsWith('.pdf'))) {
      return Future.value(const []);
    }
    final pages = () async {
      final bytes = await bridge.loadOriginal(vault._blob(d.id));
      if (bytes == null) return const <Uint8List>[];
      return bridge.renderPdfPages(bytes, maxPages: maxPages, width: width);
    }();
    _pageCache[key] = pages;
    while (_pageCache.length > 60) {
      _pageCache.remove(_pageCache.keys.first);
    }
    return pages;
  }

  @override
  Future<String?> openPreview(String id, {bool textMode = false}) async {
    if (HeadView._elsewhere(id)) return _readAt(id, (r, own) => r.openPreview(own, textMode: textMode));
    final d = _find(id);
    if (d == null) return null;
    final bytes = await bridge.loadOriginal(_blob(d.id));
    if (bytes == null) {
      return d.cloudLink != null
          ? 'এই file টা এই device-এ নেই। Drive-এ খুলুন দিয়ে দেখুন।'
          : 'এই file টা এই device-এ নেই।';
    }
    final shown = await bridge.showPreview(name: d.newName, mime: d.mime, bytes: bytes, text: d.text, textMode: textMode);
    return shown ? null : 'এখানে preview হয় না। Download করে খুলুন।';
  }

  @override
  Future<String?> moveDocuments(List<String> ids, String categoryCode) async {
    if (ids.any(HeadView._elsewhere)) return _changeAt(ids, (r, own) => r.moveDocuments(own, categoryCode));
    if (_busy != null) return 'An operation is already in progress.';
    if (!canEditVault) return viewerNote;
    final target = categories.where((c) => c.code == categoryCode).firstOrNull;
    if (target == null) return 'এই category পাওয়া যায়নি।';
    if (!canAccessRestrictedInTeam && target.restricted) return restrictedRoleNote;
    final now = _clock();
    var moved = 0, skipped = 0;
    final fresh = <LocalDoc>[];
    for (final id in ids.toSet()) {
      final d = _find(id);
      if (d == null || d.decision == Decision.rejected || (!canAccessRestrictedInTeam && _cat(d).restricted)) {
        skipped++;
        continue;
      }
      final oldPlace = '${_folders(d).join('/')}/${d.newName}';
      if (d.categoryCode != target.code) {
        d.log('Moved', '${_cat(d).en} → ${target.en}', now);
        d.categoryCode = target.code;
      }
      d.confidence = 100; // a person chose it
      if (d.decision == Decision.waiting) {
        d.decision = Decision.filed;
        d.log('Approved', [target.en, if (d.year != null) d.year!].join(' · '), now);
        _decidedThisSession.add(d.id);
        fresh.add(d);
      }
      d.newName = _name(d, target);
      if (d.cloudId != null && '${_folders(d).join('/')}/${d.newName}' != oldPlace) d.cloudMovePending = true;
      moved++;
    }
    if (moved == 0) return skipped > 0 ? 'বাছাই করা file গুলো সরানো যায়নি।' : null;
    _save();
    notifyListeners();
    final cloudNote = await _applyCloudMoves();
    if (autoSync) {
      for (final d in fresh) {
        await _uploadToConnectedClouds(d);
      }
    }
    final parts = [
      '$movedটা file "${target.en}"-এ রাখা হয়েছে',
      if (skipped > 0) '$skippedটা সরানো যায়নি',
      if (cloudNote != null) cloudNote,
    ];
    return '${parts.join(', ')}।';
  }

  /// This device's other vaults that this vault's documents can move into.
  List<VaultSpace> get moveTargets => moveTargetsFor(const ['']);

  /// Moves documents, their files and history, into another vault on this
  /// device (for example from "My Company" to the company they belong to).
  /// Their Drive copies follow into that vault's folder.
  Future<String?> moveToVault(Iterable<String> ids, String spaceId) async {
    if (_busy != null) return 'An operation is already in progress.';
    if (!canEditVault) return viewerNote;
    if (isTeamSpace) return 'Team vault থেকে অন্য vault-এ সরানো যায় না।';
    final dest = moveTargetsFor(ids).where((w) => w.id == spaceId).firstOrNull;
    if (dest == null) return 'এই vault পাওয়া যায়নি।';
    final from = <String, List<String>>{};
    for (final id in ids) {
      final (space, own) = HeadView._split(id);
      (from[space.isEmpty ? _space : space] ??= []).add(own);
    }
    var moved = 0, there = from.remove(dest.id)?.length ?? 0;
    if (from.isEmpty) return null;
    String? cloudNote;
    _setBusy('"${dest.name}"-এ সরানো হচ্ছে…');
    // The vault on screen is written through this object only: a second copy
    // of it would be overwritten by the next save here.
    final target = dest.id == _space ? this : _open(dest.id);
    try {
      for (final MapEntry(key: space, value: own) in from.entries) {
        final source = space == _space ? this : _open(space);
        try {
          final n = await source._handOver(own, target);
          moved += n.moved;
          there += n.there;
        } finally {
          if (source != this) source.dispose();
        }
      }
      if (moved > 0 && target._token != null) cloudNote = await target._applyCloudMoves();
    } finally {
      if (target != this) target.dispose();
      _setBusy(null);
    }
    if (moved == 0 && there == 0) return null;
    return [
      '$movedটা file "${dest.name}" vault-এ সরানো হয়েছে',
      if (there > 0) '$thereটা আগে থেকেই সেখানে ছিল',
      if (cloudNote != null) cloudNote,
    ].join(', ') + '।';
  }

  /// Moves this vault's documents [ids] into [target].
  Future<({int moved, int there})> _handOver(List<String> ids, LiveRepository target) async {
    var there = 0;
    final now = _clock();
    final gone = <LocalDoc>[];
    final copied = <String>[];
    for (final d in [for (final id in ids) _find(id)].whereType<LocalDoc>()) {
      if (target._docs.any((x) => x.id == d.id)) {
        there++;
        continue;
      }
      final bytes = d.local ? await bridge.loadOriginal(_blob(d.id)) : null;
      final copy = LocalDoc.fromJson(jsonDecode(jsonEncode(d.toJson())) as Map<String, dynamic>);
      // A category of the person's own goes along with its documents.
      final own = customCategories.where((c) => c.code == d.categoryCode).firstOrNull;
      if (own != null) copy.categoryCode = target.createCategory(own.en).category?.code ?? copy.categoryCode;
      copy.newName = target._name(copy, target._cat(copy));
      if (copy.cloudId != null) copy.cloudMovePending = true;
      copy.log('Moved to vault', '$_wsName → ${target._wsName}', now);
      if (bytes != null) {
        await bridge.saveOriginal(target._blob(copy.id), bytes);
        copied.add(_blob(d.id));
      }
      target._docs.add(copy);
      gone.add(d);
    }
    if (gone.isEmpty) return (moved: 0, there: there);
    // Written to the new vault before anything leaves this one, so a full
    // or failing browser storage never loses a file.
    target._save();
    _docs.removeWhere(gone.contains);
    _decidedThisSession.removeAll(gone.map((d) => d.id));
    _save();
    notifyListeners();
    for (final blob in copied) {
      await bridge.deleteOriginal(blob);
    }
    return (moved: gone.length, there: there);
  }

  @override
  Future<String?> editFiled(String id, {required String categoryCode, String? year, DateTime? expiry}) async {
    if (HeadView._elsewhere(id)) {
      return _changeAt([id], (r, own) => r.editFiled(own.single, categoryCode: categoryCode, year: year, expiry: expiry));
    }
    if (_busy != null) return 'An operation is already in progress.';
    if (!canEditVault) return viewerNote;
    final d = _find(id);
    if (d == null || d.decision != Decision.filed) return null;
    final target = categories.where((c) => c.code == categoryCode).firstOrNull;
    if (target == null) return 'এই category পাওয়া যায়নি।';
    if (!canAccessRestrictedInTeam && (target.restricted || _cat(d).restricted)) return restrictedRoleNote;
    final y = year?.trim() ?? '';
    if (y.isNotEmpty && !RegExp(r'^[0-9]{4}$').hasMatch(y)) return 'Use a four-digit year.';
    final now = _clock();
    final oldPlace = '${_folders(d).join('/')}/${d.newName}';
    final changes = <String>[];
    if (d.categoryCode != target.code) {
      d.log('Category changed', '${_cat(d).en} → ${target.en}', now);
      d.categoryCode = target.code;
      changes.add(target.en);
    }
    final newYear = y.isEmpty ? null : y;
    if (newYear != d.year) {
      d.log('Year corrected', '${d.year ?? '—'} → ${newYear ?? '—'}', now);
      d.year = newYear;
      changes.add(newYear ?? 'no year');
    }
    if (expiry != d.expiry) {
      d.log('Expiry corrected', expiry == null ? 'Removed' : formatDay(expiry), now);
      d.expiry = expiry;
      changes.add(expiry == null ? 'no expiry' : formatDay(expiry));
    }
    if (changes.isEmpty) return 'কিছু বদলায়নি।';
    d.confidence = 100; // a person corrected it
    d.newName = _name(d, _cat(d));
    if (d.cloudId != null && '${_folders(d).join('/')}/${d.newName}' != oldPlace) d.cloudMovePending = true;
    _save();
    notifyListeners();
    final cloudNote = await _applyCloudMoves();
    return [
      'ঠিক করা হয়েছে: ${d.newName}',
      if (cloudNote != null) cloudNote,
    ].join(', ') + '।';
  }

  /// Keeps only characters every cloud accepts, without an extension.
  static String cleanOwnName(String raw) {
    var s = raw.trim().replaceAll(RegExp(r'\.(pdf|jpe?g|png|webp|docx?|tiff?)$', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    s = s.replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
    return s.length > 120 ? s.substring(0, 120).trim() : s;
  }

  @override
  Future<String?> renameDocument(String id, String name) async {
    if (HeadView._elsewhere(id)) return _changeAt([id], (r, own) => r.renameDocument(own.single, name));
    if (_busy != null) return 'An operation is already in progress.';
    if (!canEditVault) return viewerNote;
    final d = _find(id);
    if (d == null || d.decision == Decision.rejected) return null;
    final own = cleanOwnName(name);
    final next = own.isEmpty ? null : own;
    if (next == d.customName) return null;
    final oldPlace = '${_folders(d).join('/')}/${d.newName}';
    final before = d.newName;
    d.customName = next;
    d.newName = _name(d, _cat(d));
    d.log('Renamed', '$before → ${d.newName}', _clock());
    if (d.cloudId != null && '${_folders(d).join('/')}/${d.newName}' != oldPlace) d.cloudMovePending = true;
    _save();
    notifyListeners();
    final cloudNote = d.decision == Decision.filed ? await _applyCloudMoves() : null;
    return ['নাম বদলানো হয়েছে: ${d.newName}', if (cloudNote != null) cloudNote].join(', ') + '।';
  }

  @override
  Future<String?> fixPage(String id) async {
    if (HeadView._elsewhere(id)) return _changeAt([id], (r, own) => r.fixPage(own.single));
    if (_busy != null) return 'An operation is already in progress.';
    if (!canEditVault) return viewerNote;
    final d = _find(id);
    if (d == null || d.decision == Decision.rejected) return null;
    if (!DocumentRepository.canFixPage(d.mime)) return 'Fix page শুধু ছবি (JPG, PNG) file-এ কাজ করে।';
    final bytes = d.local ? await bridge.loadOriginal(_blob(d.id)) : null;
    if (bytes == null) return 'এই file টা এই device-এ নেই।';
    final fixed = await bridge.fixPage(name: d.newName, mime: d.mime, bytes: bytes);
    if (fixed == null) return null;
    final scope = _prefix;
    if (_find(id) == null || scope != _prefix) return 'File-টা এর মধ্যে বদলে গেছে, আবার চেষ্টা করুন।';
    final page = ScanPage(jpeg: fixed.jpeg, width: fixed.width, height: fixed.height);
    final out = fixed.asPdf ? buildA4Pdf(page) : fixed.jpeg;
    final newId = sha256.convert(out).toString();
    if (_docs.any((x) => x.id == newId)) return 'এই রকম ঠিক করা copy আগেই আছে।';
    final stem = d.originalName.replaceAll(RegExp(r'\.[A-Za-z0-9]{2,5}$'), '');
    final now = _clock();
    await bridge.saveOriginal(_blob(newId), out);
    final doc = LocalDoc(
      id: newId,
      originalName: '$stem.${fixed.asPdf ? 'pdf' : 'jpg'}',
      path: d.path,
      mime: fixed.asPdf ? 'application/pdf' : 'image/jpeg',
      size: out.length,
      addedAt: d.addedAt,
      source: d.source,
      categoryCode: d.categoryCode,
      confidence: d.confidence,
      decision: d.decision,
      newName: d.newName,
      year: d.year,
      expiry: d.expiry,
      text: d.text,
      autoFiled: d.autoFiled,
      ocrPrivate: d.ocrPrivate,
      customName: d.customName,
      history: [for (final h in d.history) Map.of(h)],
    );
    doc.newName = _name(doc, _cat(doc));
    doc.log(
      'Page fixed',
      '${fixed.asPdf ? 'A4 PDF' : 'JPG'} · ${fixed.width}×${fixed.height} px · the photo as it came is in Trash for $trashDays days',
      now,
    );
    if (_decidedThisSession.contains(d.id)) _decidedThisSession.add(newId);
    // The photo as it came goes to Trash (kept, restorable), not away.
    _docs.remove(d);
    _trash.removeWhere((t) => t.id == d.id);
    d.trashedAt = now;
    d.log('Moved to Trash', 'Replaced by the fixed page ${doc.newName}', now);
    _trash.insert(0, d);
    _docs.add(doc);
    _save();
    _saveTrash();
    notifyListeners();
    String? cloud;
    if (doc.decision == Decision.filed && autoSync) cloud = await _uploadToConnectedClouds(doc);
    return [
      'Page ঠিক করে রাখা হয়েছে: ${doc.newName}',
      'আগের ছবিটা Trash-এ আছে',
      if (cloud != null) cloud,
    ].join(', ') + '।';
  }

  /// Moves Drive copies whose category or name changed. Returns a note when
  /// some still wait for Drive.
  Future<String?> _applyCloudMoves() async {
    final due = _docs.where((d) => d.cloudMovePending && d.cloudId != null).toList();
    if (due.isEmpty) return null;
    if (_token == null) return 'Drive-এর copy পরের sync-এ নতুন folder-এ যাবে';
    var failed = 0;
    for (final d in due) {
      try {
        await bridge.driveMove(token: _token!, fileId: d.cloudId!, folders: _folders(d), name: d.newName);
        d.cloudMovePending = false;
        d.log('Moved in Google Drive', _folders(d).skip(2).join(' / '), _clock());
      } catch (e) {
        failed++;
        if ('$e'.contains('401')) _dropDrive();
      }
    }
    _save();
    notifyListeners();
    return failed == 0 ? null : '$failedটা Drive copy এখনো সরানো যায়নি, পরে আবার চেষ্টা হবে';
  }

  @override
  bool get isEmpty => _vaults.every((r) => r._docs.isEmpty);

  double? _busyProgress;
  bool _canCancelBusy = false;
  bool _cancelRequested = false;

  @override
  String? get busyMessage => _busy;

  @override
  double? get busyProgress => _busyProgress;

  @override
  bool get canCancelBusy => _canCancelBusy && !_cancelRequested;

  @override
  void cancelBusy() {
    if (!_canCancelBusy || _cancelRequested) return;
    _cancelRequested = true;
    _busy = 'Cancelling after current file…';
    notifyListeners();
  }

  Iterable<LocalDoc> get _filed => _docs.where((d) => d.decision == Decision.filed);
  Iterable<LocalDoc> get _allDocs => _vaults.expand((r) => r._docs);
  Iterable<LocalDoc> get _allFiled => _vaults.expand((r) => r._filed);
  Iterable<LocalDoc> get _allWaiting => _vaults.expand((r) => r._waiting);
  Iterable<LocalDoc> get _waiting => _docs.where((d) => d.decision == Decision.waiting);

  @override
  int get waitingCount => _allWaiting.length;

  DocCategory _cat(LocalDoc d) => categoryByCode(categories, d.categoryCode);

  /// Readable vault name, made unique within the document's folder.
  String _name(LocalDoc d, DocCategory c) {
    final own = d.customName;
    final ext = RegExp(r'\.([A-Za-z0-9]{2,5})$').firstMatch(d.originalName)?.group(0)?.toLowerCase() ?? '';
    final base = own != null && own.isNotEmpty
        ? '$own$ext'
        : suggestedName(category: c, originalName: d.originalName, year: d.year);
    final key = c.perYear && d.year != null ? '${c.code}/${d.year}' : c.code;
    final taken = {
      for (final o in _docs)
        if (!identical(o, d) && o.id != d.id && o.decision != Decision.rejected && _folderKey(o) == key)
          o.newName.toLowerCase(),
    };
    return uniqueName(base, (n) => taken.contains(n.toLowerCase()));
  }

  List<String> _folders(LocalDoc d) {
    final c = _cat(d);
    return ['RAR SmartDocs', _wsName, c.folder, if (c.perYear && d.year != null) d.year!];
  }

  String _folderKey(LocalDoc d) {
    final c = _cat(d);
    return c.perYear && d.year != null ? '${c.code}/${d.year}' : c.code;
  }

  bool _anyCloudVerified(LocalDoc d) =>
      d.cloudVerified || d.oneDriveVerified || d.webDavVerified || d.dropboxVerified;

  DocStatus _status(LocalDoc d) {
    if (d.decision == Decision.waiting) return DocStatus.review;
    if (d.cloudError != null ||
        (d.oneDriveError != null && (_usesOneDrive || !_anyCloudVerified(d))) ||
        (d.webDavError != null && (_usesWebDav || !_anyCloudVerified(d))) ||
        (d.dropboxError != null && (_usesDropbox || !_anyCloudVerified(d)))) {
      return DocStatus.failed;
    }
    if (_anyCloudVerified(d)) return DocStatus.verified;
    if (d.id == _sendingId) return DocStatus.sending;
    return (_token != null || _oneDriveToken != null || _webDavSession != null || _dropboxToken != null)
        ? DocStatus.uploading
        : DocStatus.filed;
  }

  String? _cloudProblem(LocalDoc d) {
    if (d.cloudError == null && d.oneDriveError != null) return oneDriveProblemText(d.oneDriveError!);
    final raw = d.cloudError ?? d.oneDriveError ?? d.webDavError ?? d.dropboxError;
    return raw == null ? null : cloudProblemText(raw);
  }

  String _sourceLabel(LocalDoc d) {
    final folder = d.path.contains('/') ? d.path.substring(0, d.path.lastIndexOf('/')) : '';
    final where = switch (d.source) {
      IntakeSource.whatsapp => 'WhatsApp',
      IntakeSource.pc => 'Folder scan',
      IntakeSource.phoneCamera => 'Camera',
      IntakeSource.upload => 'Added from this device',
    };
    return folder.isEmpty ? where : '$where · $folder';
  }

  List<int> _trend(Iterable<LocalDoc> docs) {
    final today = _clock();
    final counts = List<int>.filled(7, 0);
    for (final d in docs) {
      final age = DateTime(today.year, today.month, today.day)
          .difference(DateTime(d.addedAt.year, d.addedAt.month, d.addedAt.day))
          .inDays;
      if (age >= 0 && age < 7) counts[6 - age]++;
    }
    final max = counts.fold<int>(0, (a, b) => b > a ? b : a);
    return [for (final c in counts) max == 0 ? 8 : 8 + (c * 92 / max).round()];
  }

  @override
  List<PipelineStage> pipeline() {
    final cloudOn = storage().connected || oneDriveConnected || webDavConnected || dropboxConnected;
    return [
      PipelineStage(label: 'Capture', count: _allDocs.length, note: 'files added'),
      PipelineStage(label: 'Read (OCR)', count: _allDocs.where((d) => d.text.trim().isNotEmpty).length, note: 'বাংলা + English'),
      PipelineStage(label: 'Classify', count: _allDocs.where((d) => d.autoFiled).length, note: 'auto-filed'),
      PipelineStage(label: 'Review', count: _allWaiting.length, note: 'needs you', needsUser: _allWaiting.isNotEmpty),
      PipelineStage(
        label: 'Verify & file',
        count: cloudOn ? _allFiled.where(_anyCloudVerified).length : _allFiled.length,
        note: cloudOn ? 'in cloud' : 'filed here',
      ),
    ];
  }

  /// The newest changes across the vault (newest first).
  List<ActivityItem> recentActivity({int limit = 8}) {
    final all = <ActivityItem>[for (final r in _sisters) ...r.recentActivity(limit: limit)];
    final space = _shownSpace.isEmpty ? '' : _wsName;
    for (final d in _docs) {
      if (d.decision == Decision.rejected) continue;
      for (final h in d.history.take(6)) {
        final when = DateTime.tryParse(h['when'] ?? '');
        if (when == null) continue;
        all.add(ActivityItem(
          docId: _viewId(d),
          space: space,
          fileName: d.decision == Decision.waiting ? d.originalName : d.newName,
          title: h['title'] ?? '',
          detail: h['detail'] ?? '',
          when: when,
          waiting: d.decision == Decision.waiting,
        ));
      }
    }
    all.sort((a, b) => b.when.compareTo(a.when));
    return all.take(limit).toList();
  }

  /// What needs a look now: reviews, expiry dates and cloud copies.
  AttentionCounts attention() {
    final today = _clock();
    var expired = 0, soon = 0, pending = 0, failed = 0;
    for (final (r, d) in [for (final r in _vaults) for (final d in r._filed) (r, d)]) {
      final e = d.expiry;
      if (e != null) {
        final days = e.difference(DateTime(today.year, today.month, today.day)).inDays;
        if (days < 0) {
          expired++;
        } else if (days <= 60) {
          soon++;
        }
      }
      final st = r._status(d);
      if (st == DocStatus.failed) failed++;
      if (st == DocStatus.uploading || st == DocStatus.sending) pending++;
    }
    return AttentionCounts(waiting: waitingCount, expired: expired, expiringSoon: soon, uploadPending: pending, uploadFailed: failed);
  }

  @override
  List<Kpi> kpis() {
    final week = _clock().subtract(const Duration(days: 7));
    final filed = _allFiled.toList();
    final waiting = _allWaiting.toList()..sort((a, b) => a.addedAt.compareTo(b.addedAt));
    final oldest = waiting.isEmpty ? null : _clock().difference(waiting.first.addedAt).inDays;
    final soon = renewals();
    return [
      Kpi(
        label: 'Filed in vault',
        value: '${filed.length}',
        note: '+${filed.where((d) => d.addedAt.isAfter(week)).length} this week',
        trend: _trend(filed),
      ),
      Kpi(
        label: 'Waiting for your review',
        value: '${waiting.length}',
        note: oldest == null ? 'Nothing waiting' : (oldest == 0 ? 'Oldest: today' : 'Oldest: $oldest days'),
        trend: _trend(waiting),
      ),
      Kpi(
        label: 'Renewals in 60 days',
        value: '${soon.where((r) => r.daysLeft >= 0).length}',
        note: soon.isEmpty
            ? 'No expiry dates'
            : soon.any((r) => r.daysLeft < 0)
                ? '${soon.where((r) => r.daysLeft < 0).length} already expired'
                : '${soon.first.title}: ${soon.first.daysLeft} days',
        trend: _trend(_allDocs.where((d) => d.expiry != null)),
      ),
      Kpi(
        label: 'Duplicates prevented',
        value: '${_vaults.fold<int>(0, (n, r) => n + r._duplicates)}',
        note: 'Saved ${formatSize(_vaults.fold<int>(0, (n, r) => n + r._duplicateBytes))}',
        trend: const [],
      ),
    ];
  }

  @override
  List<IntakeItem> intake() {
    final recent = [
      for (final r in _vaults)
        for (final d in r._docs)
          if (d.decision != Decision.rejected) (r, d),
    ]..sort((a, b) => b.$2.addedAt.compareTo(a.$2.addedAt));
    final all = showsAll;
    return [
      for (final (r, d) in recent.take(8))
        IntakeItem(
          id: r._viewId(d),
          fileName: d.decision == Decision.waiting ? d.originalName : d.newName,
          source: d.source,
          sourceLabel: r._sourceLabel(d),
          space: all ? r._wsName : '',
          filedAs: d.decision == Decision.waiting && d.confidence < 50
              ? 'Unclear'
              : [r._cat(d).en, if (d.year != null) d.year!].join(' · '),
          confidence: d.confidence,
          status: r._status(d),
        ),
    ];
  }

  @override
  List<Renewal> renewals() => [for (final r in _vaults) ...r._ownRenewals()]
    ..sort((a, b) => a.daysLeft.compareTo(b.daysLeft));

  List<Renewal> _ownRenewals() {
    final today = _clock();
    final out = <Renewal>[];
    for (final d in _filed) {
      if (d.expiry == null) continue;
      final days = d.expiry!.difference(DateTime(today.year, today.month, today.day)).inDays;
      if (days <= 60) {
        out.add(Renewal(title: [_cat(d).en, if (d.year != null) d.year!].join(' '), entity: _wsName, daysLeft: days));
      }
    }
    return out;
  }

  @override
  int vaultHealthPercent() {
    final filed = _allFiled.length;
    if (filed == 0) return 0;
    return (_allFiled.where(_anyCloudVerified).length * 100 / filed).round();
  }

  @override
  String vaultHealthNote() {
    final filed = _allFiled.length;
    final ok = _allFiled.where(_anyCloudVerified).length;
    if (filed == 0) return 'File যোগ করলে এখানে দেখাবে কতগুলোর copy cloud-এ যাচাই হয়েছে।';
    if (!storage().configured && !bridge.oneDriveConfigured && !webDavConnected && !dropboxConnected) {
      return '$filed files are filed on this device. Cloud যুক্ত হলে প্রতিটার copy যাচাই হবে।';
    }
    return '$ok of $filed files have a verified copy and checksum in cloud storage.';
  }

  @override
  List<ReviewItem> reviewQueue() {
    final items = [
      for (final r in _vaults)
        for (final d in r._docs)
          if (d.decision == Decision.waiting || _decidedThisSession.contains(r._viewId(d))) (r, d),
    ]..sort((a, b) => a.$2.addedAt.compareTo(b.$2.addedAt));
    final all = showsAll;
    return [for (final (r, d) in items) r._reviewItem(d, space: all ? r._wsName : '')];
  }

  ReviewItem _reviewItem(LocalDoc d, {String space = ''}) {
    final c = _cat(d);
    final lowConfidence = d.confidence < 50;
    return ReviewItem(
      id: _viewId(d),
      space: space,
      fileName: d.originalName,
      sourceLabel: _sourceLabel(d),
      suggestion: lowConfidence ? 'Unclear' : [c.en, if (d.year != null) d.year!].join(' · '),
      confidence: d.confidence,
      fields: [
        ExtractedField(label: 'Document type', value: c.en, confidence: d.confidence),
        ExtractedField(label: 'Year', value: d.year ?? '', confidence: d.year == null ? 30 : 90),
        ExtractedField(label: 'Expiry date', value: d.expiry == null ? '' : formatDay(d.expiry!), confidence: d.expiry == null ? 30 : 75),
      ],
      destination: [
        if (primaryStorage == CloudProvider.oneDrive && _oneDriveToken != null)
          'OneDrive'
        else if (primaryStorage == CloudProvider.webDav && _webDavSession != null)
          'WebDAV'
        else if (primaryStorage == CloudProvider.dropbox && _dropboxToken != null)
          'Dropbox'
        else if (_token != null)
          'Google Drive'
        else if (_oneDriveToken != null)
          'OneDrive'
        else if (_webDavSession != null)
          'WebDAV'
        else if (_dropboxToken != null)
          'Dropbox'
        else
          'Browser',
        ..._folders(d),
      ],
      expiry: d.expiry,
      filingStatus: _status(d),
      newName: d.newName,
      restricted: c.restricted,
      categoryCode: c.code,
      mime: d.mime,
      textSnippet: d.text.length > 600 ? '${d.text.substring(0, 600)}…' : d.text,
      readNote: d.history.where((h) => h['title'] == 'Text could not be read').map((h) => h['detail'] ?? '').firstOrNull,
      decision: d.decision,
    );
  }

  @override
  List<VaultFolder> folders() {
    if (!showsAll) return _ownFolders();
    return [
      VaultFolder(name: 'All documents', depth: 0, count: _allFiled.length),
      for (final r in _vaults)
        for (final f in r._ownFolders())
          VaultFolder(
            name: f.name,
            depth: f.depth + 1,
            key: f.key.isEmpty ? '@${r._space}' : '@${r._space}/${f.key}',
            count: f.count,
            restricted: f.restricted,
          ),
    ];
  }

  List<VaultFolder> _ownFolders() {
    final filed = _filed.toList();
    final out = <VaultFolder>[VaultFolder(name: _wsName, depth: 0, count: filed.length)];
    for (final c in categories) {
      final inCat = filed.where((d) => d.categoryCode == c.code).toList();
      if (inCat.isEmpty) continue;
      out.add(VaultFolder(name: c.folder, depth: 1, key: c.code, count: inCat.length, restricted: c.restricted));
      if (c.perYear) {
        final years = inCat.map((d) => d.year).whereType<String>().toSet().toList()..sort();
        for (final y in years) {
          out.add(VaultFolder(name: y, depth: 2, key: '${c.code}/$y', count: inCat.where((d) => d.year == y).length));
        }
      }
    }
    return out;
  }

  @override
  List<VaultDocument> documents() {
    final filed = [
      for (final r in _vaults)
        for (final d in r._filed) (r, d),
    ]..sort((a, b) => b.$2.addedAt.compareTo(a.$2.addedAt));
    final all = showsAll;
    return [for (final (r, d) in filed) r._document(d, spaceId: all ? r._space : '')];
  }

  VaultDocument _document(LocalDoc d, {String spaceId = ''}) =>
        VaultDocument(
          id: _viewId(d),
          spaceId: spaceId,
          folderKey: _folderKey(d),
          searchText: '${_cat(d).bn} ${d.text}',
          expiryDate: d.expiry,
          categoryCode: d.categoryCode,
          year: d.year,
          fileName: d.newName,
          entity: _wsName,
          docType: _cat(d).en,
          expires: d.expiry == null ? '—' : formatDay(d.expiry!),
          status: _status(d),
          originalName: d.originalName,
          size: formatSize(d.size),
          mime: d.mime,
          driveLink: d.cloudLink,
          oneDriveLink: d.oneDriveLink,
          webDavLink: d.webDavLink,
          dropboxPath: d.dropboxPath,
          googleDriveVerified: d.cloudVerified,
          oneDriveVerified: d.oneDriveVerified,
          webDavVerified: d.webDavVerified,
          dropboxVerified: d.dropboxVerified,
          ocrPrivate: d.ocrPrivate,
          ocrProtectedByPolicy: isOcrPrivateForTeam(d),
          hasOriginal: d.local,
          cloudProblem: _cloudProblem(d),
          history: [
            for (final h in d.history)
              HistoryEvent(
                title: h['title'] ?? '',
                detail: h['detail'] ?? '',
                when: DateTime.tryParse(h['when'] ?? '') == null ? '' : formatWhen(DateTime.parse(h['when']!)),
              ),
          ],
        );

  @override
  StorageStatus storage() {
    final filed = _filed.toList();
    return StorageStatus(
      provider: primaryStorage == CloudProvider.local ? 'Google Drive' : primaryStorage.label,
      configured: bridge.driveClientId.isNotEmpty,
      connected: _token != null,
      filesInVault: filed.length,
      bytesInVault: filed.fold<int>(0, (a, d) => a + d.size),
      waitingForCloud: filed.where((d) => !d.cloudVerified).length,
      inCloud: filed.where((d) => d.cloudVerified).length,
      oneDriveConfigured: bridge.oneDriveConfigured,
      oneDriveConnected: oneDriveConnected,
      inOneDrive: filed.where((d) => d.oneDriveVerified).length,
      waitingForOneDrive: filed.where((d) => !d.oneDriveVerified).length,
      webDavConnected: _webDavSession != null,
      inWebDav: filed.where((d) => d.webDavVerified).length,
      waitingForWebDav: filed.where((d) => !d.webDavVerified).length,
      dropboxConnected: _dropboxToken != null,
      inDropbox: filed.where((d) => d.dropboxVerified).length,
      waitingForDropbox: filed.where((d) => !d.dropboxVerified).length,
      primaryProvider: primaryStorage,
      secondaryProvider: secondaryStorage,
    );
  }

  @override
  Future<Uint8List?> preview(String id) async => HeadView._elsewhere(id)
      ? _readAt(id, (r, own) => r.preview(own))
      : _find(id) == null ? null : bridge.loadOriginal(_blob(id));

  // ---- actions ------------------------------------------------------------

  void _setBusy(String? m, {double? progress, bool cancelable = false}) {
    _busy = m;
    _keepWorking(m != null);
    _busyProgress = m == null ? null : progress;
    _canCancelBusy = m != null && cancelable;
    if (m == null) _cancelRequested = false;
    notifyListeners();
  }

  /// Keeps the screen awake and the page from being frozen while work runs.
  /// Switching off waits a few turns, so the step from reading files to Drive
  /// copies does not drop the wake lock in between.
  void _keepWorking(bool on) {
    if (!_ownsPage) return;
    if (on) {
      if (!_keptWorking) {
        _keptWorking = true;
        bridge.keepWorking(true);
      }
    } else if (_keptWorking && !_keepOffPending) {
      _keepOffPending = true;
      unawaited(() async {
        for (var i = 0; i < 3; i++) {
          await bridge.yieldTask();
        }
        _keepOffPending = false;
        if (_busy == null && _keptWorking && !_disposed) {
          _keptWorking = false;
          bridge.keepWorking(false);
        }
      }());
    }
  }

  @override
  Future<String?> addFiles({bool folder = false}) async {
    if (!canEditVault) return viewerNote;
    final scope = _prefix;
    _syncKnownFileHints();
    final batch = await bridge.pickBatch(folder: folder);
    if (batch == null || batch.files.isEmpty) {
      batch?.dispose();
      return folder ? 'এই folder-এ কোনো ছবি বা PDF পাওয়া যায়নি।' : null;
    }
    if (scope != _prefix || !allowDrops) {
      batch.dispose();
      return 'Workspace changed. Pick the files again.';
    }
    return addPickedBatch(batch);
  }

  /// Reads, de-duplicates, classifies and files each picked file.
  Future<String?> addPicked(List<PickedFile> files, {String? extracted}) =>
      addPickedBatch(PickedBatch.fromList(files), extracted: extracted);

  /// Streams a [PickedBatch] one file at a time to keep RAM usage flat,
  /// checkpoints vault persistence every 10 files, survives per-file read
  /// errors, and supports graceful user cancellation.
  Future<String?> addPickedBatch(PickedBatch batch, {String? extracted}) async {
    final scope = _prefix;
    final routed = <String, String>{};
    if (!canEditVault) {
      batch.dispose();
      return viewerNote;
    }
    if (_busy != null) {
      batch.dispose();
      return 'আগের file-গুলো এখনো process হচ্ছে, একটু পরে চেষ্টা করুন।';
    }
    final total = batch.files.length;
    if (total == 0) {
      batch.dispose();
      return null;
    }
    var added = 0, auto = 0, review = 0, dup = 0, failed = 0;
    var cancelled = false;
    final unsaved = <LocalDoc>[];
    final rejected = {for (final d in _docs) if (d.decision == Decision.rejected) d.id};
    final existing = {for (final d in _docs) if (d.decision != Decision.rejected) d.id};

    Future<void> flushUnsaved() async {
      if (unsaved.isEmpty) return;
      try {
        _save();
        unsaved.clear();
      } catch (_) {
        for (final doc in unsaved) {
          _docs.remove(doc);
          existing.remove(doc.id);
          await bridge.deleteOriginal(_blob(doc.id));
        }
        unsaved.clear();
        rethrow;
      }
    }

    try {
      for (var i = 0; i < total; i++) {
        if (_cancelRequested) {
          cancelled = true;
          break;
        }
        final handle = batch.files[i];
        _setBusy(
          'Reading ${i + 1} of $total: ${handle.name}',
          progress: i / total,
          cancelable: total > 1,
        );
        if (i > 0 && total > 1) {
          // Let the progress bar and Cancel button breathe. Not a timer:
          // Chrome slows timers to a crawl while the app is hidden.
          await bridge.yieldTask();
          if (_cancelRequested) {
            cancelled = true;
            break;
          }
        }
        Uint8List? bytes;
        try {
          bytes = await batch.readBytes(handle.index);
        } catch (_) {
          failed++;
          continue;
        }
        if (bytes == null || bytes.isEmpty) {
          failed++;
          continue;
        }
        final f = PickedFile(name: handle.name, path: handle.path, mime: handle.mime, bytes: bytes);
        final id = sha256.convert(f.bytes).toString();
        if (existing.contains(id)) {
          final known = _docs.where((d) => d.id == id).firstOrNull;
          if (known != null && !known.local) {
            // A team member added it elsewhere; now the file is here too.
            await bridge.saveOriginal(_blob(id), f.bytes);
            known.local = true;
            known.log('File added on this device', f.path, _clock());
            _persist();
          }
          dup++;
          _duplicates++;
          _duplicateBytes += f.bytes.length;
          continue;
        }

        var text = '';
        String? readError;
        try {
          text = extracted ?? (isDocx(f.name, f.mime) ? docxText(f.bytes) ?? '' : await bridge.extractText(f));
        } catch (e) {
          readError = '$e'.replaceFirst('Bad state: ', '');
        }
        final destination = _businessRoute(f, text) ?? _companyRoute(f, text);
        if (destination != null) {
          final target = LiveRepository._target(bridge, _clock, _actor, destination.id).._token = _token;
          try {
            if (destination.team) {
              // A sister company's team vault: file it there and share it.
              target
                .._team = _team
                ..teamAutoSync = false
                .._wsName = destination.name
                .._wsKind = destination.kind;
            }
            await target.addPicked([f], extracted: text);
            if (destination.team) await target.syncTeam();
            routed[destination.id] = destination.name;
          } finally {
            target.dispose();
          }
          continue;
        }
        await bridge.saveOriginal(_blob(id), f.bytes);
        final now = _clock();
        final c = classify(fileName: f.name, text: text, categories: categories, now: now);
        final whatsapp = looksLikeWhatsApp(f.name, f.path);
        final doc = LocalDoc(
          id: id,
          originalName: f.name,
          path: f.path,
          mime: f.mime,
          size: f.bytes.length,
          addedAt: now,
          source: whatsapp ? IntakeSource.whatsapp : (f.path.contains('/') ? IntakeSource.pc : IntakeSource.upload),
          categoryCode: c.category.code,
          confidence: c.confidence,
          decision: shouldAutoFile(c) ? Decision.filed : Decision.waiting,
          newName: f.name,
          year: c.year,
          expiry: c.expiry,
          text: text.length > 4000 ? text.substring(0, 4000) : text,
          autoFiled: shouldAutoFile(c),
        );
        doc.newName = _name(doc, c.category);
        doc.log('Added', f.path, now);
        if (readError != null) doc.log('Text could not be read', readError, now);
        if (doc.autoFiled) {
          doc.log('Auto-filed by rule', '${c.category.en} · ${c.confidence}% sure', now);
          auto++;
        } else {
          review++;
        }
        if (_trash.any((t) => t.id == id)) {
          _trash.removeWhere((t) => t.id == id);
          _saveTrash();
        }
        if (rejected.remove(id)) {
          _decidedThisSession.remove(id);
          _docs.removeWhere((d) => d.id == id);
        }
        existing.add(id);
        _docs.add(doc);
        unsaved.add(doc);
        added++;
        // Checkpoint vault metadata every 10 files instead of serializing full JSON
        // on every file; while the app is hidden, after each file, since the
        // browser may freeze or close a hidden page at any moment.
        if (unsaved.length >= 10 || bridge.pageHidden) {
          await flushUnsaved();
        }
      }
      await flushUnsaved();
      if (dup > 0) _save();
    } finally {
      batch.dispose();
      _setBusy(null);
    }
    if (_prefix != scope) return null;
    if (_ownsPage && routed.length == 1 && added == 0 && dup == 0 && failed == 0) switchSpace(routed.keys.single);
    if (!cancelled && autoSync && auto > 0) {
      await _autoSyncConnectedClouds();
    }
    final parts = <String>[
      if (routed.isNotEmpty) 'Business → ${routed.values.join(", ")} · Open from your profile',
      if (added > 0) '$addedটা file যোগ হয়েছে',
      if (auto > 0) '$autoটা নিজে থেকে ঠিক জায়গায় গেছে',
      if (review > 0) '$reviewটা Review-এ আপনার জন্য অপেক্ষা করছে',
      if (dup > 0) '$dupটা আগে থেকেই ছিল, তাই বাদ',
      if (failed > 0) '$failedটা পড়া যায়নি',
      if (cancelled) 'বাতিল করা হয়েছে',
    ];
    return parts.isEmpty ? null : '${parts.join(', ')}।';
  }

  LocalDoc? _find(String id) => _docs.where((d) => d.id == id).firstOrNull;

  @override
  Future<String?> approve(String id, {String? categoryCode, String? year, DateTime? expiry, bool editExpiry = false}) async {
    if (HeadView._elsewhere(id)) {
      return _changeAt([id], (r, own) =>
          r.approve(own.single, categoryCode: categoryCode, year: year, expiry: expiry, editExpiry: editExpiry));
    }
    final d = _find(id);
    if (d == null || d.decision != Decision.waiting || _busy != null) return null;
    if (!canEditVault) return viewerNote;
    final targetCat = categoryByCode(categories, categoryCode ?? d.categoryCode);
    if (!canAccessRestrictedInTeam && (targetCat.restricted || _cat(d).restricted)) {
      return restrictedRoleNote;
    }
    if (year != null && year.trim().isNotEmpty && !RegExp(r'^[0-9]{4}$').hasMatch(year.trim())) {
      return 'Use a four-digit year.';
    }
    final now = _clock();
    if (editExpiry && expiry != d.expiry) {
      d.expiry = expiry;
      d.log('Expiry corrected', expiry == null ? 'Removed' : formatDay(expiry), now);
    }
    if (categoryCode != null && categoryCode != d.categoryCode) {
      d.categoryCode = categoryCode;
      d.log('Category changed', categoryByCode(categories, categoryCode).en, now);
    }
    if (year != null) d.year = year.trim().isEmpty ? null : year.trim();
    d.newName = _name(d, _cat(d));
    d.decision = Decision.filed;
    d.log('Approved', [_cat(d).en, if (d.year != null) d.year!].join(' · '), now);
    _decidedThisSession.add(id);
    _save();
    notifyListeners();
    if (autoSync) {
      final failure = await _uploadToConnectedClouds(d);
      _kickCloud();
      if (failure != null) return failure;
    }
    return null;
  }

  @override
  Future<String?> reject(String id) async {
    if (HeadView._elsewhere(id)) return _changeAt([id], (r, own) => r.reject(own.single));
    final d = _find(id);
    if (d == null || d.decision != Decision.waiting || _busy != null) return null;
    if (!canEditVault) return viewerNote;
    d.decision = Decision.rejected;
    d.log('Rejected', 'Not added to the vault', _clock());
    // A rejected file leaves the queue at once: its original is gone too.
    _decidedThisSession.remove(id);
    await bridge.deleteOriginal(_blob(id));
    _save();
    notifyListeners();
    return 'Vault-এ রাখা হয়নি। আপনার computer-এ আসল file যেমন ছিল তেমনই আছে।';
  }

  @override
  Future<String?> downloadOriginal(String id) async {
    if (HeadView._elsewhere(id)) return _readAt(id, (r, own) => r.downloadOriginal(own));
    final d = _find(id);
    if (d == null) return null;
    final bytes = d.local ? await bridge.loadOriginal(_blob(id)) : null;
    if (bytes == null) {
      final link = (d.cloudLink != null && d.cloudLink!.isNotEmpty)
          ? d.cloudLink
          : (d.oneDriveLink != null && d.oneDriveLink!.isNotEmpty ? d.oneDriveLink : null);
      if (link != null) {
        bridge.openLink(link);
        return d.local ? 'এই browser-এ file-টা নেই, cloud-এ খুলছি।' : 'File-টা Drive-এ খুলছি। না খুললে যিনি যোগ করেছেন তাঁর কাছে access চাইতে হবে।';
      }
      return d.local
          ? 'এই browser-এ file-টা আর নেই। Cloud থেকে খুলুন।'
          : 'এই নথির file যিনি যোগ করেছেন তাঁর device-এ আছে। তিনি Drive-এ রাখলে এখান থেকে খোলা যাবে।';
    }
    bridge.download(d.newName, bytes, d.mime);
    return null;
  }

  @override
  Future<String?> openInCloud(String id) async {
    if (HeadView._elsewhere(id)) return _readAt(id, (r, own) => r.openInCloud(own));
    final d = _find(id);
    if (d?.cloudLink == null || d!.cloudLink!.isEmpty) return 'এই file এখনো Drive-এ যায়নি।';
    bridge.openLink(d.cloudLink!);
    return null;
  }

  @override
  Future<String?> removeFromVault(String id) async {
    if (HeadView._elsewhere(id)) return _changeAt([id], (r, own) => r.removeFromVault(own.single));
    final d = _find(id);
    if (d == null) return null;
    if (!canEditVault) return viewerNote;
    _docs.remove(d);
    _trash.removeWhere((t) => t.id == id);
    d.trashedAt = _clock();
    d.log('Moved to Trash', 'Restore within $trashDays days', d.trashedAt!);
    _trash.insert(0, d);
    _save();
    _saveTrash();
    notifyListeners();
    return d.cloudId == null
        ? 'Trash-এ সরানো হয়েছে। $trashDays দিনের মধ্যে Vault → Trash থেকে ফেরত আনা যাবে।'
        : 'Trash-এ সরানো হয়েছে। Drive-এর copy আগের মতোই আছে, $trashDays দিনের মধ্যে ফেরতও আনা যাবে।';
  }

  @override
  List<VaultDocument> trash() => [
        ..._ownTrash(_shownSpace),
        for (final r in _sisters) ...r._ownTrash(r._space),
      ];

  List<VaultDocument> _ownTrash(String spaceId) => [
        for (final d in _trash)
          VaultDocument(
            id: _viewId(d),
            spaceId: spaceId,
            folderKey: '',
            fileName: d.newName,
            entity: _wsName,
            docType: _cat(d).en,
            expires: d.trashedAt == null
                ? ''
                : '${(trashDays - _clock().difference(d.trashedAt!).inDays).clamp(0, trashDays)} days left',
            status: _status(d),
            originalName: d.originalName,
            size: formatSize(d.size),
            mime: d.mime,
            driveLink: d.cloudLink,
            history: const [],
            expiryDate: d.trashedAt,
          ),
      ];

  @override
  Future<String?> restoreFromTrash(String id) async {
    if (HeadView._elsewhere(id)) return _changeAt([id], (r, own) => r.restoreFromTrash(own.single));
    final d = _trash.where((t) => t.id == id).firstOrNull;
    if (d == null) return null;
    if (!canEditVault) return viewerNote;
    _trash.remove(d);
    if (!_docs.any((x) => x.id == id)) {
      d.trashedAt = null;
      d.log('Restored from Trash', '', _clock());
      _docs.add(d);
    }
    _save();
    _saveTrash();
    notifyListeners();
    return '${d.newName} আবার Vault-এ ফিরেছে।';
  }

  @override
  Future<String?> deleteForever(String id, {bool alsoCloud = false}) async {
    if (HeadView._elsewhere(id)) return _changeAt([id], (r, own) => r.deleteForever(own.single, alsoCloud: alsoCloud));
    final d = _trash.where((t) => t.id == id).firstOrNull;
    if (d == null) return null;
    if (!canEditVault) return viewerNote;
    final denied = await _deleteFromTeam(id);
    if (denied != null) return denied;
    final cloudGone = alsoCloud && await _trashInDrive(d);
    _trash.remove(d);
    if (!_docs.any((x) => x.id == id)) await bridge.deleteOriginal(_blob(id));
    _saveTrash();
    notifyListeners();
    if (d.cloudId == null) return 'চিরতরে মুছে ফেলা হয়েছে।';
    if (cloudGone) return 'চিরতরে মুছে ফেলা হয়েছে। Drive-এর copy Drive-এর Trash-এ গেছে, সেখান থেকে ৩০ দিন ফেরত আনা যাবে।';
    return alsoCloud
        ? 'এই browser থেকে মুছে ফেলা হয়েছে, কিন্তু Drive-এর copy মোছা যায়নি। Drive-এ গিয়ে নিজে মুছে দিন।'
        : 'এই browser থেকে চিরতরে মুছে ফেলা হয়েছে। Drive-এর copy আগের মতোই আছে।';
  }

  @override
  Future<String?> emptyTrash({bool alsoCloud = false}) async {
    if (_sisters.any((r) => r._trash.isNotEmpty)) {
      return _changeAt([for (final d in trash()) d.id], (r, _) => r._emptyTrash(alsoCloud: alsoCloud));
    }
    return _emptyTrash(alsoCloud: alsoCloud);
  }

  Future<String?> _emptyTrash({required bool alsoCloud}) async {
    if (_trash.isEmpty) return 'Trash খালি।';
    if (!canEditVault) return viewerNote;
    if (_busy != null) return 'An operation is already in progress.';
    var gone = 0, kept = 0, driveGone = 0, driveFailed = 0;
    for (final d in _trash.toList()) {
      if (await _deleteFromTeam(d.id) != null) {
        kept++;
        continue;
      }
      if (alsoCloud && d.cloudId != null) {
        if (await _trashInDrive(d)) {
          driveGone++;
        } else {
          driveFailed++;
        }
      }
      _trash.remove(d);
      if (!_docs.any((x) => x.id == d.id)) await bridge.deleteOriginal(_blob(d.id));
      gone++;
    }
    _saveTrash();
    notifyListeners();
    final parts = <String>['$goneটা নথি চিরতরে মুছে ফেলা হয়েছে'];
    if (driveGone > 0) parts.add('$driveGoneটার Drive copy Drive-এর Trash-এ গেছে');
    if (driveFailed > 0) parts.add('$driveFailedটার Drive copy মোছা যায়নি, Drive-এ গিয়ে নিজে মুছুন');
    if (kept > 0) parts.add('$keptটা team নথি আপনার মোছার অনুমতি নেই বলে থেকে গেছে');
    return '${parts.join('। ')}।';
  }

  /// In a team vault the server must delete it too. Null when allowed.
  Future<String?> _deleteFromTeam(String id) async {
    final ws = teamWorkspaceId;
    if (ws == null || _team == null) return null;
    try {
      await syncTeam(); // the server must see it in Trash first
      await _team!.deleteDocument(ws, id);
      return null;
    } on TeamSyncDenied {
      return 'শুধু owner, admin বা যিনি যোগ করেছেন তিনিই চিরতরে মুছতে পারেন।';
    } catch (_) {
      return 'Team vault-এ পৌঁছানো যায়নি। Internet দেখে আবার চেষ্টা করুন।';
    }
  }

  /// Sends the Drive copy to Drive's trash. False when it could not.
  Future<bool> _trashInDrive(LocalDoc d) async {
    final fileId = d.cloudId;
    if (fileId == null) return true;
    if (_token == null && !await _refreshDrive()) return false;
    try {
      await bridge.driveTrash(token: _token!, fileId: fileId);
      return true;
    } catch (e) {
      if ('$e'.contains('401') && await _refreshDrive()) {
        try {
          await bridge.driveTrash(token: _token!, fileId: fileId);
          return true;
        } catch (_) {}
      }
      // Already gone from Drive counts as done.
      return '$e'.contains('404');
    }
  }

  @override
  Future<String?> rejectMany(Iterable<String> ids) async {
    if (ids.any(HeadView._elsewhere)) return _changeAt(ids, (r, own) => r.rejectMany(own));
    if (!canEditVault) return viewerNote;
    var n = 0;
    for (final id in ids.toList()) {
      final d = _find(id);
      if (d == null || d.decision != Decision.waiting) continue;
      await reject(id);
      n++;
    }
    return '$nটা file vault-এ রাখা হয়নি। আপনার computer-এর আসল file যেমন ছিল তেমনই আছে।';
  }

  @override
  Future<String?> removeMany(Iterable<String> ids) async {
    if (ids.any(HeadView._elsewhere)) return _changeAt(ids, (r, own) => r.removeMany(own));
    if (!canEditVault) return viewerNote;
    var n = 0;
    for (final id in ids.toList()) {
      if (_find(id) == null) continue;
      await removeFromVault(id);
      n++;
    }
    return '$nটা নথি Trash-এ সরানো হয়েছে। $trashDays দিনের মধ্যে ফেরত আনা যাবে।';
  }

  @override
  Future<String?> scanDocument() async {
    if (!canEditVault) return viewerNote;
    final scope = _prefix;
    final pages = await bridge.scanPages();
    if (pages.isEmpty) return null;
    if (scope != _prefix || !allowDrops) return 'Workspace changed. Scan again.';
    final name = scanFileName(_clock());
    final pdf = buildImagePdf(pages);
    return addPicked([PickedFile(name: name, path: name, mime: 'application/pdf', bytes: pdf)]);
  }

  @override
  Future<String?> exportReminders({String? id}) async {
    final items = [
      for (final r in _vaults)
      for (final d in r._filed)
        if (d.expiry != null && (id == null || r._viewId(d) == id))
          ExpiryReminder(
            // The same file in two companies is two reminders.
            id: '${d.id.substring(0, 24)}${identical(r, this) ? '' : '-${r._space.substring(0, r._space.length.clamp(0, 8))}'}',
            title: d.newName,
            expiry: d.expiry!,
            detail: '${r._cat(d).en} · ${r._wsName} · RAR SmartDocs',
          ),
    ];
    if (items.isEmpty) return 'কোনো document-এ মেয়াদের তারিখ নেই।';
    final ics = buildExpiryCalendar(items, now: _clock());
    final name = items.length == 1 ? 'Reminder - ${_safeSegment(items.single.title)}.ics' : 'SmartDocs expiry reminders.ics';
    bridge.download(name, Uint8List.fromList(utf8.encode(ics)), 'text/calendar');
    return items.length == 1
        ? 'Calendar file নামানো হয়েছে। খুললে মেয়াদের ৩০ ও ৭ দিন আগে মনে করিয়ে দেবে।'
        : '${items.length}টা মেয়াদের calendar file নামানো হয়েছে। খুললে প্রতিটার ৩০ ও ৭ দিন আগে মনে করিয়ে দেবে।';
  }

  @override
  Future<String?> exportZip() async {
    return exportSelection(null);
  }

  String _safeSegment(String input) {
    final segment = input.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim().replaceAll(RegExp(r'[. ]+$'), '');
    return segment.isEmpty ? '_' : segment;
  }

  Future<String?> exportSelection(Set<String>? ids) async {
    if (_busy != null) return 'An operation is already in progress.';
    final filed = [
      for (final r in _vaults)
        for (final d in r._filed)
          if (ids == null || ids.contains(r._viewId(d))) (r, d),
    ];
    if (filed.isEmpty) return 'Export করার মতো কোনো filed document নেই।';
    _setBusy('ZIP বানানো হচ্ছে…');
    try {
      final archive = Archive();
      final used = <String>{};
      var missing = 0;
      for (final (r, d) in filed) {
        final bytes = await bridge.loadOriginal(r._blob(d.id));
        if (bytes == null) {
          missing++;
          continue;
        }
        final segments = r._folders(d).map(_safeSegment).toList();
        final name = _safeSegment(d.newName);
        var path = [...segments, name].join('/');
        var n = 2;
        while (!used.add(path)) {
          final dot = name.lastIndexOf('.');
          final stem = dot > 0 ? name.substring(0, dot) : name;
          final ext = dot > 0 ? name.substring(dot) : '';
          path = [...segments, '${stem}_$n$ext'].join('/');
          n++;
        }
        archive.addFile(ArchiveFile(path, bytes.length, bytes));
      }
      if (archive.isEmpty) return 'No originals available for export.';
      final zip = ZipEncoder().encode(archive);
      final today = _clock();
      bridge.download(
        'RAR-SmartDocs-${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}.zip',
        Uint8List.fromList(zip),
        'application/zip',
      );
      return missing == 0
          ? '${filed.length}টা file folder অনুযায়ী সাজিয়ে ZIP download হয়েছে।'
          : '${filed.length - missing}টা file ZIP-এ গেছে; $missingটা এই browser-এ আর নেই।';
    } finally {
      _setBusy(null);
    }
  }

  Future<String?> disconnectCloud() async {
    if (_busy != null) return 'Wait for the current operation to finish.';
    _driveTimer?.cancel();
    _token = null;
    bridge.writeSetting(_driveKey, '{}');
    if (driveCanStayLinked) {
      try {
        await _driveLink!.unlinkDrive();
      } catch (_) {
        // The server may be unreachable; Google's own permission page can remove it too.
      }
    }
    driveAccount = null;
    driveLinked = false;
    notifyListeners();
    return 'Sync stopped. Existing Drive copies and Google permissions are unchanged.';
  }

  /// Links Drive on the server once, so it stays connected for days even
  /// when an hour-long browser token is in use now.
  Future<String?> keepDriveConnected() async {
    if (!driveCanStayLinked) return 'আগে Members থেকে email দিয়ে sign in করুন, তারপর এটা চাপুন।';
    _cloudFlows++;
    try {
      return await _keepDriveConnected();
    } finally {
      _cloudFlows--;
    }
  }

  Future<String?> _keepDriveConnected() async {
    _driveServerMissing = false;
    try {
      final scope = _prefix;
      final code = await bridge.driveCode();
      final grant = await _driveLink!.linkDrive(code);
      if (scope != _prefix) return 'Workspace changed. Please try again.';
      _useDriveGrant(grant);
      return 'Google Drive এখন দিনের পর দিন connect থাকবে।';
    } on DriveLinkError catch (e) {
      if (e.code == 'not_configured') _driveServerMissing = true;
      return e.message;
    } catch (e) {
      return 'Google-এর অনুমতি পাওয়া যায়নি ($e)।';
    }
  }

  @override
  Future<String?> connectCloud() async {
    _cloudFlows++;
    try {
      return await _connectCloud();
    } finally {
      _cloudFlows--;
    }
  }

  Future<String?> _connectCloud() async {
    if (bridge.driveClientId.isEmpty) {
      return 'Google Drive যুক্ত করার setup এখনো বাকি। Client ID পেলে এটা চালু হবে।';
    }
    if (driveCanStayLinked) {
      // Already linked on the server: a fresh token, no popup at all.
      if (await _refreshDrive()) return syncToCloud();
    }
    if (driveCanStayLinked && !_driveServerMissing) {
      try {
        final scope = _prefix;
        final code = await bridge.driveCode();
        final grant = await _driveLink!.linkDrive(code);
        if (scope != _prefix || !allowDrops) return 'Workspace changed. Please reconnect.';
        _useDriveGrant(grant);
        return await syncToCloud();
      } on DriveLinkError catch (e) {
        if (e.code != 'not_configured') return e.message;
        _driveServerMissing = true;
        // The server part is not set up yet: use the hour-long browser token.
      } catch (e) {
        return 'Google sign-in হয়নি ($e)।';
      }
    }
    try {
      final scope = _prefix;
      final token = await bridge.driveSignIn();
      if (scope != _prefix || !allowDrops) return 'Workspace changed. Please reconnect.';
      _token = token;
      driveLinked = false;
      _rememberDrive(token);
    } catch (e) {
      return 'Google sign-in হয়নি ($e)।';
    }
    notifyListeners();
    return syncToCloud();
  }

  @override
  Future<String?> syncToCloud() async {
    if (_busy != null) return 'An operation is already in progress.';
    _cloudFlows++;
    try {
      return await _syncToCloud();
    } finally {
      _cloudFlows--;
    }
  }

  Future<String?> _syncToCloud() async {
    if (_token == null && !await _refreshDrive()) return connectCloud();
    final moveNote = await _applyCloudMoves();
    final pending = _filed.where((d) => !d.cloudVerified && d.local).toList();
    if (pending.isEmpty) return moveNote == null ? 'সব file Drive-এ আছে, যাচাইও হয়েছে।' : '$moveNote।';
    var ok = 0, failed = 0;
    try {
      for (var i = 0; i < pending.length; i++) {
        _setBusy(
          'Drive-এ রাখছি ${i + 1} of ${pending.length}: ${pending[i].newName}',
          progress: i / pending.length,
        );
        if (_token == null) {
          failed += pending.length - i;
          break;
        }
        if (await _upload(pending[i], notify: false)) {
          ok++;
        } else {
          failed++;
        }
      }
    } finally {
      _setBusy(null);
    }
    return failed == 0
        ? '$okটা file Drive-এ রাখা আর md5 দিয়ে যাচাই হয়েছে।'
        : '$okটা Drive-এ গেছে, $failedটা যায়নি। পরে আবার চেষ্টা করুন।';
  }

  Future<bool> _upload(LocalDoc d, {bool notify = true, bool retry = true}) async {
    _sendingId = d.id;
    notifyListeners();
    try {
      return await _uploadNow(d, notify: notify, retry: retry);
    } finally {
      if (_sendingId == d.id) _sendingId = null;
      notifyListeners();
    }
  }

  Future<bool> _uploadNow(LocalDoc d, {bool notify = true, bool retry = true}) async {
    final bytes = await bridge.loadOriginal(_blob(d.id));
    if (bytes == null) {
      d.cloudError = 'original not on this device';
      _save();
      return false;
    }
    try {
      final r = await bridge.driveUpload(
        token: _token!,
        folders: _folders(d),
        name: d.newName,
        mime: d.mime,
        bytes: bytes,
      );
      final local = md5.convert(bytes).toString();
      d.cloudError = null;
      d.cloudId = r.fileId;
      d.cloudLink = r.link;
      d.cloudVerified = r.md5 == local;
      d.cloudError = d.cloudVerified ? null : 'checksum did not match';
      d.log(
        d.cloudVerified ? 'Verified in Google Drive' : 'Drive copy did not match',
        'md5 ${local.substring(0, 4)}…${local.substring(local.length - 4)}',
        _clock(),
      );
    } catch (e) {
      if ('$e'.contains('401') && retry) {
        // The access ended mid-way: get a fresh one and try this file once more.
        _token = null;
        if (await _refreshDrive()) return _uploadNow(d, notify: notify, retry: false);
      }
      d.cloudError = '$e';
      d.log('Drive-এ যায়নি', cloudProblemText('$e'), _clock());
      if ('$e'.contains('401')) _dropDrive();
    }
    _save();
    if (notify) notifyListeners();
    return d.cloudVerified;
  }
}
