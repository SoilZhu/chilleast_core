import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../contracts/campus_exception.dart';
import '../contracts/host_ports.dart';
import 'campus_cookie_jar.dart';
import 'campus_endpoints.dart';
import 'http_retry.dart';
import 'io_error_classifier_stub.dart'
    if (dart.library.io) 'io_error_classifier_io.dart';
import 'webvpn_proxy_controller.dart';

/// Optional per-hop URI guard; returning `false` aborts the request.
typedef CampusHostGuard = bool Function(Uri uri);

/// Response returned by [CampusHttpClient].
class CampusHttpResponse {
  const CampusHttpResponse({
    required this.statusCode,
    required this.finalUri,
    required this.headers,
    required this.body,
    required this.rawBytes,
    required this.hops,
  });

  final int statusCode;
  final Uri finalUri;
  final Map<String, List<String>> headers;
  final String body;
  final Uint8List rawBytes;
  final List<Uri> hops;

  /// Case-insensitive lookup for the first value of [name].
  String? headerValue(String name) {
    final lower = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lower && entry.value.isNotEmpty) {
        return entry.value.first;
      }
    }
    return null;
  }

  /// Case-insensitive lookup for all values of [name].
  List<String> headerValues(String name) {
    final lower = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lower) {
        return entry.value;
      }
    }
    return const [];
  }
}

/// Pure-Dart HTTP session client built on [Dio] and [CampusCookieJar].
///
/// Follows 3xx redirects manually hop-by-hop so intermediate `Set-Cookie`
/// headers (e.g. CAS `ticket` -> `JSESSIONID`) are absorbed strictly against
/// each hop's origin without leaking host-only cookies across redirect targets.
class CampusHttpClient {
  CampusHttpClient({
    Dio? dio,
    CampusCookieJar? cookieJar,
    CampusLogger? logger,
    this.proxyController,
    this.onEnsureWebVpnTicket,
    this.defaultUserAgent = CampusEndpoints.defaultMobileUserAgent,
    this.defaultUpgradeInsecureHosts =
        CampusEndpoints.defaultUpgradeInsecureHosts,
    this.retryPolicy = HttpRetryPolicy.standard,
    this.retryDelayFn = waitForRetry,
  })  : _dio = dio ?? _createDefaultDio(),
        cookieJar = cookieJar ?? CampusCookieJar(),
        _logger = logger;

  final Dio _dio;
  final CampusCookieJar cookieJar;
  final CampusLogger? _logger;
  final WebVpnProxyController? proxyController;
  Future<void> Function({bool force})? onEnsureWebVpnTicket;
  final String defaultUserAgent;
  final List<String> defaultUpgradeInsecureHosts;
  final HttpRetryPolicy retryPolicy;
  final RetryDelayFn retryDelayFn;

  /// Exposes the underlying [Dio] instance for callers needing raw Dio access.
  Dio get dio => _dio;

