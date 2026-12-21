import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartdocs/cloud/storage_providers.dart';
import 'package:smartdocs/domain/sdec_cipher.dart';

Uint8List hex(String h) {
  final clean = h.replaceAll(RegExp(r'\s+'), '');
  return Uint8List.fromList([
    for (var i = 0; i < clean.length; i += 2) int.parse(clean.substring(i, i + 2), radix: 16),
  ]);
}

String toHex(Uint8List bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  group('SDEC v1 pure-Dart AES-256-GCM + PBKDF2-HMAC-SHA256 cipher', () {
    test('matches official NIST SP 800-38D AES-256-GCM test vector (Test Case 16 with AAD)', () {
      final key = hex('feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308');
      final iv = hex('cafebabefacedbaddecaf888');
      final pt = hex(
        'd9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a72'
        '1c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b39',
      );
      final aad = hex('feedfacedeadbeeffeedfacedeadbeefabaddad2');
      final expectedCt =
          '522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa'
          '8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662';
      final expectedTag = '76fc6ece0f4e1768cddf8853bb2d551b';

      final sealed = aes256GcmEncrypt(key: key, iv: iv, plaintext: pt, aad: aad);
      expect(toHex(sealed), '$expectedCt$expectedTag');
      final decrypted = aes256GcmDecrypt(key: key, iv: iv, ciphertextWithTag: sealed, aad: aad);
      expect(decrypted, pt);
    });

    test('matches PBKDF2-HMAC-SHA256 RFC 6070 / OpenSSL standard vector', () {
      // PBKDF2-HMAC-SHA256("password", "salt", 1, 32)
      final dk1 = pbkdf2HmacSha256('password', Uint8List.fromList(utf8.encode('salt')), 1);
      expect(toHex(dk1), '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b');
      // PBKDF2-HMAC-SHA256("password", "salt", 2, 32)
      final dk2 = pbkdf2HmacSha256('password', Uint8List.fromList(utf8.encode('salt')), 2);
      expect(toHex(dk2), 'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43');
    });

    test('sdecEncrypt / sdecDecrypt roundtrip, rejects wrong passphrase and AAD/ciphertext tampering', () {
      final plain = Uint8List.fromList(utf8.encode('SmartDocs cross-platform AES-256-GCM test'));
      final envelope = sdecEncrypt(plain, 'StrongPass#2026', iterations: 10000);
      expect(envelope.sublist(0, 4), sdecMagic);
      expect(envelope[4], 1);
      expect(sdecDecrypt(envelope, 'StrongPass#2026'), plain);

      expect(() => sdecDecrypt(envelope, 'WrongPass#9999'), throwsFormatException);

      final badCt = Uint8List.fromList(envelope)..[envelope.length - 20] ^= 1;
      expect(() => sdecDecrypt(badCt, 'StrongPass#2026'), throwsFormatException);

      final badAad = Uint8List.fromList(envelope)..[12] ^= 1;
      expect(() => sdecDecrypt(badAad, 'StrongPass#2026'), throwsFormatException);
    });

    test('produces exact byte-identical SDEC v1 envelope matching OpenSSL and Chrome Web Crypto', () {
      const expectedB64 =
          'U0RFQwEAACcQAAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaG8wk2sI+5e1dV3/eawSihqg+8d2mjuvp6zKVW+pnhJN3htr3NY6+fIOgQyZpapeCGN2VC38=';
      final salt = Uint8List.fromList([for (var i = 0; i < 16; i++) i]);
      final iv = Uint8List.fromList([for (var i = 16; i < 28; i++) i]);
      final plain = Uint8List.fromList(utf8.encode('RAR SmartDocs Native->Web SDEC v1 OK'));
      final env = sdecEncrypt(plain, 'NativeToWeb#2026', iterations: 10000, saltOverride: salt, ivOverride: iv);
      expect(base64Encode(env), expectedB64);
      expect(utf8.decode(sdecDecrypt(base64Decode(expectedB64), 'NativeToWeb#2026')), 'RAR SmartDocs Native->Web SDEC v1 OK');
    });
  });

  group('WebDAV / Nextcloud and Dropbox storage adapters', () {
    test('validateWebDavUrl enforces HTTPS and rejects embedded credentials and metadata hosts', () {
      expect(
        validateWebDavUrl('https://cloud.example.test/remote.php/dav/files/alice').toString(),
        'https://cloud.example.test/remote.php/dav/files/alice/',
      );
      expect(() => validateWebDavUrl('http://cloud.example.test/dav'), throwsFormatException);
      expect(() => validateWebDavUrl('https://alice:secret@cloud.example.test/dav'), throwsFormatException);
      expect(() => validateWebDavUrl('https://169.254.169.254/latest'), throwsFormatException);
      expect(validateWebDavUrl('http://127.0.0.1:8080/dav', allowLocalhost: true).host, '127.0.0.1');
    });

    test('WebDavClient creates nested folders with MKCOL, uploads via PUT, and verifies SHA-256 readback', () async {
      final methods = <String>[];
      final stored = <String, Uint8List>{};
      final mock = MockClient((req) async {
        methods.add('${req.method} ${req.url.path}');
        expect(req.headers['Authorization'], startsWith('Basic '));
        if (req.method == 'OPTIONS') return http.Response('', 200);
        if (req.method == 'MKCOL') return http.Response('', 201);
        if (req.method == 'PUT') {
          stored[req.url.path] = Uint8List.fromList(req.bodyBytes);
          return http.Response('', 201);
        }
        if (req.method == 'GET') {
          final b = stored[req.url.path];
          return b == null ? http.Response('', 404) : http.Response.bytes(b, 200);
        }
        return http.Response('', 405);
      });
      final client = WebDavClient(httpClient: mock);
      final session = WebDavSession(
        baseUrl: validateWebDavUrl('https://nas.example.test/dav/'),
        username: 'office',
        password: 'app-password',
      );
      await client.verify(session);
      final data = Uint8List.fromList(utf8.encode('trade-license-bytes'));
      final res = await client.upload(
        session: session,
        folders: ['RAR SmartDocs', 'My Co', 'Trade License', '2026'],
        name: 'My_Co_Trade_License_2026.pdf',
        mime: 'application/pdf',
        bytes: data,
      );
      expect(res.sha256, sha256.convert(data).toString());
      expect(methods.where((m) => m.startsWith('MKCOL ')), hasLength(4));
      expect(methods.any((m) => m.startsWith('PUT /dav/RAR%20SmartDocs/')), isTrue);
      expect(methods.any((m) => m.startsWith('GET /dav/RAR%20SmartDocs/')), isTrue);
    });

    test('DropboxClient computes standard content_hash, escapes Unicode headers, and verifies upload', () async {
      final data = Uint8List.fromList(utf8.encode('dropbox-sample-pdf'));
      final expectedHash = dropboxContentHash(data);
      // For <= 4 MiB, content_hash == sha256(sha256(data))
      expect(expectedHash, sha256.convert(sha256.convert(data).bytes).toString());

      String? capturedArg;
      final mock = MockClient((req) async {
        expect(req.headers['Authorization'], 'Bearer test-dbx-token');
        if (req.url.path.endsWith('/get_current_account')) {
          return http.Response(jsonEncode({'email': 'owner@example.test'}), 200);
        }
        capturedArg = req.headers['Dropbox-API-Arg'];
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'id': 'id:dbx1',
            'content_hash': expectedHash,
            'path_display': '/RAR SmartDocs/নাবিয়াদ/TIN/TIN.pdf',
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final dbx = DropboxClient(httpClient: mock);
      expect(await dbx.verifyToken('test-dbx-token'), 'owner@example.test');
      final up = await dbx.upload(
        token: 'test-dbx-token',
        folders: ['RAR SmartDocs', 'নাবিয়াদ', 'TIN'],
        name: 'TIN.pdf',
        bytes: data,
      );
      expect(up.contentHash, expectedHash);
      expect(capturedArg, contains(r'\u09a8')); // Bengali properly ASCII-escaped for HTTP header
    });
  });
}
