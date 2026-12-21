/// Pure-Dart FIPS-197 AES-256 + NIST SP 800-38D GCM + RFC 2898 PBKDF2-HMAC-SHA256
/// implementing the exact SDEC v1 backup envelope used by Web Crypto in smartdocs_bridge.js.
///
/// Envelope layout (37-byte AAD-authenticated header):
///   [0..3]   Magic: "SDEC" (0x53 0x44 0x45 0x43)
///   [4]      Version: 1
///   [5..8]   PBKDF2 iterations (uint32 big-endian, default 310000)
///   [9..24]  16-byte random salt
///   [25..36] 12-byte random IV (96-bit nonce)
///   [37..N]  AES-256-GCM ciphertext || 16-byte authentication tag
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

const List<int> sdecMagic = [0x53, 0x44, 0x45, 0x43];
const int sdecHeaderLength = 37;
const int sdecDefaultIterations = 310000;

/// Derives a 256-bit (32-byte) key using RFC 2898 PBKDF2-HMAC-SHA256.
Uint8List pbkdf2HmacSha256(String passphrase, Uint8List salt, int iterations, {int keyLength = 32}) {
  if (iterations < 1) throw ArgumentError('iterations must be >= 1');
  final passwordBytes = utf8.encode(passphrase);
  final hmac = Hmac(sha256, passwordBytes);
  final blocks = (keyLength + 31) ~/ 32;
  final out = Uint8List(blocks * 32);
  final blockInput = Uint8List(salt.length + 4)..setAll(0, salt);

  for (var block = 1; block <= blocks; block++) {
    blockInput[salt.length] = (block >> 24) & 0xff;
    blockInput[salt.length + 1] = (block >> 16) & 0xff;
    blockInput[salt.length + 2] = (block >> 8) & 0xff;
    blockInput[salt.length + 3] = block & 0xff;
    var u = Uint8List.fromList(hmac.convert(blockInput).bytes);
    final t = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = Uint8List.fromList(hmac.convert(u).bytes);
      for (var j = 0; j < 32; j++) {
        t[j] ^= u[j];
      }
    }
    out.setAll((block - 1) * 32, t);
  }
  return Uint8List.sublistView(out, 0, keyLength);
}

/// Encrypts [plaintext] into an SDEC v1 envelope interoperable with Web Crypto AES-256-GCM.
Uint8List sdecEncrypt(
  Uint8List plaintext,
  String passphrase, {
  int iterations = sdecDefaultIterations,
  Uint8List? saltOverride,
  Uint8List? ivOverride,
}) {
  if (passphrase.length < 8) {
    throw ArgumentError('Passphrase must be at least 8 characters');
  }
  final rng = Random.secure();
  final salt = saltOverride ?? Uint8List.fromList([for (var i = 0; i < 16; i++) rng.nextInt(256)]);
  final iv = ivOverride ?? Uint8List.fromList([for (var i = 0; i < 12; i++) rng.nextInt(256)]);
  if (salt.length != 16 || iv.length != 12) {
    throw ArgumentError('Salt must be 16 bytes and IV must be 12 bytes');
  }
  final header = Uint8List(sdecHeaderLength)
    ..setAll(0, sdecMagic)
    ..[4] = 1;
  ByteData.sublistView(header).setUint32(5, iterations, Endian.big);
  header.setAll(9, salt);
  header.setAll(25, iv);

  final key = pbkdf2HmacSha256(passphrase, salt, iterations);
  final sealed = aes256GcmEncrypt(key: key, iv: iv, plaintext: plaintext, aad: header);
  return Uint8List(sdecHeaderLength + sealed.length)
    ..setAll(0, header)
    ..setAll(sdecHeaderLength, sealed);
}

/// Decrypts and authenticates an SDEC v1 envelope produced by either Web Crypto or [sdecEncrypt].
Uint8List sdecDecrypt(Uint8List envelope, String passphrase) {
  if (envelope.length <= sdecHeaderLength + 16) {
    throw const FormatException('Invalid encrypted backup');
  }
  for (var i = 0; i < 4; i++) {
    if (envelope[i] != sdecMagic[i]) throw const FormatException('Not an encrypted backup');
  }
  if (envelope[4] != 1) throw const FormatException('Unsupported encryption version');
  final header = Uint8List.sublistView(envelope, 0, sdecHeaderLength);
  final iterations = ByteData.sublistView(header).getUint32(5, Endian.big);
  if (iterations < 10000 || iterations > 2000000) {
    throw const FormatException('Invalid key derivation iterations');
  }
  final salt = Uint8List.sublistView(header, 9, 25);
  final iv = Uint8List.sublistView(header, 25, 37);
  final sealed = Uint8List.sublistView(envelope, sdecHeaderLength);
  final key = pbkdf2HmacSha256(passphrase, salt, iterations);
  return aes256GcmDecrypt(key: key, iv: iv, ciphertextWithTag: sealed, aad: header);
}

