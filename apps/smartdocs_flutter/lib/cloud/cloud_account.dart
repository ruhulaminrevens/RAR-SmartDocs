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

class CloudAccount extends ChangeNotifier {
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
  List<CloudMember> members = const [];
  List<CloudInvite> invites = const [];
  List<CloudEvent> events = const [];

  /// The link made by the last [invite], shown once to the person who made it.
  String? lastInviteLink;
  String? lastInviteEmail;

  bool get enabled => _config.enabled;
  bool get busy => _busy;
  String? get lastError => _lastError;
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
    final touched = invite != null || fragment.containsKey('access_token') || fragment.containsKey('error_description');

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

  void _clear() {
    _session = null;
    workspaces = const [];
    members = const [];
    invites = const [];
    events = const [];
    lastInviteLink = null;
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

  Future<String?> invite(String rawEmail, String role) async {
    final ws = workspace;
    if (ws == null) return null;
    final email = rawEmail.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) return 'ঠিকঠাক একটা email লিখুন।';
    return _guard(() async {
      final token = await _rest('POST', '/rest/v1/rpc/create_invitation',
          body: {'p_workspace_id': ws.id, 'p_email': email, 'p_role': role});
      lastInviteLink = Uri.parse(siteUrl).replace(queryParameters: {'invite': token as String}).toString();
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

  /// Opens WhatsApp with [text] ready to send; the person picks who gets it.
  void shareOnWhatsApp(String text) =>
      _bridge.openLink(Uri.https('wa.me', '/', {'text': text}).toString());

  void chooseWorkspace(String id) {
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
      return 'Workspace-এ যোগ দিয়েছেন।';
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
      'seat_limit_reached' => 'Workspace-এ আর জায়গা নেই (company-তে ১০ জন, personal-এ ৩ জন)।',
      'forbidden' => 'এই কাজের অনুমতি আপনার role-এ নেই।',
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
