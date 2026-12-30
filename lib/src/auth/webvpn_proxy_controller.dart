import 'dart:async';

import '../contracts/host_ports.dart';
import '../crypto/webvpn_url.dart';
import 'campus_cookie_jar.dart';

/// Coordinates WebVPN proxying for `*.hunau.edu.cn` requests (excluding `sso`).
///
/// Supports three modes:
/// - [CampusProxyMode.auto]: direct by default; automatically activates
///   per-host WebVPN fallback (including subdomains, except the apex domain
///   `hunau.edu.cn` which only matches itself) when a direct campus request
///   fails due to connectivity.
/// - [CampusProxyMode.direct]: never proxies via WebVPN.
/// - [CampusProxyMode.webvpn]: always proxies matching `*.hunau.edu.cn` hosts.
class WebVpnProxyController {
  WebVpnProxyController({
    CampusProxyMode mode = CampusProxyMode.auto,
    WebVpnUrlCodec? codec,
    this.logger,
    this.onStateChanged,
  })  : _mode = mode,
        codec = codec ?? WebVpnUrlCodec();

  static const String ticketCookieName =
      'wengine_vpn_ticketwebvpn_hunau_edu_cn';
  static const String _apexHost = 'hunau.edu.cn';

  final WebVpnUrlCodec codec;
  final CampusLogger? logger;
  final void Function()? onStateChanged;

  CampusProxyMode _mode;
  final Set<String> _autoFallbackHosts = <String>{};
  Future<void>? _inFlightTicket;

  CampusProxyMode get mode => _mode;

  bool get isAutoFallbackActive => _autoFallbackHosts.isNotEmpty;

  /// Hosts that have triggered WebVPN auto-fallback in [CampusProxyMode.auto].
  Set<String> get autoFallbackHosts => Set.unmodifiable(_autoFallbackHosts);

  /// Whether WebVPN proxying is currently active for matching hosts.
  bool get isWebVpnActive {
    switch (_mode) {
      case CampusProxyMode.webvpn:
        return true;
      case CampusProxyMode.direct:
        return false;
      case CampusProxyMode.auto:
        return _autoFallbackHosts.isNotEmpty;
    }
  }

  /// Updates the proxy mode at runtime (e.g. from user settings).
  void setMode(CampusProxyMode nextMode) {
    if (_mode == nextMode) return;
    _mode = nextMode;
    if (nextMode != CampusProxyMode.auto) {
      _autoFallbackHosts.clear();
    }
    logger?.call(
      CampusLogLevel.info,
      'WebVPN proxy mode switched to ${nextMode.storageValue}',
    );
    onStateChanged?.call();
  }

  /// Returns `true` if [uri] should be routed through WebVPN right now.
  bool shouldProxy(Uri uri) {
    if (!codec.shouldProxy(uri)) return false;
    switch (_mode) {
      case CampusProxyMode.webvpn:
        return true;
      case CampusProxyMode.direct:
        return false;
      case CampusProxyMode.auto:
        return _matchesFallbackHost(uri.host);
    }
  }

  /// Returns `true` if a connectivity failure on [uri] can trigger auto fallback.
  bool canAutoFallback(Uri uri) =>
      _mode == CampusProxyMode.auto &&
      codec.shouldProxy(uri) &&
      !_matchesFallbackHost(uri.host);

  /// Activates WebVPN fallback for [uri]'s host in [CampusProxyMode.auto].
  ///
  /// Subdomains of the recorded host inherit the fallback, except for the
  /// apex domain `hunau.edu.cn`, which only matches itself.
  void activateAutoFallback(Uri uri) {
    if (_mode != CampusProxyMode.auto || !codec.shouldProxy(uri)) return;
    final host = _normalizeHost(uri.host);
    if (host.isEmpty || !_autoFallbackHosts.add(host)) return;
    logger?.call(
      CampusLogLevel.info,
      'WebVPN auto-fallback activated for $host after campus connectivity failure',
    );
    onStateChanged?.call();
  }

  /// Resets [CampusProxyMode.auto] back to direct-first (e.g. on Wi-Fi change).
  void resetAutoFallback() {
    if (_autoFallbackHosts.isEmpty) return;
    _autoFallbackHosts.clear();
    logger?.call(
      CampusLogLevel.debug,
      'WebVPN auto-fallback reset to direct-first',
    );
    onStateChanged?.call();
  }

  bool _matchesFallbackHost(String rawHost) {
    final host = _normalizeHost(rawHost);
    if (host.isEmpty) return false;
    for (final entry in _autoFallbackHosts) {
      if (host == entry) return true;
      if (entry != _apexHost && host.endsWith('.$entry')) return true;
    }
    return false;
  }

  static String _normalizeHost(String host) {
    var normalized = host.trim().toLowerCase();
    while (normalized.endsWith('.')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  /// Returns `true` if [jar] already holds a WebVPN ticket cookie.
  bool hasWebVpnTicket(CampusCookieJar jar) =>
      jar.hasCookie(codec.vpnHost, ticketCookieName);

  /// Rewrites a `Referer` or `Origin` header value to its WebVPN form when
  /// [uri] targets a proxied `*.hunau.edu.cn` host.
  String rewriteHeaderUrl(String value) {
    final parsed = Uri.tryParse(value);
    if (parsed == null || !codec.shouldProxy(parsed)) return value;
    return codec.encode(parsed).toString();
  }

  /// Unwraps a WebVPN-encoded URI back to its logical campus URI.
  Uri unwrapUri(Uri uri) => codec.isWebVpnUri(uri) ? codec.decode(uri) : uri;

  /// Unwraps a `Location` header value relative to [baseWireUri].
  String unwrapLocationHeader(Uri baseWireUri, String location) {
    final resolved = baseWireUri.resolve(location);
    if (codec.isWebVpnUri(resolved)) {
      return codec.decode(resolved).toString();
    }
    return location;
  }

  /// Ensures a WebVPN ticket cookie exists using singleflight synchronization.
  Future<void> ensureTicket(
    Future<void> Function() authenticate, {
    CampusCookieJar? cookieJar,
    bool force = false,
  }) async {
    if (!force && cookieJar != null && hasWebVpnTicket(cookieJar)) {
      return;
    }
    final inFlight = _inFlightTicket;
    if (inFlight != null) {
      return inFlight;
    }
    final future = authenticate();
    _inFlightTicket = future;
    try {
      await future;
    } finally {
      if (identical(_inFlightTicket, future)) {
        _inFlightTicket = null;
      }
    }
  }
}