/// Raw NIST SP 800-38D AES-256-GCM encryption returning `ciphertext || 16-byte tag`.
Uint8List aes256GcmEncrypt({
  required Uint8List key,
  required Uint8List iv,
  required Uint8List plaintext,
  Uint8List? aad,
}) {
  if (key.length != 32) throw ArgumentError('AES-256 requires a 32-byte key');
  if (iv.length != 12) throw ArgumentError('GCM requires a 12-byte IV');
  final aes = _Aes256(key);
  final h = aes.encryptBlock(Uint8List(16));
  final j0 = Uint8List(16)
    ..setAll(0, iv)
    ..[15] = 1;
  final s0 = aes.encryptBlock(j0);
  final ciphertext = _gctr(aes, _inc32(j0), plaintext);
  final tag = _computeTag(h, s0, aad ?? Uint8List(0), ciphertext);
  return Uint8List(ciphertext.length + 16)
    ..setAll(0, ciphertext)
    ..setAll(ciphertext.length, tag);
}

/// Raw NIST SP 800-38D AES-256-GCM decryption; throws [FormatException] on tag mismatch.
Uint8List aes256GcmDecrypt({
  required Uint8List key,
  required Uint8List iv,
  required Uint8List ciphertextWithTag,
  Uint8List? aad,
}) {
  if (key.length != 32) throw ArgumentError('AES-256 requires a 32-byte key');
  if (iv.length != 12) throw ArgumentError('GCM requires a 12-byte IV');
  if (ciphertextWithTag.length < 16) throw const FormatException('Truncated ciphertext');
  final aes = _Aes256(key);
  final h = aes.encryptBlock(Uint8List(16));
  final j0 = Uint8List(16)
    ..setAll(0, iv)
    ..[15] = 1;
  final s0 = aes.encryptBlock(j0);
  final ctLen = ciphertextWithTag.length - 16;
  final ciphertext = Uint8List.sublistView(ciphertextWithTag, 0, ctLen);
  final gotTag = Uint8List.sublistView(ciphertextWithTag, ctLen);
  final expectedTag = _computeTag(h, s0, aad ?? Uint8List(0), ciphertext);
  var diff = 0;
  for (var i = 0; i < 16; i++) {
    diff |= gotTag[i] ^ expectedTag[i];
  }
  if (diff != 0) throw const FormatException('Authentication tag mismatch');
  return _gctr(aes, _inc32(j0), ciphertext);
}

Uint8List _inc32(Uint8List block) {
  final next = Uint8List.fromList(block);
  final ctr = (ByteData.sublistView(next).getUint32(12, Endian.big) + 1) & 0xffffffff;
  ByteData.sublistView(next).setUint32(12, ctr, Endian.big);
  return next;
}

Uint8List _gctr(_Aes256 aes, Uint8List icb, Uint8List input) {
  if (input.isEmpty) return Uint8List(0);
  final out = Uint8List(input.length);
  var cb = Uint8List.fromList(icb);
  var offset = 0;
  while (offset < input.length) {
    final ks = aes.encryptBlock(cb);
    final n = (input.length - offset) < 16 ? (input.length - offset) : 16;
    for (var i = 0; i < n; i++) {
      out[offset + i] = input[offset + i] ^ ks[i];
    }
    offset += n;
    if (offset < input.length) cb = _inc32(cb);
  }
  return out;
}

Uint8List _computeTag(Uint8List h, Uint8List s0, Uint8List aad, Uint8List ciphertext) {
  final y = Uint8List(16);
  void feed(Uint8List data) {
    for (var i = 0; i < data.length; i += 16) {
      final n = (data.length - i) < 16 ? (data.length - i) : 16;
      for (var j = 0; j < n; j++) {
        y[j] ^= data[i + j];
      }
      _gfMul(y, h);
    }
  }

  feed(aad);
  feed(ciphertext);
  final lenBlock = Uint8List(16);
  final bd = ByteData.sublistView(lenBlock);
  final aadBits = aad.length * 8;
  final ctBits = ciphertext.length * 8;
  bd.setUint32(0, aadBits ~/ 0x100000000, Endian.big);
  bd.setUint32(4, aadBits & 0xffffffff, Endian.big);
  bd.setUint32(8, ctBits ~/ 0x100000000, Endian.big);
  bd.setUint32(12, ctBits & 0xffffffff, Endian.big);
  for (var j = 0; j < 16; j++) {
    y[j] ^= lenBlock[j];
  }
  _gfMul(y, h);
  for (var j = 0; j < 16; j++) {
    y[j] ^= s0[j];
  }
  return y;
}