  static Dio _createDefaultDio() {
    return Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        sendTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
        followRedirects: false,
        validateStatus: (_) => true,
        responseType: ResponseType.bytes,
      ),
    );
  }

  static bool isRedirectStatus(int status) =>
      status == 301 ||
      status == 302 ||
      status == 303 ||
      status == 307 ||
      status == 308;

  Future<CampusHttpResponse> get(
    Uri uri, {
    Map<String, String>? headers,
    Uri? referer,
    bool followRedirects = true,
    int maxRedirects = 10,
    CampusHostGuard? guard,
    List<String>? upgradeInsecureHosts,
    Duration? timeout,
    void Function(Uri upgraded)? onInsecureUpgrade,
    CancelToken? cancelToken,
    HttpRetryPolicy? retryPolicy,
  }) {
    return request(
      'GET',
      uri,
      headers: headers,
      referer: referer,
      followRedirects: followRedirects,
      maxRedirects: maxRedirects,
      guard: guard,
      upgradeInsecureHosts: upgradeInsecureHosts,
      onInsecureUpgrade: onInsecureUpgrade,
      timeout: timeout,
      cancelToken: cancelToken,
      retryPolicy: retryPolicy,
    );
  }

  Future<CampusHttpResponse> postForm(
    Uri uri,
    Object fields, {
    Map<String, String>? headers,
    Uri? referer,
    bool followRedirects = true,
    int maxRedirects = 10,
    CampusHostGuard? guard,
    List<String>? upgradeInsecureHosts,
    void Function(Uri upgraded)? onInsecureUpgrade,
    void Function(String method, Uri uri)? onHopStart,
    void Function(String method, Uri uri, int statusCode)? onHopComplete,
    Duration? timeout,
    CancelToken? cancelToken,
    HttpRetryPolicy? retryPolicy,
  }) {
    final Iterable<MapEntry<String, String>> entries;
    if (fields is Map<String, String>) {
      entries = fields.entries;
    } else if (fields is Map) {
      entries = fields.entries
          .map((e) => MapEntry(e.key.toString(), e.value.toString()));
    } else if (fields is Iterable<MapEntry<String, String>>) {
      entries = fields;
    } else {
      throw ArgumentError.value(
        fields,
        'fields',
        'Expected Map or Iterable<MapEntry<String, String>>',
      );
    }

    return request(
      'POST',
      uri,
      body: encodeForm(entries),
      contentType: Headers.formUrlEncodedContentType,
      headers: headers,
      referer: referer,
      followRedirects: followRedirects,
      maxRedirects: maxRedirects,
      guard: guard,
      upgradeInsecureHosts: upgradeInsecureHosts,
      onInsecureUpgrade: onInsecureUpgrade,
      onHopStart: onHopStart,
      onHopComplete: onHopComplete,
      timeout: timeout,
      cancelToken: cancelToken,
      retryPolicy: retryPolicy,
    );
  }

  Future<CampusHttpResponse> postJson(
    Uri uri,
    Object? payload, {
    Map<String, String>? headers,
    Uri? referer,
    bool followRedirects = true,
    int maxRedirects = 10,
    CampusHostGuard? guard,
    List<String>? upgradeInsecureHosts,
    Duration? timeout,
    CancelToken? cancelToken,
    HttpRetryPolicy? retryPolicy,
  }) {
    return request(
      'POST',
      uri,
      body: jsonEncode(payload),
      contentType: Headers.jsonContentType,
      headers: headers,
      referer: referer,
      followRedirects: followRedirects,
      maxRedirects: maxRedirects,
      guard: guard,
      upgradeInsecureHosts: upgradeInsecureHosts,
      timeout: timeout,
      cancelToken: cancelToken,
      retryPolicy: retryPolicy,
    );
  }

  Future<CampusHttpResponse> postMultipart(
    Uri uri,
    FormData formData, {
    Map<String, String>? headers,
    Uri? referer,
    bool followRedirects = true,
    int maxRedirects = 10,
    CampusHostGuard? guard,
    List<String>? upgradeInsecureHosts,
    Duration? timeout,
    CancelToken? cancelToken,
  }) {
    return request(
      'POST',
      uri,
      body: formData,
      headers: headers,
      referer: referer,
      followRedirects: followRedirects,
      maxRedirects: maxRedirects,
      guard: guard,
      upgradeInsecureHosts: upgradeInsecureHosts,
      timeout: timeout,
      cancelToken: cancelToken,
    );
  }

  Future<CampusHttpResponse> request(
    String method,
    Uri uri, {
    Object? body,
    String? contentType,
    Map<String, String>? headers,
    Uri? referer,
    bool followRedirects = true,
    int maxRedirects = 10,
    CampusHostGuard? guard,
    List<String>? upgradeInsecureHosts,
    void Function(Uri upgraded)? onInsecureUpgrade,
    void Function(String method, Uri uri)? onHopStart,
    void Function(String method, Uri uri, int statusCode)? onHopComplete,
    Duration? timeout,
    CancelToken? cancelToken,
    HttpRetryPolicy? retryPolicy,
  }) async {
    var currentMethod = method.toUpperCase();
    var currentBody = body;
    var currentContentType = contentType;
    var currentHeaders =
        headers != null ? Map<String, String>.from(headers) : null;
    var currentUri = uri;
    var currentReferer = referer;
    final upgradeHosts = upgradeInsecureHosts ?? defaultUpgradeInsecureHosts;
    final hops = <Uri>[];

    for (var hop = 0; hop < maxRedirects; hop++) {
      if (currentUri.scheme == 'http' &&
          (!currentUri.hasPort || currentUri.port == 80) &&
          currentUri.userInfo.isEmpty &&
          upgradeHosts.contains(currentUri.host)) {
        _logger?.call(
          CampusLogLevel.debug,
          'Upgrading insecure redirect target to HTTPS: ${currentUri.host}',
        );
        currentUri = currentUri.replace(scheme: 'https', port: 443);
        onInsecureUpgrade?.call(currentUri);
      }

      if (guard != null && !guard(currentUri)) {
        throw AuthException(
          '请求被安全策略拦截：${currentUri.scheme}://${currentUri.host}',
          'untrusted_redirect',
        );
      }

      hops.add(currentUri);

      final reqHeaders = <String, dynamic>{
        if (currentHeaders != null) ...currentHeaders,
      };
      if (!_hasHeader(reqHeaders, 'User-Agent')) {
        reqHeaders['User-Agent'] = defaultUserAgent;
      }
      if (!_hasHeader(reqHeaders, 'Accept-Language')) {
        reqHeaders['Accept-Language'] = 'zh-CN,zh;q=0.9,en;q=0.8';
      }
      if (currentReferer != null && !_hasHeader(reqHeaders, 'Referer')) {
        reqHeaders['Referer'] = currentReferer.toString();
      }

      final hopResult = await _executeHopWithProxy(
        method: currentMethod,
        logicalUri: currentUri,
        body: currentBody,
        contentType: currentContentType,
        baseHeaders: reqHeaders,
        onHopStart: onHopStart,
        timeout: timeout,
        cancelToken: cancelToken,
        retryPolicy: retryPolicy ?? this.retryPolicy,
      );

      final response = hopResult.response;
      final wireUri = hopResult.wireUri;
      final usedProxy = hopResult.usedProxy;

      final status = response.statusCode ?? 0;
      onHopComplete?.call(currentMethod, currentUri, status);
      final rawBytes = Uint8List.fromList(response.data ?? const <int>[]);
      final responseHeaders = _unwrapProxyResponseHeaders(
        response.headers.map,
        wireUri: wireUri,
        usedProxy: usedProxy,
      );

      if (!followRedirects || !isRedirectStatus(status)) {
        final contentTypeHeader = _firstHeader(responseHeaders, 'content-type');
        final logicalFinalUri = proxyController != null
            ? proxyController!.unwrapUri(currentUri)
            : currentUri;
        return CampusHttpResponse(
          statusCode: status,
          finalUri: logicalFinalUri,
          headers: responseHeaders,
          body: decodeBody(rawBytes, contentTypeHeader),
          rawBytes: rawBytes,
          hops: hops,
        );
      }

      final location = _firstHeader(responseHeaders, 'location');
      if (location == null || location.isEmpty) {
        return CampusHttpResponse(
          statusCode: status,
          finalUri: currentUri,
          headers: responseHeaders,
          body: '',
          rawBytes: rawBytes,
          hops: hops,
        );
      }

      if ((status == 307 || status == 308) &&
          currentMethod != 'GET' &&
          currentMethod != 'HEAD') {
        throw AuthException(
          '重定向要求重复提交请求体，已停止以避免重复认证',
          'redirect_resubmit_blocked',
        );
      }

      if (status == 301 || status == 302 || status == 303) {
        currentMethod = 'GET';
        currentBody = null;
        currentContentType = null;
        currentHeaders?.removeWhere(
          (k, _) => k.toLowerCase() == 'origin',
        );
      }

      final nextUri = currentUri.resolve(location);
      if (currentReferer != null && nextUri.origin != currentReferer.origin) {
        currentReferer = Uri.parse('${currentReferer.origin}/');
      }
      currentUri = nextUri;
    }

    throw NetworkFailureException(
      '重定向次数超出限制（$maxRedirects）',
      'too_many_redirects',
    );
  }

  Future<({Response<List<int>> response, Uri wireUri, bool usedProxy})>
      _executeHopWithProxy({
    required String method,
    required Uri logicalUri,
    required Object? body,
    required String? contentType,
    required Map<String, dynamic> baseHeaders,
    required void Function(String method, Uri uri)? onHopStart,
    required Duration? timeout,
    required CancelToken? cancelToken,
    required HttpRetryPolicy retryPolicy,
  }) async {
    final controller = proxyController;
    var useProxy = controller?.shouldProxy(logicalUri) ?? false;
    var retriedTicket = false;
    var retryAttempt = 0;

    while (true) {
      if (useProxy &&
          controller != null &&
          !controller.hasWebVpnTicket(cookieJar) &&
          onEnsureWebVpnTicket != null) {
        await onEnsureWebVpnTicket!(force: false);
      }

      final wireUri = (useProxy && controller != null)
          ? controller.codec.encode(logicalUri)
          : logicalUri;

      final reqHeaders = Map<String, dynamic>.from(baseHeaders);
      if (useProxy && controller != null) {
        _rewriteHeaderIfPresent(reqHeaders, 'Referer', controller.rewriteHeaderUrl);
        _rewriteHeaderIfPresent(reqHeaders, 'Origin', controller.rewriteHeaderUrl);
      }
      final cookieHeader = cookieJar.cookieHeaderFor(wireUri);
      if (cookieHeader != null && !_hasHeader(reqHeaders, 'Cookie')) {
        reqHeaders['Cookie'] = cookieHeader;
      }

      onHopStart?.call(method, logicalUri);
      final Response<List<int>> response;
      try {
        response = await _dio.requestUri<List<int>>(
          wireUri,
          data: body,
          cancelToken: cancelToken,
          options: Options(
            method: method,
            contentType: contentType,
            headers: reqHeaders,
            followRedirects: false,
            validateStatus: (_) => true,
            responseType: ResponseType.bytes,
            receiveTimeout: timeout,
            sendTimeout: timeout,
          ),
        );
      } on DioException catch (error) {
        if (!useProxy &&
            controller != null &&
            controller.canAutoFallback(logicalUri) &&
            isConnectivityDioException(error)) {
          controller.activateAutoFallback(logicalUri);
          useProxy = true;
          continue;
        }
        final canReplayBody = body is! Stream && body is! FormData;
        if (canReplayBody &&
            retryPolicy.shouldRetryDioException(
              error,
              retryAttempt,
              method: method,
            )) {
          final delay = retryPolicy.computeDelay(retryAttempt);
          retryAttempt++;
          _logger?.call(
            CampusLogLevel.info,
            'CampusHttpClient retry $retryAttempt/${retryPolicy.maxRetries} '
            'for $method ${logicalUri.host}${logicalUri.path} '
            '(error=${error.type.name}, delay=${delay.inMilliseconds}ms)',
          );
          await retryDelayFn(delay, cancelToken: cancelToken);
          if (cancelToken?.isCancelled != true) {
            continue;
          }
        }
        throw _mapDioException(error, logicalUri);
      }

      final setCookies = response.headers['set-cookie'] ?? const [];
      cookieJar.absorbFromResponse(wireUri, setCookies);

      final status = response.statusCode ?? 0;
      if (useProxy &&
          controller != null &&
          !retriedTicket &&
          isRedirectStatus(status) &&
          onEnsureWebVpnTicket != null) {
        final location = response.headers.value('location');
        if (location != null &&
            controller.codec.isWebVpnLoginUri(wireUri.resolve(location))) {
          retriedTicket = true;
          await onEnsureWebVpnTicket!(force: true);
          continue;
        }
      }

      final canReplayBody = body is! Stream && body is! FormData;
      if (canReplayBody &&
          cancelToken?.isCancelled != true &&
          retryPolicy.shouldRetryStatus(
            status,
            retryAttempt,
            method: method,
          )) {
        final delay = retryPolicy.computeDelay(
          retryAttempt,
          retryAfterHeader: response.headers.value('retry-after'),
        );
        retryAttempt++;
        _logger?.call(
          CampusLogLevel.info,
          'CampusHttpClient retry $retryAttempt/${retryPolicy.maxRetries} '
          'for $method ${logicalUri.host}${logicalUri.path} '
          '(status=$status, delay=${delay.inMilliseconds}ms)',
        );
        await retryDelayFn(delay, cancelToken: cancelToken);
        if (cancelToken?.isCancelled != true) {
          continue;
        }
      }

      return (response: response, wireUri: wireUri, usedProxy: useProxy);
    }
  }

  Map<String, List<String>> _unwrapProxyResponseHeaders(
    Map<String, List<String>> headers, {
    required Uri wireUri,
    required bool usedProxy,
  }) {
    final controller = proxyController;
    if (!usedProxy || controller == null) return headers;

    final copy = <String, List<String>>{};
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == 'location') {
        copy[entry.key] = entry.value
            .map((loc) => controller.unwrapLocationHeader(wireUri, loc))
            .toList(growable: false);
      } else {
        copy[entry.key] = entry.value;
      }
    }
    return copy;
  }

  static void _rewriteHeaderIfPresent(
    Map<String, dynamic> headers,
    String targetName,
    String Function(String) transform,
  ) {
    final lower = targetName.toLowerCase();
    for (final key in headers.keys.toList()) {
      if (key.toLowerCase() == lower) {
        final val = headers[key];
        if (val is String && val.isNotEmpty) {
          headers[key] = transform(val);
        }
      }
    }
  }

  /// Returns `true` when [error] represents a network/transport reachability
  /// failure (timeout, DNS/socket unreachable, connection refused) suitable for
  /// triggering WebVPN auto-fallback.
  static bool isConnectivityDioException(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.connectionError:
        return true;
      case DioExceptionType.unknown:
        return classifyIoError(error.error) != null;
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.badResponse:
      case DioExceptionType.cancel:
      case DioExceptionType.badCertificate:
      default:
        return false;
    }
  }

  /// Closes the underlying [Dio] client.
  void close({bool force = false}) {
    _dio.close(force: force);
  }

  static String encodeForm(Iterable<MapEntry<String, String>> fields) => fields
      .map(
        (e) =>
            '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
      )
      .join('&');

  /// Decodes raw response bytes using the charset declared in [contentType]
  /// or HTML `<meta charset=...>`, falling back to UTF-8.
  static String decodeBody(Uint8List bytes, String? contentType) {
    if (bytes.isEmpty) return '';
    final charset = _sniffCharset(bytes, contentType);
    if (charset == 'iso-8859-1' || charset == 'latin1') {
      return latin1.decode(bytes);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  static String _sniffCharset(Uint8List bytes, String? contentType) {
    final fromHeader = RegExp(r'charset=["\x27]?([\w-]+)', caseSensitive: false)
        .firstMatch(contentType ?? '')
        ?.group(1);
    if (fromHeader != null) return fromHeader.toLowerCase();

    final headLen = bytes.length < 2048 ? bytes.length : 2048;
    final head = latin1.decode(bytes.sublist(0, headLen));
    final fromMeta =
        RegExp(r'<meta[^>]+charset=["\x27]?([\w-]+)', caseSensitive: false)
                .firstMatch(head)
                ?.group(1) ??
            RegExp(r'<\?xml[^>]+encoding=["\x27]([\w-]+)', caseSensitive: false)
                .firstMatch(head)
                ?.group(1);
    return (fromMeta ?? 'utf-8').toLowerCase();
  }

  static bool _hasHeader(Map<String, dynamic> headers, String target) {
    final lower = target.toLowerCase();
    return headers.keys.any((k) => k.toLowerCase() == lower);
  }

  static String? _firstHeader(Map<String, List<String>> headers, String name) {
    final lower = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lower && entry.value.isNotEmpty) {
        return entry.value.first;
      }
    }
    return null;
  }

  static NetworkFailureException _mapDioException(
    DioException error,
    Uri uri,
  ) {
    final cause = error.error;
    String code;
    String reason;

    final ioInfo = error.type == DioExceptionType.connectionTimeout
        ? null
        : classifyIoError(cause);

    if (error.type == DioExceptionType.badCertificate) {
      code = 'tls_certificate';
      reason = 'TLS 证书校验失败，请检查设备时间和网络代理';
    } else if (ioInfo != null) {
      code = ioInfo.code;
      reason = ioInfo.reason;
    } else {
      code = error.type.name;
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
          final seconds = error.requestOptions.connectTimeout?.inSeconds;
          reason = '建立连接超时${seconds == null ? '' : '（$seconds 秒）'}';
        case DioExceptionType.sendTimeout:
          reason = '发送请求超时';
        case DioExceptionType.receiveTimeout:
          final seconds = error.requestOptions.receiveTimeout?.inSeconds;
          reason = '等待服务器响应超时${seconds == null ? '' : '（$seconds 秒）'}';
        case DioExceptionType.badResponse:
          final status = error.response?.statusCode;
          reason = '服务器返回异常 HTTP 状态${status == null ? '' : ' $status'}';
        case DioExceptionType.cancel:
          reason = '请求已取消';
        case DioExceptionType.connectionError:
          reason = '无法建立网络连接';
        case DioExceptionType.badCertificate:
          reason = 'TLS 证书校验失败';
        case DioExceptionType.unknown:
        default:
          reason = '网络客户端发生未分类异常';
      }
    }

    return NetworkFailureException(
      '$reason（${uri.host}）',
      'network_$code',
      error,
    );
  }
}
