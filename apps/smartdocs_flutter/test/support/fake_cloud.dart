import 'dart:convert';

import 'package:smartdocs/cloud/cloud_account.dart';

/// Answers Supabase calls from a table of "METHOD /path" handlers and keeps
/// every request so tests can check what was sent.
class FakeCloud implements CloudTransport {
  final handlers = <String, CloudReply Function(Uri uri, Map<String, String> headers, Object? body)>{};
  final calls = <String>[];
  final bodies = <String, Object?>{};
  final auth = <String, String?>{};

  void on(String key, Object? json, {int status = 200}) =>
      handlers[key] = (_, __, ___) => CloudReply(status, json == null ? '' : jsonEncode(json));

  @override
  Future<CloudReply> send(String method, Uri uri, Map<String, String> headers, String? body) async {
    final key = '$method ${uri.path}';
    calls.add(key);
    final parsed = body == null ? null : jsonDecode(body);
    bodies[key] = parsed;
    auth[key] = headers['Authorization'];
    final h = handlers[key];
    // Team-vault roles: none unless a test sets them.
    if (h == null && key == 'GET /rest/v1/workspace_members') return const CloudReply(200, '[]');
    if (h == null) return const CloudReply(404, '{"message":"not found"}');
    return h(uri, headers, parsed);
  }
}
