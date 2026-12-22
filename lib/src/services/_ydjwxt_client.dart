import 'package:dio/dio.dart';

import '../auth/campus_endpoints.dart';
import '../contracts/campus_exception.dart';
import '../contracts/host_ports.dart';

/// Builds standard YDJWXT request headers using [CampusEndpoints.ydjwxtBaseUrl].
Map<String, String> buildYdjwxtHeaders({
  required String token,
  required String userAgent,
  String? contentType = 'application/json',
}) =>
    {
      'token': token,
      'User-Agent': userAgent,
      'Referer': '${CampusEndpoints.ydjwxtBaseUrl}/hnnydx/',
      'Accept': 'application/json, text/plain, */*',
      'Origin': CampusEndpoints.ydjwxtBaseUrl,
      if (contentType != null) 'Content-Type': contentType,
    };

/// Runs [action] with a token from [tokenDelegate], retrying once with
/// `forceRefresh: true` on HTTP 401/403 [DioException] responses or when
/// [isAuthError] returns `true` for a plain [CampusException] thrown by
/// [action].
Future<T> runYdjwxtWithTokenRetry<T>({
  required YdjwxtTokenDelegate tokenDelegate,
  required Future<T> Function(String token) action,
  required String errorPrefix,
  required String logTarget,
  CampusLogger? logger,
  bool Function(CampusException error)? isAuthError,
  String Function(CampusException error)? authRetryLogMessage,
  bool logDioError = false,
}) async {
  for (var isRetry = false;; isRetry = true) {
    try {
      final token = await tokenDelegate.getToken(forceRefresh: isRetry);
      try {
        return await action(token);
      } on CampusException catch (e) {
        if (!isRetry &&
            e.runtimeType == CampusException &&
            isAuthError != null &&
            isAuthError(e)) {
          final message = authRetryLogMessage != null
              ? authRetryLogMessage(e)
              : 'Token expired in $logTarget, retrying with fresh token...';
          logger?.call(CampusLogLevel.warning, message);
          continue;
        }
        rethrow;
      }
    } on DioException catch (e, st) {
      final statusCode = e.response?.statusCode;
      if (!isRetry && (statusCode == 401 || statusCode == 403)) {
        logger?.call(
          CampusLogLevel.warning,
          'HTTP $statusCode in $logTarget, retrying...',
        );
        continue;
      }
      if (logDioError) {
        logger?.call(CampusLogLevel.error, '$logTarget failed: $e');
      }
      throw NetworkFailureException(
        '$errorPrefix: ${e.message}',
        statusCode?.toString(),
        e,
        st,
      );
    }
  }
}
