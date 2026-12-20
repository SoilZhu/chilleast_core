import 'dart:convert';

import 'package:dio/dio.dart';

import '../auth/campus_endpoints.dart';
import '../auth/http_retry.dart';
import '../contracts/campus_exception.dart';
import '../contracts/host_ports.dart';

/// Shared HTTP & session-retry helper for `fin-serv.hunau.edu.cn` gateways.
///
/// Reuses [CampusEndpoints.finServBaseUrl], [CampusEndpoints.chaoxingUserAgent],
/// and [ElectricitySessionDelegate] so individual gateways do not duplicate
/// OpenID acquisition, expiry detection, or `DioException` mapping.
class FinServClient {
  FinServClient({
    required Dio dio,
    required ElectricitySessionDelegate sessionDelegate,
    CampusLogger? logger,
    String baseUrl = CampusEndpoints.finServBaseUrl,
    this.userAgent = CampusEndpoints.chaoxingUserAgent,
  })  : _dio = dio,
        _sessionDelegate = sessionDelegate,
        _logger = logger,
        baseUrl = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl;

  static const List<String> sessionExpiredMarkers = [
    'openid无效',
    '页面丢失',
    '未登录',
    '会话过期',
    '资源受限',
    'cas/login',
    '统一身份认证',
  ];

  final Dio _dio;
  final ElectricitySessionDelegate _sessionDelegate;
  final CampusLogger? _logger;
  final String baseUrl;
  final String userAgent;

  static bool looksExpired(dynamic data) {
    final text = data?.toString() ?? '';
    return text.isNotEmpty && sessionExpiredMarkers.any(text.contains);
  }

  Future<String> requireOpenId({bool force = false}) async {
    final openid = await _sessionDelegate.ensureAuthenticated(force: force);
    if (openid == null || openid.isEmpty) {
      throw const AuthorizationException('校园卡授权失败，请重新登录后再试');
    }
    return openid;
  }

  /// Sends a `application/x-www-form-urlencoded` POST to `fin-serv` with
  /// `openid` injected, automatically retrying once on session expiry.
  Future<dynamic> postForm(
    String path,
    Map<String, String> payload, {
    String? refererPath,
    bool isRetry = false,
    bool idempotent = false,
  }) async {
    final openid = await requireOpenId(force: isRetry);
    final url = '$baseUrl$path';

    final Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        url,
        data: <String, String>{'openid': openid, ...payload},
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          headers: <String, String>{
            'User-Agent': userAgent,
            'Accept': 'application/json, text/javascript, */*; q=0.01',
            'Accept-Language': 'zh-CN,zh;q=0.9',
            'X-Requested-With': 'XMLHttpRequest',
            if (refererPath != null) 'Referer': '$baseUrl$refererPath?openid=$openid',
          },
          validateStatus: (status) => status != null && status < 500,
          extra: idempotent ? HttpRetryPolicy.idempotentReadExtra : null,
        ),
      );
    } on DioException catch (e, st) {
      throw NetworkFailureException(
        '网络请求失败 ($path): ${e.message ?? e.type.name}',
        e.response?.statusCode?.toString(),
        e,
        st,
      );
    }

    dynamic data = response.data;
    if (data is String) {
      try {
        data = jsonDecode(data);
      } catch (_) {}
    }

    if (looksExpired(data)) {
      if (!isRetry) {
        _logger?.call(
          CampusLogLevel.warning,
          'fin-serv session expired on $path, re-authenticating...',
        );
        return postForm(
          path,
          payload,
          refererPath: refererPath,
          isRetry: true,
        );
      }
      throw const SessionExpiredException('校园卡会话已过期，请重新登录后重试');
    }

    return data;
  }
}
