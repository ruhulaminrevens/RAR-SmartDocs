/// Sign-in, workspace members, invitations and the audit log, kept in
/// Supabase (Auth + the Phase 01 tables and functions). Documents stay where
/// they are (this browser, then the owner's own Drive); only who may use the
/// workspace lives here.
///
/// Talks to Supabase over plain HTTPS so it works the same on every platform
/// and can be tested with a fake transport.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/drive_link.dart';
import '../data/team_sync.dart';
import '../platform/bridge.dart';

class CloudConfig {
  const CloudConfig({required this.url, required this.key});

  /// Public values baked into the build (config/public.json). The key is a
  /// publishable key: row level security decides what it can see.
  static const fromEnvironment = CloudConfig(
    url: String.fromEnvironment('SUPABASE_URL'),
    key: String.fromEnvironment('SUPABASE_KEY'),
  );

  static const none = CloudConfig(url: '', key: '');

  final String url;
  final String key;

  bool get enabled => url.isNotEmpty && key.isNotEmpty;
}

class CloudReply {
  const CloudReply(this.status, this.body);

  final int status;
  final String body;

  bool get ok => status >= 200 && status < 300;

  Object? get json => body.isEmpty ? null : jsonDecode(body);
}

abstract class CloudTransport {
  Future<CloudReply> send(String method, Uri uri, Map<String, String> headers, String? body);
}

class HttpCloudTransport implements CloudTransport {
  HttpCloudTransport([http.Client? client]) : _client = client ?? http.Client();

  final http.Client _client;

  @override
  Future<CloudReply> send(String method, Uri uri, Map<String, String> headers, String? body) async {
    final request = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) request.body = body;
    final response = await http.Response.fromStream(await _client.send(request));
    return CloudReply(response.statusCode, utf8.decode(response.bodyBytes));
  }
}

enum CloudState { unavailable, signedOut, linkSent, signedIn }

const memberRoles = ['admin', 'uploader', 'viewer'];

String roleLabel(String role) => switch (role) {
      'owner' => 'Owner',
      'admin' => 'Admin',
      'uploader' => 'Uploader',
      'viewer' => 'Viewer',
      _ => role,
    };

String roleHelp(String role) => switch (role) {
      'owner' => 'সব কিছু, member যোগ আর বাদ সহ',
      'admin' => 'File আর member সামলায় (admin বানাতে পারে না)',
      'uploader' => 'File যোগ করে, নিজের কাজের log দেখে',
      'viewer' => 'শুধু দেখে',
      _ => '',
    };

class CloudWorkspace {
  const CloudWorkspace({required this.id, required this.kind, required this.name, required this.seatLimit});

  final String id;
  final String kind;
  final String name;
  final int seatLimit;
}

class CloudMember {
  const CloudMember({required this.userId, required this.email, required this.role, required this.joinedAt});

  final String userId;
  final String email;
  final String role;
  final DateTime joinedAt;
}

class CloudInvite {
  const CloudInvite({required this.id, required this.email, required this.role, required this.expiresAt});

  final String id;
  final String email;
  final String role;
  final DateTime expiresAt;
}

class CloudEvent {
  const CloudEvent({required this.action, required this.actor, required this.detail, required this.at});

  final String action;
  final String actor;
  final String detail;
  final DateTime at;
}

class MailSettings {
  const MailSettings({
    required this.host,
    required this.port,
    required this.username,
    required this.fromEmail,
    required this.fromName,
    required this.enabled,
    required this.hasPassword,
    this.lastOkAt,
    this.lastError,
    this.lastErrorAt,
  });

  final String host;
  final int port;
  final String username;
  final String fromEmail;
  final String fromName;
  final bool enabled;
  final bool hasPassword;
  final DateTime? lastOkAt;
  final String? lastError;
  final DateTime? lastErrorAt;

  /// True when the newest attempt failed.
  bool get failing => lastErrorAt != null && (lastOkAt == null || lastErrorAt!.isAfter(lastOkAt!));
}

class _Session {
  _Session({required this.access, required this.refresh, required this.expiresAt, required this.userId, required this.email});

  String access;
  String refresh;
  DateTime expiresAt;
  final String userId;
  final String email;

  Map<String, Object> toJson() => {
        'access': access,
        'refresh': refresh,
        'expiresAt': expiresAt.toIso8601String(),
        'userId': userId,
        'email': email,
      };

  static _Session? fromJson(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return _Session(
        access: m['access'] as String,
        refresh: m['refresh'] as String,
        expiresAt: DateTime.parse(m['expiresAt'] as String),
        userId: m['userId'] as String,
        email: m['email'] as String,
      );
    } catch (_) {
      return null;
    }
  }
}

class CloudError implements Exception {
  const CloudError(this.message);

  final String message;

  @override
  String toString() => message;
}

class CloudAccount extends ChangeNotifier implements TeamSync, DriveLink {
  CloudAccount(this._bridge, {CloudConfig config = CloudConfig.fromEnvironment, CloudTransport? transport, DateTime Function()? clock})
      : _config = config,
        _transport = transport ?? HttpCloudTransport(),
        _now = clock ?? DateTime.now {
    _session = _Session.fromJson(_bridge.readSetting(_sessionKey));
    _pendingInvite = _nonEmpty(_bridge.readSetting(_inviteKey));
    _workspaceId = _nonEmpty(_bridge.readSetting(_workspaceKey));
  }

