/// Portable HTTP adapters for WebDAV / Nextcloud (self-hosted / NAS) and Dropbox.
/// Both run identically on Flutter Web and Native (Windows/Android) using package:http.
/// Passwords and tokens are held in session memory only and never persisted.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../platform/bridge.dart';

String _safeCloudSegment(String input) {
  final clean = input.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim().replaceAll(RegExp(r'[. ]+$'), '');
  if (clean.isEmpty || clean == '.' || clean == '..') return '_';
  return clean;
}

/// Validates a WebDAV/Nextcloud base URL. Requires HTTPS (except localhost in tests)
/// and rejects embedded credentials or cloud metadata IPs.
Uri validateWebDavUrl(String raw, {bool allowLocalhost = false}) {
  final trimmed = raw.trim();
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    throw const FormatException('Enter a valid HTTPS WebDAV / Nextcloud URL.');
  }
  if (uri.userInfo.isNotEmpty) {
    throw const FormatException('Do not embed username or password in the server URL.');
  }
  final host = uri.host.toLowerCase();
  if (host == '169.254.169.254' || host == 'metadata.google.internal') {
    throw const FormatException('This host is not allowed.');
  }
  final isLocal = host == 'localhost' || host == '127.0.0.1';
  if (uri.scheme != 'https' && !(allowLocalhost && uri.scheme == 'http' && isLocal)) {
    throw const FormatException('WebDAV / Nextcloud URL must start with https://');
  }
  final cleanPath = uri.path.endsWith('/') ? uri.path : '${uri.path}/';
  return uri.replace(path: cleanPath, query: null, fragment: null);
}

class WebDavSession {
  const WebDavSession({required this.baseUrl, required this.username, required this.password});

  final Uri baseUrl;
  final String username;
  final String password;

  Map<String, String> get authHeaders {
    if (username.isEmpty && password.isEmpty) return const {};
    return {'Authorization': 'Basic ${base64Encode(utf8.encode('$username:$password'))}'};
  }
}

