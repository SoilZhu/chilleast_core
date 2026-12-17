import 'dart:async';

import '../contracts/host_ports.dart';
import '../crypto/webvpn_url.dart';
import 'campus_cookie_jar.dart';

/// Coordinates WebVPN proxying for `*.hunau.edu.cn` requests (excluding `sso`).
///
/// Supports three modes:
/// - [CampusProxyMode.auto]: direct by default; automatically activates
///   WebVPN fallback when a direct campus request fails due to connectivity.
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

  final WebVpnUrlCodec codec;
  final CampusLogger? logger;
  final void Function()? onStateChanged;

  CampusProxyMode _mode;
  bool _autoFallbackActive = false;
  Future<void>? _inFlightTicket;

  CampusProxyMode get mode => _mode;

  bool get isAutoFallbackActive => _autoFallbackActive;

  /// Whether WebVPN proxying is currently active for matching hosts.
  bool get isWebVpnActive {
    switch (_mode) {
      case CampusProxyMode.webvpn:
        return true;
      case CampusProxyMode.direct:
        return false;
      case CampusProxyMode.auto:
        return _autoFallbackActive;
    }
  }

  /// Updates the proxy mode at runtime (e.g. from user settings).
  void setMode(CampusProxyMode nextMode) {
    if (_mode == nextMode) return;
    _mode = nextMode;
    if (nextMode != CampusProxyMode.auto) {
      _autoFallbackActive = false;
    }
    logger?.call(
      CampusLogLevel.info,
      'WebVPN proxy mode switched to ${nextMode.storageValue}',
    );
    onStateChanged?.call();
  }

  /// Returns `true` if [uri] should be routed through WebVPN right now.
  bool shouldProxy(Uri uri) => isWebVpnActive && codec.shouldProxy(uri);

  /// Returns `true` if a connectivity failure on [uri] can trigger auto fallback.
  bool canAutoFallback(Uri uri) =>
      _mode == CampusProxyMode.auto &&
      !_autoFallbackActive &&
      codec.shouldProxy(uri);

  /// Activates WebVPN fallback in [CampusProxyMode.auto].
  void activateAutoFallback() {
    if (_mode != CampusProxyMode.auto || _autoFallbackActive) return;
    _autoFallbackActive = true;
    logger?.call(
      CampusLogLevel.info,
      'WebVPN auto-fallback activated after campus connectivity failure',
    );
    onStateChanged?.call();
  }

  /// Resets [CampusProxyMode.auto] back to direct-first (e.g. on Wi-Fi change).
  void resetAutoFallback() {
    if (!_autoFallbackActive) return;
    _autoFallbackActive = false;
    logger?.call(
      CampusLogLevel.debug,
      'WebVPN auto-fallback reset to direct-first',
    );
    onStateChanged?.call();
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