  static const _sessionKey = 'cloud.session.v1';
  static const _inviteKey = 'cloud.invite.v1';
  static const _workspaceKey = 'cloud.workspace.v1';

  final PlatformBridge _bridge;
  final CloudConfig _config;
  final CloudTransport _transport;
  final DateTime Function() _now;

  _Session? _session;
  String? _pendingInvite;
  String? _workspaceId;
  String? _linkSentTo;
  bool _busy = false;
  String? _lastError;

  List<CloudWorkspace> workspaces = const [];

  /// This person's role in each workspace, by workspace id.
  Map<String, String> myRoles = const {};
  bool _workspacesLoaded = false;
  List<CloudMember> members = const [];
  List<CloudInvite> invites = const [];
  List<CloudEvent> events = const [];

  /// The link made by the last [invite], shown once to the person who made it.
  String? lastInviteLink;
  String? lastInviteEmail;
  String? _lastInviteToken;

  /// Whether the signed-in person runs this SmartDocs server (may set its mail server).
  bool isPlatformAdmin = false;

  /// The mail server (SMTP) settings, for platform admins; null when none saved.
  MailSettings? mailSettings;

  bool get enabled => _config.enabled;
  bool get busy => _busy;
  String? get lastError => _lastError;
  String? get userId => _session?.userId;
  String? get email => _session?.email;
  String? get linkSentTo => _linkSentTo;
  bool get hasPendingInvite => _pendingInvite != null;

  CloudState get state {
    if (!enabled) return CloudState.unavailable;
    if (_session != null) return CloudState.signedIn;
    if (_linkSentTo != null) return CloudState.linkSent;
    return CloudState.signedOut;
  }

  CloudWorkspace? get workspace {
    for (final w in workspaces) {
      if (w.id == _workspaceId) return w;
    }
    return workspaces.isEmpty ? null : workspaces.first;
  }

  String? get myRole {
    final me = _session?.userId;
    for (final m in members) {
      if (m.userId == me) return m.role;
    }
    return null;
  }

  bool get canManage => myRole == 'owner' || myRole == 'admin';

  /// Roles the signed-in member may hand out.
  List<String> get assignableRoles => myRole == 'owner' ? memberRoles : const ['uploader', 'viewer'];

  String get siteUrl {
    final u = Uri.parse(_bridge.pageUrl);
    return Uri(scheme: u.scheme, host: u.host, port: u.hasPort ? u.port : null, path: u.path.isEmpty ? '/' : u.path).toString();
  }

  // ---------------------------------------------------------------------------
  // Start-up: read a sign-in link or an invite link the page was opened with.
  // ---------------------------------------------------------------------------

  /// Returns a message for the person when the page carried something.
  Future<String?> start() async {
    if (!enabled) return null;
    String? message;
    final page = Uri.parse(_bridge.pageUrl);
    final invite = page.queryParameters['invite'];
    final fragment = Uri.splitQueryString(page.fragment.startsWith('/') ? '' : page.fragment);
    final signinHash = page.queryParameters['signin'];
    final signinType = page.queryParameters['type'] ?? 'magiclink';
    final touched = invite != null ||
        signinHash != null ||
        fragment.containsKey('access_token') ||
        fragment.containsKey('error_description');

    if (invite != null && invite.length >= 32) {
      _pendingInvite = invite;
      _bridge.writeSetting(_inviteKey, invite);
      message = 'আপনাকে একটা workspace-এ যোগ দিতে ডাকা হয়েছে। Members-এ গিয়ে যে email-এ ডাকা হয়েছে সেটা দিয়ে sign in করুন।';
    }
    if (fragment.containsKey('error_description')) {
      message = _linkError(fragment['error_code'] ?? '', fragment['error_description'] ?? '');
    }
    final access = fragment['access_token'];
    final refreshToken = fragment['refresh_token'];
    if (touched) _bridge.replacePageUrl(siteUrl);

    if (signinHash != null && access == null) {
      message = await _verifyHash(signinHash, signinType);
    }
    if (access != null && refreshToken != null) {
      try {
        final user = await _call('GET', '/auth/v1/user', token: access);
        final m = user.json as Map<String, dynamic>;
        final seconds = int.tryParse(fragment['expires_in'] ?? '') ?? 3600;
        _session = _Session(
          access: access,
          refresh: refreshToken,
          expiresAt: _now().add(Duration(seconds: seconds)),
          userId: m['id'] as String,
          email: (m['email'] as String? ?? '').toLowerCase(),
        );
        _saveSession();
        _linkSentTo = null;
        message = 'Sign in হয়েছে: ${_session!.email}';
      } catch (e) {
        message = 'Sign-in link কাজ করেনি: $e';
      }
    }
    if (_session != null) {
      final joined = await _acceptPendingInvite();
      if (joined != null) message = joined;
      await refresh(quiet: true);
    }
    notifyListeners();
    return message;
  }

