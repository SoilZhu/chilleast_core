import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:encrypt/encrypt.dart' as enc;

/// Encryption helpers for the HUNAU teaching evaluation system
/// (`jxpj.hunau.edu.cn`, MyCOS v4.8.0).
class TeachingEvalCrypto {
  TeachingEvalCrypto._();

  static const String _defaultAesKey = 'nfZYwnW2ppQc3CXr';
  static const String _defaultPayloadSuffix = 'd^PrEK&c';

  /// Encrypts a JSON-serializable envelope map into the Base64 request body
  /// expected by `/apiservice/*`, `/questionnaire/*`, and `/service/apis.do`.
  ///
  /// Wire format: `Base64(AES-128-ECB-PKCS7(jsonEncode(payload) + "d^PrEK&c"))`.
  static String encryptRequestPayload(
    Map<String, dynamic> payload, {
    String key = _defaultAesKey,
    String suffix = _defaultPayloadSuffix,
  }) {
    final plaintext = '${jsonEncode(payload)}$suffix';
    return encryptRaw(plaintext, key: key);
  }

  /// Encrypts a raw UTF-8 string using AES-128-ECB with PKCS7 padding and
  /// returns Base64 text.
  static String encryptRaw(
    String plaintext, {
    String key = _defaultAesKey,
  }) {
    final aesKey = enc.Key.fromUtf8(key);
    final encrypter = enc.Encrypter(enc.AES(aesKey, mode: enc.AESMode.ecb));
    return encrypter.encrypt(plaintext).base64;
  }

  /// Decrypts a Base64 AES-128-ECB-PKCS7 string back to UTF-8.
  static String decryptRaw(
    String base64Ciphertext, {
    String key = _defaultAesKey,
  }) {
    final aesKey = enc.Key.fromUtf8(key);
    final encrypter = enc.Encrypter(enc.AES(aesKey, mode: enc.AESMode.ecb));
    return encrypter.decrypt64(base64Ciphertext);
  }

  /// Builds the `AuthKey` required by `Mycos.JP.Questionnaire.SaveAnswer`.
  ///
  /// Replicates the MyCOS frontend's `ohdave` / `RSAUtils` implementation:
  /// bytes are placed in reverse order, padded with `0x00` + non-zero random
  /// bytes + `0x02 0x00`, packed little-endian into 16-bit digits, raised via
  /// `modPow(e, n)`, and emitted as lowercase hex (space-separated if chunked).
  static String encryptAuthKey(
    String plaintext, {
    required String publicKeyHex,
    required String modulusHex,
    Random? random,
  }) {
    final e = BigInt.parse(publicKeyHex, radix: 16);
    final n = BigInt.parse(modulusHex, radix: 16);
    final rng = random ?? Random.secure();

    final highIndex = _highestNonZero16BitIndex(n);
    final digitSize = 2 * highIndex + 2;
    final chunkSize = digitSize - 11;
    if (chunkSize <= 0) {
      throw ArgumentError('RSA modulus is too small for AuthKey encryption.');
    }

    final bytes = utf8.encode(plaintext);
    final hexChunks = <String>[];

    for (var offset = 0; offset < bytes.length; offset += chunkSize) {
      final len = min(chunkSize, bytes.length - offset);
      final block = Uint8List(digitSize);

      // Reversed plaintext bytes at the start of the little-endian buffer.
      for (var i = 0; i < len; i++) {
        block[i] = bytes[offset + len - 1 - i];
      }
      block[len] = 0;

      final padLen = max(8, digitSize - 3 - len);
      for (var i = 0; i < padLen; i++) {
        block[len + 1 + i] = rng.nextInt(254) + 1;
      }
      block[digitSize - 2] = 2;
      block[digitSize - 1] = 0;

      final m = _fromLittleEndianBytes(block);
      final c = m.modPow(e, n);
      hexChunks.add(_toOhdaveHex(c, digitSize));
    }

    return hexChunks.join(' ');
  }

  /// Mirrors `L(m)` in `main.js`: index of the highest non-zero 16-bit limb.
  static int _highestNonZero16BitIndex(BigInt value) {
    if (value == BigInt.zero) return 0;
    final bitLen = value.bitLength;
    return (bitLen - 1) ~/ 16;
  }

  static BigInt _fromLittleEndianBytes(Uint8List bytes) {
    var result = BigInt.zero;
    for (var i = bytes.length - 1; i >= 0; i--) {
      result = (result << 8) | BigInt.from(bytes[i]);
    }
    return result;
  }

  static String _toOhdaveHex(BigInt value, int digitSize) {
    final targetHexLen = digitSize * 2;
    final raw = value.toRadixString(16);
    if (raw.length >= targetHexLen) return raw;
    return raw.padLeft(targetHexLen, '0');
  }
}