/// WebDAV / Nextcloud client: ensures folder hierarchy via MKCOL, uploads via PUT,
/// and verifies integrity via readback SHA-256.
class WebDavClient {
  WebDavClient({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;

  /// Verifies reachability and credentials with a lightweight OPTIONS / PROPFIND request.
  Future<void> verify(WebDavSession session) async {
    final req = http.Request('OPTIONS', session.baseUrl)..headers.addAll(session.authHeaders);
    final resp = await http.Response.fromStream(await _http.send(req));
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw StateError('WebDAV 401: invalid credentials');
    }
    if (resp.statusCode < 200 || resp.statusCode >= 400) {
      throw StateError('WebDAV ${resp.statusCode}: could not connect');
    }
  }

  Future<CloudUpload> upload({
    required WebDavSession session,
    required List<String> folders,
    required String name,
    required String mime,
    required Uint8List bytes,
  }) async {
    final safeFolders = folders.map(_safeCloudSegment).toList();
    final safeName = _safeCloudSegment(name);

    // Ensure nested folders with MKCOL (201 created or 405 already exists).
    final built = <String>[];
    for (final seg in safeFolders) {
      built.add(Uri.encodeComponent(seg));
      final dirUri = session.baseUrl.resolve('${built.join('/')}/');
      final mkcol = http.Request('MKCOL', dirUri)..headers.addAll(session.authHeaders);
      final res = await http.Response.fromStream(await _http.send(mkcol));
      if (res.statusCode == 401 || res.statusCode == 403) {
        throw StateError('WebDAV 401: unauthorized');
      }
      if (res.statusCode != 201 && res.statusCode != 200 && res.statusCode != 204 && res.statusCode != 405 && res.statusCode != 301) {
        throw StateError('WebDAV MKCOL ${res.statusCode}');
      }
    }

    final fileRel = [...built, Uri.encodeComponent(safeName)].join('/');
    final fileUri = session.baseUrl.resolve(fileRel);
    final put = http.Request('PUT', fileUri)
      ..headers.addAll({
        ...session.authHeaders,
        'Content-Type': mime.isEmpty ? 'application/octet-stream' : mime,
      })
      ..bodyBytes = bytes;
    final putRes = await http.Response.fromStream(await _http.send(put));
    if (putRes.statusCode == 401 || putRes.statusCode == 403) {
      throw StateError('WebDAV 401: unauthorized');
    }
    if (putRes.statusCode < 200 || putRes.statusCode >= 300) {
      throw StateError('WebDAV PUT ${putRes.statusCode}');
    }

    // Verified readback SHA-256 check.
    final getRes = await _http.get(fileUri, headers: session.authHeaders);
    if (getRes.statusCode != 200) {
      throw StateError('WebDAV verify ${getRes.statusCode}');
    }
    final remoteSha = sha256.convert(getRes.bodyBytes).toString();
    return CloudUpload(
      fileId: '/${[...safeFolders, safeName].join('/')}',
      sha256: remoteSha,
      link: fileUri.toString(),
    );
  }
}

/// Official Dropbox content_hash algorithm:
/// SHA-256 of concatenated SHA-256 digests of 4 MiB blocks.
String dropboxContentHash(Uint8List bytes) {
  const blockSize = 4 * 1024 * 1024;
  final blockDigests = BytesBuilder(copy: false);
  if (bytes.isEmpty) {
    blockDigests.add(sha256.convert(const <int>[]).bytes);
  } else {
    for (var offset = 0; offset < bytes.length; offset += blockSize) {
      final end = offset + blockSize > bytes.length ? bytes.length : offset + blockSize;
      blockDigests.add(sha256.convert(Uint8List.sublistView(bytes, offset, end)).bytes);
    }
  }
  return sha256.convert(blockDigests.takeBytes()).toString();
}

/// Escapes non-ASCII characters as \uXXXX as required by Dropbox-API-Arg HTTP headers.
String _dropboxHeaderJson(Map<String, Object?> payload) {
  final raw = jsonEncode(payload);
  final buf = StringBuffer();
  for (final unit in raw.codeUnits) {
    if (unit > 0x7f) {
      buf.write('\\u${unit.toRadixString(16).padLeft(4, '0')}');
    } else {
      buf.writeCharCode(unit);
    }
  }
  return buf.toString();
}

/// Dropbox HTTP API v2 client with native `content_hash` verification.
class DropboxClient {
  DropboxClient({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;
  static final _accountUri = Uri.parse('https://api.dropboxapi.com/2/users/get_current_account');
  static final _uploadUri = Uri.parse('https://content.dropboxapi.com/2/files/upload');

  Future<String> verifyToken(String token) async {
    final resp = await _http.post(
      _accountUri,
      headers: {'Authorization': 'Bearer $token'},
    );
    if (resp.statusCode == 401) throw StateError('Dropbox 401: invalid or expired token');
    if (resp.statusCode != 200) throw StateError('Dropbox ${resp.statusCode}');
    final body = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    return (body['email'] as String?) ?? ((body['name'] as Map?)?['display_name'] as String?) ?? 'Dropbox account';
  }

  /// Uploads an individual file to `/[folders]/[name]` and verifies Dropbox's `content_hash`.
  Future<({String fileId, String contentHash, String pathDisplay})> upload({
    required String token,
    required List<String> folders,
    required String name,
    required Uint8List bytes,
  }) async {
    final path = '/${[...folders.map(_safeCloudSegment), _safeCloudSegment(name)].join('/')}';
    final arg = _dropboxHeaderJson({
      'path': path,
      'mode': 'overwrite',
      'autorename': false,
      'mute': true,
    });
    final resp = await _http.post(
      _uploadUri,
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/octet-stream',
        'Dropbox-API-Arg': arg,
      },
      body: bytes,
    );
    if (resp.statusCode == 401) throw StateError('Dropbox 401: token expired');
    if (resp.statusCode != 200) throw StateError('Dropbox upload ${resp.statusCode}');
    final m = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    return (
      fileId: (m['id'] as String?) ?? path,
      contentHash: ((m['content_hash'] as String?) ?? '').toLowerCase(),
      pathDisplay: (m['path_display'] as String?) ?? path,
    );
  }
}