  /// Our own mail server sends links to this page with a token hash, so mail
  /// scanners that open the link cannot use up the one-time token.
  Future<String> _verifyHash(String hash, String type) async {
    const allowed = {'magiclink', 'invite', 'signup', 'email'};
    try {
      final reply = await _transport.send(
        'POST',
        Uri.parse('${_config.url}/auth/v1/verify'),
        _headers(null),
        jsonEncode({'type': allowed.contains(type) ? type : 'magiclink', 'token_hash': hash}),
      );
      if (!reply.ok) {
        final body = reply.body.toLowerCase();
        if (body.contains('expired') || body.contains('invalid') || reply.status == 403) {
          return 'Sign-in link-এর মেয়াদ শেষ বা আগে একবার ব্যবহার হয়েছে। নতুন link চান।';
        }
        throw CloudError(_authError(reply));
      }
      final m = reply.json as Map<String, dynamic>;
      final user = (m['user'] as Map).cast<String, dynamic>();
      _session = _Session(
        access: m['access_token'] as String,
        refresh: m['refresh_token'] as String,
        expiresAt: _now().add(Duration(seconds: (m['expires_in'] as num?)?.toInt() ?? 3600)),
        userId: user['id'] as String,
        email: (user['email'] as String? ?? '').toLowerCase(),
      );
      _saveSession();
      _linkSentTo = null;
      return 'Sign in হয়েছে: ${_session!.email}';
    } catch (e) {
      return 'Sign-in link কাজ করেনি: $e';
    }
  }

  String _linkError(String code, String description) {
    if (code == 'otp_expired' || description.toLowerCase().contains('expired')) {
      return 'Sign-in link-এর মেয়াদ শেষ বা আগে একবার ব্যবহার হয়েছে। নতুন link চান।';
    }
    return 'Sign in হয়নি: ${description.replaceAll('+', ' ')}';
  }

  // ---------------------------------------------------------------------------
  // Sign-in
  // ---------------------------------------------------------------------------

