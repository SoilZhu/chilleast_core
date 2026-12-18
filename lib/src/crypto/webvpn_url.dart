import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/api.dart' as pc;
import 'package:pointycastle/block/aes.dart' as pc;
import 'package:pointycastle/block/modes/cfb.dart' as pc;

/// Controls how `*.hunau.edu.cn` campus requests are routed.
enum CampusProxyMode {
  /// Try direct connection first; automatically switch to WebVPN when
  /// internal campus hosts are unreachable from outside the campus network.
  auto('auto'),

  /// Always connect directly without WebVPN.
  direct('direct'),

  /// Always proxy `*.hunau.edu.cn` (excluding `sso` and `webvpn`) via WebVPN.
  webvpn('webvpn');

  const CampusProxyMode(this.storageValue);

  final String storageValue;

  static CampusProxyMode fromStorage(String? value) {
    for (final mode in values) {
      if (mode.storageValue == value) {
        return mode;
      }
    }
    return CampusProxyMode.auto;
  }
}

/// Bidirectional URL encoder/decoder for HUNAU's wengine-vpn (`webvpn.hunau.edu.cn`).
///
/// Uses AES-128-CFB with the campus WebVPN key/IV (`wwwvpnisthebest!`) to
/// rewrite `http(s)://<host>[:port]/<path>` into
/// `https://webvpn.hunau.edu.cn/<scheme>[-port]/<ivHex><cipherHex>/<path>`
/// and deterministically decode WebVPN URLs back to their logical origin.
class WebVpnUrlCodec {
  WebVpnUrlCodec({
    this.vpnHost = defaultVpnHost,
    String keyAndIv = defaultKeyAndIv,
    Set<String>? excludedHosts,
  })  : _keyBytes = Uint8List.fromList(utf8.encode(keyAndIv)),
        _ivBytes = Uint8List.fromList(utf8.encode(keyAndIv)),
        _ivHex = _bytesToHex(Uint8List.fromList(utf8.encode(keyAndIv))),
        excludedHosts = (excludedHosts ?? defaultExcludedHosts)
            .map((h) => h.toLowerCase())
            .toSet();

  static const String defaultVpnHost = 'webvpn.hunau.edu.cn';
  static const String defaultKeyAndIv = 'wwwvpnisthebest!';
  static const Set<String> defaultExcludedHosts = <String>{
    'sso.hunau.edu.cn',
    'webvpn.hunau.edu.cn',
  };

  static final RegExp _encodedPathPattern = RegExp(
    r'^/(https?)(?:-(\d+))?/([0-9a-fA-F]{32,})(/.*)?$',
  );

  final String vpnHost;
  final Uint8List _keyBytes;
  final Uint8List _ivBytes;
  final String _ivHex;
  final Set<String> excludedHosts;

  /// Returns `true` if [uri] targets `*.hunau.edu.cn` (or `hunau.edu.cn`)
  /// and is not in [excludedHosts] (such as `sso.hunau.edu.cn`).
  bool shouldProxy(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    if (host.isEmpty) return false;
    if (excludedHosts.contains(host)) return false;
    return host == 'hunau.edu.cn' || host.endsWith('.hunau.edu.cn');
  }

  /// Returns `true` if [uri] is a WebVPN-rewritten URL on [vpnHost].
  bool isWebVpnUri(Uri uri) {
    if (uri.host.toLowerCase() != vpnHost.toLowerCase()) return false;
    return _encodedPathPattern.hasMatch(uri.path);
  }

  /// Returns `true` if [uri] points to the WebVPN login entrypoint.
  bool isWebVpnLoginUri(Uri uri) {
    if (uri.host.toLowerCase() != vpnHost.toLowerCase()) return false;
    final path = uri.path.toLowerCase();
    return path == '/login' || path.startsWith('/login/');
  }

  /// Encodes [uri] into a `https://<vpnHost>/...` URL if [shouldProxy] is true.
  Uri encode(Uri uri) {
    if (!shouldProxy(uri)) return uri;

    final scheme = uri.scheme.toLowerCase();
    final host = uri.host;
    final encryptedHost = encryptHost(host);

    final prefix = uri.hasPort && !_isDefaultPort(scheme, uri.port)
        ? '/$scheme-${uri.port}'
        : '/$scheme';
    final rawPath = uri.path;
    final encodedPath = '$prefix/$encryptedHost$rawPath';

    return Uri(
      scheme: 'https',
      host: vpnHost,
      path: encodedPath,
      query: uri.hasQuery ? uri.query : null,
      fragment: uri.hasFragment ? uri.fragment : null,
    );
  }

