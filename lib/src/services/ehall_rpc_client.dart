import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';

import '../auth/campus_endpoints.dart';
import '../contracts/campus_exception.dart';
import '../contracts/host_ports.dart';
import '_relax_stamp.dart';
import '_single_flight.dart';

/// Shared pure-Dart JSON-RPC 2.0 + multipart client for `ehall.hunau.edu.cn`.
///
/// Manages Chaoxing OAuth2 -> `loginRelax` session exchange behind a
/// [SingleFlightCoordinator], signs RPC requests with `X-SR-A`, and retries
/// once when the backend reports an expired/unauthenticated session.
class EhallRpcClient {
  EhallRpcClient({
    required Dio dio,
    CampusLogger? logger,
    String userAgent = CampusEndpoints.chaoxingUserAgent,
    String baseUrl = CampusEndpoints.ehallBaseUrl,
    String oauthUrl = CampusEndpoints.ehallOAuthUrl,
  })  : _dio = dio,
        _logger = logger,
        _userAgent = userAgent,
        _baseUrl = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl,
        _oauthUrl = oauthUrl;

  final Dio _dio;
  final CampusLogger? _logger;
  final String _userAgent;
  final String _baseUrl;
  final String _oauthUrl;

  Map<String, dynamic>? _cachedAuthUser;

  String get baseUrl => _baseUrl;
  String get rpcUrl => '$_baseUrl/mobile/rpc';
  String get uploadUrl => '$_baseUrl/rpc?method=/v2/file/upload';

  DateTime? _lastSessionEstablishedAt;

  /// Last authenticated user map returned by `isAuthenticated` or `loginRelax`.
  Map<String, dynamic>? get authUser => _cachedAuthUser;

  late final SingleFlightCoordinator _sessionCoordinator =
      SingleFlightCoordinator(
    establishSession: ({required bool force}) =>
        _establishSession(forceRefresh: force),
    onInvalidate: () {
      _cachedAuthUser = null;
      _lastAuthVerified = false;
    },
  );

  void invalidateSession() {
    _lastSessionEstablishedAt = null;
    _sessionCoordinator.reset();
  }

  /// Ensures an active ehall `sid` session and returns the user payload.
  Future<Map<String, dynamic>> ensureSession({bool forceRefresh = false}) async {
    await _sessionCoordinator.ensureSession(force: forceRefresh);
    return _cachedAuthUser ?? const <String, dynamic>{};
  }

  /// Calls a JSON-RPC 2.0 method on `ehall.hunau.edu.cn/mobile/rpc` with
  /// automatic session establishment and a single retry on auth failure.
  Future<dynamic> rpc(
    String method,
    List<dynamic>? params, {
    String? referer,
    bool ensureSessionFirst = true,
  }) async {
    final res = await rpcWithResponse(
      method,
      params,
      referer: referer,
      ensureSessionFirst: ensureSessionFirst,
    );
    return res.result;
  }

  /// Same as [rpc], returning both decoded `result` and raw `set-cookie` list.
  Future<({dynamic result, List<String> setCookies})> rpcWithResponse(
    String method,
    List<dynamic>? params, {
    String? referer,
    bool ensureSessionFirst = true,
  }) async {
    if (!ensureSessionFirst) {
      return _rpcWithResponseRaw(method, params, referer: referer);
    }
    try {
      return await _sessionCoordinator.runWithSessionRetry(
        () => _rpcWithResponseRaw(method, params, referer: referer),
        shouldRetryError: (error) =>
            _isUnauthorizedError(error) && _lastAuthVerified,
      );
    } catch (error) {
      if (_isUnauthorizedError(error)) {
        invalidateSession();
      }
      rethrow;
    }
  }

  bool _lastAuthVerified = false;

  /// Uploads a file via `POST /rpc?method=/v2/file/upload` (`multipart/form-data`).
  Future<Map<String, dynamic>> uploadFile({
    required String instance,
    required String filename,
    required List<int> bytes,
    String? contentType,
  }) async {
    try {
      return await _sessionCoordinator.runWithSessionRetry(
        () => _uploadFileRaw(
          instance: instance,
          filename: filename,
          bytes: bytes,
          contentType: contentType,
        ),
        shouldRetryError: _isUnauthorizedError,
      );
    } catch (error) {
      if (_isUnauthorizedError(error)) {
        invalidateSession();
      }
      rethrow;
    }
  }