  Future<String?> sendLink(String rawEmail) async {
    final email = rawEmail.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return 'ঠিকঠাক একটা email লিখুন।';
    }
    return _guard(() async {
      // The owner's own mail server first; Supabase's built-in mailer when none is set.
      final own = await _mailFunction({'kind': 'signin', 'email': email}, signedIn: false);
      if (own.ok) {
        _linkSentTo = email;
        return '$email-এ sign-in link গেছে। এই browser-এই link-টা খুলুন।';
      }
      final ownCode = _code(own);
      if (own.status == 429) throw CloudError(_rateMessage(ownCode));
      if (own.status == 400) throw const CloudError('ঠিকঠাক একটা email লিখুন।');
      final reply = await _transport.send(
        'POST',
        Uri.parse('${_config.url}/auth/v1/otp').replace(queryParameters: {'redirect_to': siteUrl}),
        _headers(null),
        jsonEncode({'email': email, 'create_user': true}),
      );
      if (!reply.ok) throw CloudError(_authError(reply));
      _linkSentTo = email;
      return '$email-এ sign-in link গেছে। এই browser-এই link-টা খুলুন।';
    });
  }

  void cancelLink() {
    _linkSentTo = null;
    notifyListeners();
  }

  Future<String?> signOut() async {
    final s = _session;
    if (s != null) {
      try {
        await _transport.send('POST', Uri.parse('${_config.url}/auth/v1/logout'), _headers(s.access), null);
      } catch (_) {}
    }
    _clear();
    return 'Sign out হয়েছে। এই browser-এর file যেমন ছিল তেমনই আছে।';
  }

  // A magic link often opens a second tab. Read the session from this
  // origin, and clear all team-specific state before notifying the shell.
  Future<void> readBrowserSession() async {
    if (!enabled) return;
    if (busy) {
      _sessionPending = true;
      return;
    }
    _sessionPending = false;
    final next = _Session.fromJson(_bridge.readSetting(_sessionKey));
    if (next?.userId == _session?.userId) {
      _session = next;
      return;
    }
    _resetDirectory();
    _session = next;
    _workspaceId = _nonEmpty(_bridge.readSetting(_workspaceKey));
    _pendingInvite = _nonEmpty(_bridge.readSetting(_inviteKey));
    notifyListeners();
    if (next != null) await refresh(quiet: true);
  }

  bool _sessionPending = false;

  void _resetDirectory() {
    _linkSentTo = null;
    _lastError = null;
    lastInviteEmail = null;
    workspaces = const [];
    myRoles = const {};
    _workspacesLoaded = false;
    members = const [];
    invites = const [];
    events = const [];
    lastInviteLink = null;
    _lastInviteToken = null;
    isPlatformAdmin = false;
    mailSettings = null;
  }

  void _clear() {
    _session = null;
    _resetDirectory();
    _bridge.writeSetting(_sessionKey, '');
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Workspace data
  // ---------------------------------------------------------------------------

  Future<String?> refresh({bool quiet = false}) async {
    if (_session == null) return null;
    final result = await _guard(() async {
      final ws = await _rest('GET', '/rest/v1/workspaces',
          query: {'select': 'id,kind,name,seat_limit', 'status': 'eq.active', 'order': 'created_at'});
      final mine = await _rest('GET', '/rest/v1/workspace_members', query: {
        'select': 'workspace_id,role',
        'user_id': 'eq.${_session!.userId}',
        'status': 'eq.active',
      });
      myRoles = {
        for (final m in (mine as List).cast<Map<String, dynamic>>()) m['workspace_id'] as String: m['role'] as String,
      };
      _workspacesLoaded = true;
      workspaces = [
        for (final w in (ws as List).cast<Map<String, dynamic>>())
          CloudWorkspace(
            id: w['id'] as String,
            kind: w['kind'] as String,
            name: w['name'] as String,
            seatLimit: (w['seat_limit'] as num).toInt(),
          ),
      ];
      final current = workspace;
      if (current == null) {
        members = const [];
        invites = const [];
        events = const [];
        await _loadMailSettings();
        return null;
      }
      if (_workspaceId != current.id) {
        _workspaceId = current.id;
        _bridge.writeSetting(_workspaceKey, current.id);
      }
      final list = await _rest('POST', '/rest/v1/rpc/list_members', body: {'p_workspace_id': current.id});
      members = [
        for (final m in (list as List).cast<Map<String, dynamic>>())
          CloudMember(
            userId: m['user_id'] as String,
            email: m['email'] as String? ?? '',
            role: m['role'] as String,
            joinedAt: DateTime.parse(m['joined_at'] as String).toLocal(),
          ),
      ];
      if (canManage) {
        final inv = await _rest('GET', '/rest/v1/invitations', query: {
          'select': 'id,email_normalized,role,expires_at',
          'workspace_id': 'eq.${current.id}',
          'status': 'eq.pending',
          'order': 'created_at.desc',
        });
        final now = _now();
        invites = [
          for (final i in (inv as List).cast<Map<String, dynamic>>())
            CloudInvite(
              id: i['id'] as String,
              email: i['email_normalized'] as String,
              role: i['role'] as String,
              expiresAt: DateTime.parse(i['expires_at'] as String).toLocal(),
            ),
        ].where((i) => i.expiresAt.isAfter(now)).toList();
      } else {
        invites = const [];
      }
      final ev = await _rest('GET', '/rest/v1/audit_events', query: {
        'select': 'action,actor_user_id,resource_id,detail,occurred_at',
        'workspace_id': 'eq.${current.id}',
        'order': 'occurred_at.desc',
        'limit': '100',
      });
      await _loadMailSettings();
      final emails = {for (final m in members) m.userId: m.email};
      events = [
        for (final e in (ev as List).cast<Map<String, dynamic>>())
          CloudEvent(
            action: e['action'] as String,
            actor: emails[e['actor_user_id']] ?? 'আগের member',
            detail: _eventDetail(e, emails),
            at: DateTime.parse(e['occurred_at'] as String).toLocal(),
          ),
      ];
      return null;
    });
    return quiet ? null : result;
  }

  String _eventDetail(Map<String, dynamic> e, Map<String, String> emails) {
    final d = (e['detail'] as Map?)?.cast<String, dynamic>() ?? const {};
    final target = emails[e['resource_id']];
    return switch (e['action'] as String) {
      'workspace.create' => d['kind'] == 'personal' ? 'Personal workspace' : 'Company workspace',
      'invitation.create' => 'Role: ${roleLabel(d['role'] as String? ?? '')}',
      'member.join' => '${target ?? ''} · ${roleLabel(d['role'] as String? ?? '')}'.trim(),
      'member.role_change' =>
        '${target ?? ''} · ${roleLabel(d['from'] as String? ?? '')} → ${roleLabel(d['to'] as String? ?? '')}'.trim(),
      'member.remove' => target ?? '',
      _ => '',
    };
  }

  Future<String?> createWorkspace(String kind, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return 'Workspace-এর একটা নাম দিন।';
    return _guard(() async {
      final id = await _rest('POST', '/rest/v1/rpc/create_workspace', body: {'p_kind': kind, 'p_name': clean});
      _workspaceId = id as String;
      _bridge.writeSetting(_workspaceKey, _workspaceId!);
      await refresh(quiet: true);
      return '"$clean" workspace তৈরি হয়েছে। এখন member ডাকতে পারেন।';
    });
  }

  /// Workspaces where this person may invite (owner or admin).
  List<CloudWorkspace> get manageableWorkspaces => [
        for (final w in workspaces)
          if ((myRoles[w.id] ?? (w.id == workspace?.id ? myRole : null)) case 'owner' || 'admin') w,
      ];

  /// Creates a company workspace for each name not already there (a group of
  /// sister companies under one login).
  Future<String?> createCompanies(List<String> rawNames) async {
    final have = {for (final w in workspaces) w.name.trim().toLowerCase()};
    final names = <String>[];
    for (final raw in rawNames) {
      final n = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (n.isEmpty || n.length > 120) continue;
      if (have.add(n.toLowerCase())) names.add(n);
    }
    final skipped = rawNames.where((n) => n.trim().isNotEmpty).length - names.length;
    if (names.isEmpty) return skipped > 0 ? 'এই নামের company আগে থেকেই আছে।' : 'অন্তত একটা company-র নাম লিখুন।';
    return _guard(() async {
      var made = 0;
      for (final n in names) {
        await _rest('POST', '/rest/v1/rpc/create_workspace', body: {'p_kind': 'company', 'p_name': n});
        made++;
      }
      await refresh(quiet: true);
      return [
        '$madeটা company তৈরি হয়েছে।',
        if (skipped > 0) '$skippedটা নাম আগে থেকেই ছিল।',
        'উপরের workspace menu থেকে যেকোনোটা খুলুন।',
      ].join(' ');
    });
  }

  /// Invites one person to several companies at once. One link joins all.
  Future<String?> inviteToMany(String rawEmail, String role, List<String> workspaceIds) async {
    final email = rawEmail.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) return 'ঠিকঠাক একটা email লিখুন।';
    final allowed = {for (final w in manageableWorkspaces) w.id};
    final targets = workspaceIds.where(allowed.contains).toList();
    if (targets.isEmpty) return 'অন্তত একটা company বেছে নিন।';
    return _guard(() async {
      String? first;
      for (final id in targets) {
        final token = await _rest('POST', '/rest/v1/rpc/create_invitation',
            body: {'p_workspace_id': id, 'p_email': email, 'p_role': role});
        first ??= token as String;
      }
      _lastInviteToken = first;
      lastInviteLink = Uri.parse(siteUrl).replace(queryParameters: {'invite': first}).toString();
      lastInviteEmail = email;
      await refresh(quiet: true);
      return '${targets.length}টা company-র invite তৈরি। $email এই একটা link খুললেই সবগুলোতে যোগ হবে; ৭ দিন কাজ করবে।';
    });
  }

  Future<String?> invite(String rawEmail, String role) async {
    final ws = workspace;
    if (ws == null) return null;
    final email = rawEmail.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) return 'ঠিকঠাক একটা email লিখুন।';
    return _guard(() async {
      final token = await _rest('POST', '/rest/v1/rpc/create_invitation',
          body: {'p_workspace_id': ws.id, 'p_email': email, 'p_role': role});
      _lastInviteToken = token as String;
      lastInviteLink = Uri.parse(siteUrl).replace(queryParameters: {'invite': token}).toString();
      lastInviteEmail = email;
      await refresh(quiet: true);
      return 'Invite link তৈরি। Link-টা $email-কে পাঠান; ৭ দিন কাজ করবে।';
    });
  }

  Future<String?> revokeInvite(String id) => _guard(() async {
        await _rest('POST', '/rest/v1/rpc/revoke_invitation', body: {'p_invitation_id': id});
        lastInviteLink = null;
        await refresh(quiet: true);
        return 'Invite বাতিল হয়েছে।';
      });

  Future<String?> changeRole(String userId, String role) async {
    final ws = workspace;
    if (ws == null) return null;
    return _guard(() async {
      await _rest('POST', '/rest/v1/rpc/change_member_role',
          body: {'p_workspace_id': ws.id, 'p_user_id': userId, 'p_role': role});
      await refresh(quiet: true);
      return 'Role বদলে ${roleLabel(role)} হয়েছে।';
    });
  }

  Future<String?> removeMember(String userId) async {
    final ws = workspace;
    if (ws == null) return null;
    final leaving = userId == _session?.userId;
    return _guard(() async {
      await _rest('POST', '/rest/v1/rpc/remove_member', body: {'p_workspace_id': ws.id, 'p_user_id': userId});
      if (leaving) {
        _workspaceId = null;
        _bridge.writeSetting(_workspaceKey, '');
      }
      await refresh(quiet: true);
      return leaving ? 'আপনি workspace ছেড়ে দিয়েছেন।' : 'Member বাদ দেওয়া হয়েছে।';
    });
  }

  /// Emails the last invite link to the invited address through the owner's mail server.
  Future<String?> emailInvite() async {
    final token = _lastInviteToken;
    if (token == null) return null;
    return _guard(() async {
      final r = await _mailFunction({'kind': 'invite', 'token': token});
      if (r.ok) return 'Invite email গেছে: ${(r.json as Map)['to'] ?? lastInviteEmail}';
      throw CloudError(_mailError(r));
    });
  }

  Future<void> _loadMailSettings() async {
    try {
      isPlatformAdmin = (await _rest('POST', '/rest/v1/rpc/is_platform_admin', body: const {})) == true;
    } on CloudError {
      if (_session == null) rethrow;
      isPlatformAdmin = false;
    }
    if (!isPlatformAdmin) {
      mailSettings = null;
      return;
    }
    final rows = await _rest('POST', '/rest/v1/rpc/get_mail_settings', body: const {}) as List;
    if (rows.isEmpty) {
      mailSettings = null;
      return;
    }
    final m = (rows.first as Map).cast<String, dynamic>();
    DateTime? at(String k) => m[k] == null ? null : DateTime.parse(m[k] as String).toLocal();
    mailSettings = MailSettings(
      host: m['host'] as String,
      port: (m['port'] as num).toInt(),
      username: m['username'] as String,
      fromEmail: m['from_email'] as String,
      fromName: m['from_name'] as String,
      enabled: m['enabled'] as bool,
      hasPassword: m['has_password'] as bool,
      lastOkAt: at('last_ok_at'),
      lastError: m['last_error'] as String?,
      lastErrorAt: at('last_error_at'),
    );
  }

  /// Saves the mail server. An empty [password] keeps the stored one.
  Future<String?> saveMailSettings({
    required String host,
    required int port,
    required String username,
    required String password,
    required String fromEmail,
    required String fromName,
  }) async {
    if (host.trim().isEmpty || username.trim().isEmpty || fromEmail.trim().isEmpty) {
      return 'Server, username আর "From" email দিন।';
    }
    return _guard(() async {
      await _rest('POST', '/rest/v1/rpc/save_mail_settings', body: {
        'p_host': host.trim(),
        'p_port': port,
        'p_username': username.trim(),
        'p_password': password.isEmpty ? null : password,
        'p_from_email': fromEmail.trim(),
        'p_from_name': fromName.trim(),
      });
      await _loadMailSettings();
      return 'Email server save হয়েছে। এখন "Test email পাঠান" চাপুন।';
    });
  }

  Future<String?> sendTestMail() => _guard(() async {
        final r = await _mailFunction({'kind': 'test'});
        await _loadMailSettings();
        if (r.ok) return 'Test email গেছে: ${(r.json as Map)['to']}। Inbox দেখুন।';
        throw CloudError(_mailError(r));
      });

  // ---- Google Drive that stays connected (drive-token Edge Function) ------

  @override
  bool get canLinkDrive => enabled && _session != null;

  Future<CloudReply> _driveFunction(Map<String, Object?> body) async {
    await _freshToken();
    final token = _session?.access;
    if (token == null) throw const DriveLinkError('sign_in', 'আগে sign in করুন।');
    return _transport.send('POST', Uri.parse('${_config.url}/functions/v1/drive-token'), _headers(token), jsonEncode(body));
  }

  DriveLinkError _driveError(CloudReply r) {
    var code = 'server';
    try {
      code = ((r.json as Map)['error'] ?? code).toString();
    } catch (_) {}
    return DriveLinkError(code, switch (code) {
      'not_configured' => 'Drive-কে দীর্ঘ সময় connect রাখার server setup এখনো শেষ হয়নি।',
      'no_refresh_token' => 'Google এবার দীর্ঘ সময়ের অনুমতি দেয়নি। Google account-এর "Third-party access" থেকে RAR SmartDocs সরিয়ে আবার connect করুন।',
      'relink' || 'not_linked' => 'Google Drive আবার একবার connect করুন।',
      'sign_in' => 'আগে sign in করুন।',
      _ => 'Drive link server এখন সাড়া দিচ্ছে না (${r.status})।',
    });
  }

  DriveGrant _grant(CloudReply r) {
    final m = r.json as Map;
    return DriveGrant(
      token: m['access_token'] as String,
      expiresIn: Duration(seconds: (m['expires_in'] as num?)?.toInt() ?? 3600),
      email: (m['email'] as String?) ?? '',
    );
  }

  @override
  Future<DriveGrant> linkDrive(String code) async {
    final r = await _driveFunction({'action': 'link', 'code': code});
    if (!r.ok) throw _driveError(r);
    return _grant(r);
  }

  @override
  Future<DriveGrant?> driveToken() async {
    if (!canLinkDrive) return null;
    final r = await _driveFunction({'action': 'token'});
    if (r.status == 404) return null;
    if (!r.ok) throw _driveError(r);
    return _grant(r);
  }

  @override
  Future<void> unlinkDrive() async {
    if (!canLinkDrive) return;
    final r = await _driveFunction({'action': 'unlink'});
    if (!r.ok) throw _driveError(r);
  }

  Future<CloudReply> _mailFunction(Map<String, Object?> body, {bool signedIn = true}) async {
    if (signedIn) await _freshToken();
    final token = signedIn ? _session!.access : null;
    return _transport.send('POST', Uri.parse('${_config.url}/functions/v1/mail'), _headers(token), jsonEncode(body));
  }

  String _code(CloudReply r) {
    try {
      return ((r.json as Map)['code'] ?? '').toString();
    } catch (_) {
      return '';
    }
  }

  String _rateMessage(String code) => switch (code) {
        'too_soon' => 'এক মিনিটের মধ্যে আবার পাঠানো যায় না। একটু পরে চেষ্টা করুন।',
        'too_many' => 'এই email-এ এক ঘণ্টায় অনেকবার পাঠানো হয়েছে। পরে চেষ্টা করুন।',
        _ => 'এখন অনেক email যাচ্ছে। কিছুক্ষণ পরে চেষ্টা করুন।',
      };

  String _mailError(CloudReply r) {
    final code = _code(r);
    if (r.status == 429) return _rateMessage(code);
    return switch (code) {
      'not_configured' => 'Email server এখনো বসানো হয়নি। Sources & storage-এ বসান।',
      'forbidden' => 'এই কাজের অনুমতি আপনার নেই।',
      'not_authenticated' => 'আগে sign in করুন।',
      'smtp_failed' => 'Email server-এ পাঠানো যায়নি${(r.json as Map?)?['detail'] == null ? '' : ': ${(r.json as Map)['detail']}'}। Server, port, username আর password দেখুন।',
      _ => 'Email পাঠানো যায়নি (${r.status})।',
    };
  }

  /// Opens WhatsApp with [text] ready to send; the person picks who gets it.
  void shareOnWhatsApp(String text) =>
      _bridge.openLink(Uri.https('wa.me', '/', {'text': text}).toString());

  void chooseWorkspace(String id) {
    if (_busy || !workspaces.any((w) => w.id == id)) return;
    members = const [];
    invites = const [];
    events = const [];
    lastInviteLink = lastInviteEmail = _lastInviteToken = null;
    _workspaceId = id;
    _bridge.writeSetting(_workspaceKey, id);
    refresh(quiet: true);
  }

  Future<String?> _acceptPendingInvite() async {
    final token = _pendingInvite;
    if (token == null || _session == null) return null;
    try {
      final id = await _rest('POST', '/rest/v1/rpc/accept_invitation', body: {'p_token': token});
      _workspaceId = id as String;
      _bridge.writeSetting(_workspaceKey, _workspaceId!);
      _dropInvite();
      // Sister companies that invited the same email join with the same link.
      var more = 0;
      try {
        more = ((await _rest('POST', '/rest/v1/rpc/accept_my_invitations', body: const {})) as num?)?.toInt() ?? 0;
      } catch (_) {}
      return more > 0 ? 'Workspace-এ যোগ দিয়েছেন, সাথে আরও $moreটা company-তে।' : 'Workspace-এ যোগ দিয়েছেন।';
    } on CloudError catch (e) {
      // A wrong account keeps the invite so the right one can still use it.
      if (!e.message.contains('অন্য email')) _dropInvite();
      return e.message;
    }
  }

  void _dropInvite() {
    _pendingInvite = null;
    _bridge.writeSetting(_inviteKey, '');
  }

  // ---------------------------------------------------------------------------
  // Plumbing
  // ---------------------------------------------------------------------------

  // ---- Team vault (TeamSync) ---------------------------------------------

  @override
  bool get teamSpacesKnown => state != CloudState.signedIn || _workspacesLoaded;

  @override
  List<TeamSpace> get teamSpaces => state != CloudState.signedIn
      ? const []
      : [
          for (final w in workspaces)
            TeamSpace(
              id: w.id,
              name: w.name,
              kind: w.kind,
              role: myRoles[w.id] ?? (w.id == workspace?.id ? myRole : null) ?? 'viewer',
            ),
        ];

  @override
  Future<List<Map<String, dynamic>>> pullDocuments(String workspaceId) async {
    const page = 1000;
    final out = <Map<String, dynamic>>[];
    for (var offset = 0;; offset += page) {
      final rows = await _rest('GET', '/rest/v1/documents', query: {
        'select': '*',
        'workspace_id': 'eq.$workspaceId',
        'order': 'added_at,sha256',
        'limit': '$page',
        'offset': '$offset',
      });
      final list = (rows as List).cast<Map<String, dynamic>>();
      out.addAll(list);
      if (list.length < page) return out;
    }
  }

  @override
  Future<Map<String, dynamic>> saveDocument(String workspaceId, Map<String, Object?> doc) async {
    try {
      final row = await _rest('POST', '/rest/v1/rpc/save_document', body: {'p_workspace_id': workspaceId, 'p_doc': doc});
      return (row as Map).cast<String, dynamic>();
    } on CloudError catch (e) {
      if (e.message == _forbidden) throw const TeamSyncDenied();
      rethrow;
    }
  }

  @override
  Future<void> deleteDocument(String workspaceId, String sha256) async {
    try {
      await _rest('POST', '/rest/v1/rpc/delete_document', body: {'p_workspace_id': workspaceId, 'p_sha256': sha256});
    } on CloudError catch (e) {
      if (e.message == _forbidden) throw const TeamSyncDenied();
      rethrow;
    }
  }

  @override
  Future<List<Map<String, dynamic>>> searchAll({String query = '', DateTime? expiringBefore}) async {
    final q = query.replaceAll(RegExp(r'[^\p{L}\p{N}\p{M} ]+', unicode: true), ' ').trim();
    final params = <String, String>{
      'select': 'workspace_id,sha256,file_name,category_code,expires_on,status',
      'trashed_at': 'is.null',
      'status': 'neq.rejected',
      'limit': '60',
    };
    if (expiringBefore != null) {
      final d = expiringBefore;
      params['expires_on'] = 'lte.${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      params['order'] = 'expires_on';
    } else {
      if (q.length < 2) return const [];
      final like = '*${q.split(RegExp(r'\s+')).join('*')}*';
      params['or'] = '(file_name.ilike.$like,ocr_text.ilike.$like)';
      params['order'] = 'updated_at.desc';
    }
    final rows = await _rest('GET', '/rest/v1/documents', query: params);
    return (rows as List).cast<Map<String, dynamic>>();
  }

  static const _forbidden = 'এই কাজের অনুমতি আপনার role-এ নেই।';

  Future<String?> _guard(Future<String?> Function() body) async {
    _busy = true;
    _lastError = null;
    notifyListeners();
    try {
      return await body();
    } on CloudError catch (e) {
      _lastError = e.message;
      return e.message;
    } catch (e) {
      _lastError = 'Server-এ পৌঁছানো যায়নি। Internet দেখে আবার চেষ্টা করুন।';
      return _lastError;
    } finally {
      _busy = false;
      notifyListeners();
      if (_sessionPending) await readBrowserSession();
    }
  }

  Map<String, String> _headers(String? token) => {
        'apikey': _config.key,
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<CloudReply> _call(String method, String path, {String? token, Object? body}) async {
    final reply = await _transport.send(method, Uri.parse('${_config.url}$path'), _headers(token ?? _config.key),
        body == null ? null : jsonEncode(body));
    if (!reply.ok) throw CloudError(_authError(reply));
    return reply;
  }

  Future<Object?> _rest(String method, String path, {Map<String, String>? query, Object? body}) async {
    await _freshToken();
    var reply = await _send(method, path, query, body);
    if (reply.status == 401) {
      await _refreshToken();
      reply = await _send(method, path, query, body);
      if (reply.status == 401) {
        _clear();
        throw const CloudError('Sign-in-এর মেয়াদ শেষ। আবার sign in করুন।');
      }
    }
    if (!reply.ok) throw CloudError(_dbError(reply));
    return reply.json;
  }

  Future<CloudReply> _send(String method, String path, Map<String, String>? query, Object? body) {
    final uri = Uri.parse('${_config.url}$path').replace(queryParameters: query);
    return _transport.send(method, uri, _headers(_session!.access), body == null ? null : jsonEncode(body));
  }

  Future<void> _freshToken() async {
    final s = _session;
    if (s == null) throw const CloudError('আগে sign in করুন।');
    if (s.expiresAt.difference(_now()).inSeconds < 60) await _refreshToken();
  }

  Future<void> _refreshToken() async {
    final s = _session;
    if (s == null) return;
    final reply = await _transport.send(
      'POST',
      Uri.parse('${_config.url}/auth/v1/token').replace(queryParameters: {'grant_type': 'refresh_token'}),
      _headers(null),
      jsonEncode({'refresh_token': s.refresh}),
    );
    if (!reply.ok) {
      _clear();
      throw const CloudError('Sign-in-এর মেয়াদ শেষ। আবার sign in করুন।');
    }
    final m = reply.json as Map<String, dynamic>;
    s
      ..access = m['access_token'] as String
      ..refresh = m['refresh_token'] as String
      ..expiresAt = _now().add(Duration(seconds: (m['expires_in'] as num?)?.toInt() ?? 3600));
    _saveSession();
  }

  void _saveSession() => _bridge.writeSetting(_sessionKey, jsonEncode(_session!.toJson()));

  String _authError(CloudReply reply) {
    var code = '';
    var text = '';
    try {
      final m = (reply.json as Map).cast<String, dynamic>();
      code = (m['error_code'] ?? '').toString();
      text = (m['msg'] ?? m['error_description'] ?? m['message'] ?? '').toString();
    } catch (_) {}
    final lower = '$code $text'.toLowerCase();
    if (reply.status == 429 || lower.contains('rate_limit') || lower.contains('rate limit')) {
      return 'এখন অনেকবার চাওয়া হয়েছে। কিছুক্ষণ পরে আবার চেষ্টা করুন।';
    }
    if (lower.contains('not_authorized') || lower.contains('not authorized')) {
      return 'এই email-এ এখনো link পাঠানো যায় না। Supabase-এ নিজের email server (SMTP) যুক্ত হলে সবাই পাবে।';
    }
    if (lower.contains('email_address_invalid') || lower.contains('is invalid')) {
      return 'এই email-এ link পাঠানো যায় না। ঠিকানাটা আবার দেখুন।';
    }
    if (lower.contains('signup_disabled') || lower.contains('signups not allowed')) return 'নতুন account খোলা এখন বন্ধ।';
    return 'Sign in হয়নি (${reply.status}${text.isEmpty ? '' : ': $text'})।';
  }

  String _dbError(CloudReply reply) {
    var message = '';
    try {
      message = ((reply.json as Map)['message'] as String?) ?? '';
    } catch (_) {}
    return switch (message) {
      'seat_limit_reached' => 'আর জায়গা নেই। Owner সহ সর্বোচ্চ ১০ জন যুক্ত করা যায়।',
      'forbidden' => _forbidden,
      'not_in_trash' => 'আগে Trash-এ সরান, তারপর মুছুন।',
      'invalid_role' => 'এই role দেওয়া যায় না।',
      'invitation_invalid' => 'Invite link আর কাজ করে না (বাতিল বা আগেই ব্যবহার হয়েছে)।',
      'invitation_expired' => 'Invite link-এর ৭ দিনের মেয়াদ শেষ। নতুন link চেয়ে নিন।',
      'invitation_email_mismatch' => 'Invite-টা অন্য email-এর জন্য। যে email-এ ডাকা হয়েছে সেটা দিয়ে sign in করুন।',
      'already_member' => 'আপনি আগে থেকেই এই workspace-এ আছেন।',
      'not_authenticated' => 'আগে sign in করুন।',
      _ => 'কাজটা হয়নি (${reply.status}${message.isEmpty ? '' : ': $message'})।',
    };
  }
}

String? _nonEmpty(String? s) => (s == null || s.isEmpty) ? null : s;