  /// Decodes a WebVPN-encoded [uri] back to its original `http(s)://<host>/...`
  /// URL. Returns [uri] unchanged if it is not a WebVPN-encoded URL.
  Uri decode(Uri uri) {
    if (uri.host.toLowerCase() != vpnHost.toLowerCase()) return uri;
    final match = _encodedPathPattern.firstMatch(uri.path);
    if (match == null) return uri;

    final scheme = match.group(1)!;
    final portText = match.group(2);
    final hexPayload = match.group(3)!;
    final restPath = match.group(4) ?? '';

    final decodedHost = decryptHost(hexPayload);
    if (decodedHost == null || decodedHost.isEmpty) return uri;

    final port = portText != null ? int.tryParse(portText) : null;
    return Uri(
      scheme: scheme,
      host: decodedHost,
      port: port,
      path: restPath,
      query: uri.hasQuery ? uri.query : null,
      fragment: uri.hasFragment ? uri.fragment : null,
    );
  }

  /// Encrypts [host] using AES-128-CFB-128 and returns `hex(iv) + hex(cipher)`.
  String encryptHost(String host) {
    final hostBytes = utf8.encode(host);
    final paddedLength = hostBytes.length % 16 == 0
        ? hostBytes.length
        : hostBytes.length + (16 - (hostBytes.length % 16));
    final plainBytes = Uint8List(paddedLength);
    plainBytes.setRange(0, hostBytes.length, hostBytes);
    // Match wengine-vpn padding with ASCII '0' (0x30).
    for (var i = hostBytes.length; i < paddedLength; i++) {
      plainBytes[i] = 0x30;
    }

    final cipher = pc.CFBBlockCipher(pc.AESEngine(), 16)
      ..init(true, pc.ParametersWithIV(pc.KeyParameter(_keyBytes), _ivBytes));

    final encrypted = Uint8List(paddedLength);
    var offset = 0;
    while (offset < paddedLength) {
      offset += cipher.processBlock(plainBytes, offset, encrypted, offset);
    }

    final cipherHex = _bytesToHex(encrypted).substring(0, hostBytes.length * 2);
    return '$_ivHex$cipherHex';
  }

  /// Decrypts a `<32-hex-iv><cipher-hex>` host token back to the original host.
  String? decryptHost(String hexPayload) {
    if (hexPayload.length <= 32 || hexPayload.length.isOdd) return null;
    final ivBytes = _hexToBytes(hexPayload.substring(0, 32));
    final cipherBytes = _hexToBytes(hexPayload.substring(32));
    if (ivBytes == null || cipherBytes == null || cipherBytes.isEmpty) {
      return null;
    }

    final paddedLength = cipherBytes.length % 16 == 0
        ? cipherBytes.length
        : cipherBytes.length + (16 - (cipherBytes.length % 16));
    final paddedCipher = Uint8List(paddedLength);
    paddedCipher.setRange(0, cipherBytes.length, cipherBytes);

    final cipher = pc.CFBBlockCipher(pc.AESEngine(), 16)
      ..init(false, pc.ParametersWithIV(pc.KeyParameter(_keyBytes), ivBytes));

    final decrypted = Uint8List(paddedLength);
    var offset = 0;
    while (offset < paddedLength) {
      offset += cipher.processBlock(paddedCipher, offset, decrypted, offset);
    }

    try {
      return utf8.decode(decrypted.sublist(0, cipherBytes.length));
    } catch (_) {
      return null;
    }
  }

  static bool _isDefaultPort(String scheme, int port) =>
      (scheme == 'http' && port == 80) || (scheme == 'https' && port == 443);

  static String _bytesToHex(Uint8List bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static Uint8List? _hexToBytes(String hex) {
    if (hex.length.isOdd) return null;
    final result = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < result.length; i++) {
      final byte = int.tryParse(hex.substring(i * 2, i * 2 + 2), radix: 16);
      if (byte == null) return null;
      result[i] = byte;
    }
    return result;
  }
}