  Future<void> _establishSession({required bool forceRefresh}) async {
    // Even on forceRefresh (e.g. from a concurrent 401), check whether a
    // sibling call just established a valid session so we don't kick our own
    // `sid` cookie off the server with redundant `loginRelax` calls.
    final recentlyEstablished = _lastSessionEstablishedAt != null &&
        DateTime.now().difference(_lastSessionEstablishedAt!) <
            const Duration(seconds: 5);
    if (!forceRefresh || recentlyEstablished) {
      final existing = await _checkAuthenticated();
      if (existing != null) {
        _lastAuthVerified = true;
        _cachedAuthUser = existing;
        return;
      }
    }

    _logger?.call(
      CampusLogLevel.info,
      'Exchanging Chaoxing OAuth2 for ehall session',
    );
    final callbackUri = await _followOAuthAuthorize(Uri.parse(_oauthUrl));
    final qp = callbackUri.queryParameters;
    final code = qp['code'] ?? '';
    if (code.isEmpty) {
      throw const AuthorizationException(
        '获取办事大厅登录凭证失败（未返回 OAuth code），请确认学习通登录状态',
      );
    }

    final state = qp['state'] ?? '128516';
    final loginParams = <String, dynamic>{
      'id': 'id',
      'code': code,
      'state': state,
      'cb_url': '%23%2Fcommon',
      'agent': 'chaoxing',
      'params': {
        'appId': qp['appId'] ?? 'b90d1387d9ea42e7bba56450e6eb7087',
        'appKey': qp['appKey'] ?? 'I7JYq0kU87gKgF2b',
        'code': code,
        'fidEnc': qp['fidEnc'] ?? 'a915b52ee0aa18ad',
        'formid': qp['formid'] ?? '',
        'mappId': qp['mappId'] ?? '4311705',
        'state': state,
        'uid': qp['uid'] ?? '22073114',
        'useragent': qp['useragent'] ?? 'chaoxing',
      },
    };

    final loginRes = await _rpcWithResponseRaw(
      '/v2/mobile/access/userInfo/loginRelax',
      [loginParams],
      referer: callbackUri.toString(),
    );
    final result = loginRes.result;
    if (result is! Map<String, dynamic> || result.isEmpty) {
      throw const AuthorizationException('办事大厅登录换票失败，返回结果为空');
    }

    final setCookieNames = loginRes.setCookies
        .map((c) => c.split('=').first.trim())
        .where((n) => n.isNotEmpty)
        .toList(growable: false);
    final check = await _checkAuthenticated(logDetail: true);
    _lastAuthVerified = check != null;
    _logger?.call(
      CampusLogLevel.info,
      'ehall loginRelax ok (userKeys=${result.keys.length}, '
      'setCookieNames=$setCookieNames, authenticatedAfter=$_lastAuthVerified)',
    );
    if (check == null) {
      throw AuthorizationException(
        '办事大厅登录态校验失败（cookies=$setCookieNames），请尝试重新登录',
        '401',
      );
    }
    _cachedAuthUser = check;
    _lastSessionEstablishedAt = DateTime.now();
  }

  Future<Map<String, dynamic>?> _checkAuthenticated({
    bool logDetail = false,
  }) async {
    try {
      final result = await _rpcWithResponseRaw(
        '/v2/login/isAuthenticated',
        null,
      );
      if (result.result is Map && (result.result as Map).isNotEmpty) {
        return Map<String, dynamic>.from(result.result as Map);
      }
      if (logDetail) {
        _logger?.call(
          CampusLogLevel.warning,
          'ehall isAuthenticated after loginRelax returned '
          'type=${result.result.runtimeType}',
        );
      }
      return null;
    } catch (e) {
      if (logDetail) {
        _logger?.call(
          CampusLogLevel.warning,
          'ehall isAuthenticated after loginRelax threw: $e',
        );
      }
      return null;
    }
  }