/// Multiplication in GF(2^128) modulo x^128 + x^7 + x^2 + x + 1 (NIST SP 800-38D §6.3).
void _gfMul(Uint8List x, Uint8List h) {
  final z = Uint8List(16);
  final v = Uint8List.fromList(h);
  for (var byteIdx = 0; byteIdx < 16; byteIdx++) {
    final xb = x[byteIdx];
    for (var bit = 7; bit >= 0; bit--) {
      if (((xb >> bit) & 1) != 0) {
        for (var i = 0; i < 16; i++) {
          z[i] ^= v[i];
        }
      }
      final lsb = v[15] & 1;
      for (var i = 15; i > 0; i--) {
        v[i] = ((v[i] >> 1) | ((v[i - 1] & 1) << 7)) & 0xff;
      }
      v[0] = (v[0] >> 1) & 0xff;
      if (lsb != 0) v[0] ^= 0xe1;
    }
  }
  x.setAll(0, z);
}

/// FIPS-197 AES-256 block cipher (forward encryption only — sufficient for GCM).
class _Aes256 {
  _Aes256(Uint8List key) : _rk = _expandKey(key);

  final Uint8List _rk; // 15 * 16 = 240 bytes

  static const _sbox = <int>[
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
  ];

  static const _rcon = <int>[0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40];

  static Uint8List _expandKey(Uint8List key) {
    final rk = Uint8List(240)..setAll(0, key);
    var rconIdx = 1;
    for (var i = 32; i < 240; i += 4) {
      var t0 = rk[i - 4];
      var t1 = rk[i - 3];
      var t2 = rk[i - 2];
      var t3 = rk[i - 1];
      if (i % 32 == 0) {
        final tmp = t0;
        t0 = _sbox[t1] ^ _rcon[rconIdx++];
        t1 = _sbox[t2];
        t2 = _sbox[t3];
        t3 = _sbox[tmp];
      } else if (i % 32 == 16) {
        t0 = _sbox[t0];
        t1 = _sbox[t1];
        t2 = _sbox[t2];
        t3 = _sbox[t3];
      }
      rk[i] = rk[i - 32] ^ t0;
      rk[i + 1] = rk[i - 31] ^ t1;
      rk[i + 2] = rk[i - 30] ^ t2;
      rk[i + 3] = rk[i - 29] ^ t3;
    }
    return rk;
  }

  static int _xtime(int a) => ((a << 1) ^ (((a >> 7) & 1) * 0x1b)) & 0xff;

  Uint8List encryptBlock(Uint8List input) {
    final s = Uint8List.fromList(input);
    for (var i = 0; i < 16; i++) {
      s[i] ^= _rk[i];
    }
    for (var round = 1; round <= 14; round++) {
      // SubBytes
      for (var i = 0; i < 16; i++) {
        s[i] = _sbox[s[i]];
      }
      // ShiftRows
      var tmp = s[1];
      s[1] = s[5];
      s[5] = s[9];
      s[9] = s[13];
      s[13] = tmp;

      tmp = s[2];
      s[2] = s[10];
      s[10] = tmp;
      tmp = s[6];
      s[6] = s[14];
      s[14] = tmp;

      tmp = s[15];
      s[15] = s[11];
      s[11] = s[7];
      s[7] = s[3];
      s[3] = tmp;

      // MixColumns (omitted on final round 14)
      if (round < 14) {
        for (var c = 0; c < 16; c += 4) {
          final a0 = s[c];
          final a1 = s[c + 1];
          final a2 = s[c + 2];
          final a3 = s[c + 3];
          final t = a0 ^ a1 ^ a2 ^ a3;
          s[c] ^= t ^ _xtime(a0 ^ a1);
          s[c + 1] ^= t ^ _xtime(a1 ^ a2);
          s[c + 2] ^= t ^ _xtime(a2 ^ a3);
          s[c + 3] ^= t ^ _xtime(a3 ^ a0);
        }
      }

      // AddRoundKey
      final off = round * 16;
      for (var i = 0; i < 16; i++) {
        s[i] ^= _rk[off + i];
      }
    }
    return s;
  }
}