  Future<Uri> _followOAuthAuthorize(Uri startUri) async {
    var current = startUri;
    for (var hop = 0; hop < 6; hop++) {
      final response = await _dio.get<dynamic>(
        current.toString(),
        options: Options(
          followRedirects: false,
          validateStatus: (status) => status != null && status < 400,
          responseType: ResponseType.plain,
          headers: {'User-Agent': _userAgent},
        ),
      );

      final location = response.headers.value('location');
      if (location == null || location.isEmpty) {
        return current;
      }
      final next = current.resolve(location);
      if (next.host == 'ehall.hunau.edu.cn' &&
          next.queryParameters.containsKey('code')) {
        return next;
      }
      current = next;
    }
    return current;
  }

  Future<({dynamic result, List<String> setCookies})> _rpcWithResponseRaw(
    String method,
    List<dynamic>? params, {
    String? referer,
  }) async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final url = '$rpcUrl?p=$method&t=$ts';
    final body = <String, dynamic>{
      'jsonrpc': '2.0',
      'method': method,
      'id': '1',
      if (params != null) 'params': params,
    };
    final stamp = computeRelaxStamp(body, ts);

    final response = await _dio.post<dynamic>(
      url,
      data: body,
      options: Options(
        contentType: Headers.jsonContentType,
        responseType: ResponseType.plain,
        headers: {
          'Accept': '*/*',
          'User-Agent': _userAgent,
          'Origin': _baseUrl,
          'Referer': referer ?? '$_baseUrl/mobile/index.html',
          'X-Requested-With': 'XMLHttpRequest',
          'X-User-Lang': 'zh-CN',
          'X-SR-A': stamp,
        },
      ),
    );

    final raw = response.data;
    final decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is! Map) {
      _logger?.call(
        CampusLogLevel.warning,
        'ehall RPC $method unexpected response '
        '(status=${response.statusCode}, type=${raw.runtimeType})',
      );
      throw CampusException(
        '办事大厅接口返回格式异常（$method, HTTP ${response.statusCode}）',
      );
    }
    final map = Map<String, dynamic>.from(decoded);
    final error = map['error'];
    if (error != null) {
      final msg = error is Map
          ? (error['message'] ?? error.toString()).toString()
          : error.toString();
      final code = error is Map ? error['code']?.toString() : null;
      _logger?.call(
        CampusLogLevel.warning,
        'ehall RPC $method error: $msg',
      );
      throw CampusException('办事大厅请求失败：$msg', code: code);
    }
    return (
      result: map['result'],
      setCookies: response.headers['set-cookie'] ?? const <String>[],
    );
  }

  Future<Map<String, dynamic>> _uploadFileRaw({
    required String instance,
    required String filename,
    required List<int> bytes,
    String? contentType,
  }) async {
    final formData = FormData.fromMap({
      'fileName': 'uploadFile',
      'instance': instance,
      'uploadFile': MultipartFile.fromBytes(
        bytes,
        filename: filename,
        contentType: contentType != null ? DioMediaType.parse(contentType) : null,
      ),
    });

    final response = await _dio.post<dynamic>(
      uploadUrl,
      data: formData,
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          'Accept': '*/*',
          'User-Agent': _userAgent,
          'Origin': _baseUrl,
          'Referer': '$_baseUrl/mobile/index.html',
          'X-Requested-With': 'XMLHttpRequest',
          'X-User-Lang': 'zh-CN',
        },
      ),
    );

    final raw = response.data;
    final decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is! Map) {
      throw CampusException(
        '上传附件返回格式异常（HTTP ${response.statusCode}）',
      );
    }
    final map = Map<String, dynamic>.from(decoded);
    final error = map['error'];
    if (error != null) {
      final msg = error is Map
          ? (error['message'] ?? error.toString()).toString()
          : error.toString();
      throw CampusException('上传附件失败：$msg');
    }
    return map;
  }

  static bool _isUnauthorizedError(Object error) {
    if (error is SessionExpiredException || error is AuthorizationException) {
      return true;
    }
    if (error is CampusException) {
      final code = error.code;
      final msg = error.message.toLowerCase();
      return code == '401' ||
          code == '403' ||
          code == '-32001' ||
          msg.contains('login error') ||
          msg.contains('未登录') ||
          msg.contains('not login') ||
          msg.contains('unauthenticated') ||
          msg.contains('未授权') ||
          msg.contains('会话已过期') ||
          msg.contains('会话已失效');
    }
    return false;
  }

  /// Generates a cryptographically random UUID v4 string.
  static String generateUuidV4() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int start, int end) => bytes
        .sublist(start, end)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
  }
}
