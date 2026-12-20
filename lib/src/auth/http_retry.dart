import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';

import '../contracts/host_ports.dart';
import 'io_error_classifier_stub.dart'
    if (dart.library.io) 'io_error_classifier_io.dart';

/// Delay callback used by retry loops; injectable for deterministic tests.
typedef RetryDelayFn = Future<void> Function(
  Duration delay, {
  CancelToken? cancelToken,
});

/// Pure-Dart retry policy for transient HTTP and transport failures.
///
/// Safe idempotent methods (`GET`, `HEAD`, `OPTIONS`) retry automatically.
/// Non-idempotent methods (`POST`, `PUT`, `DELETE`, `PATCH`) never retry
/// unless explicitly opted in via [HttpRetryPolicy.idempotentRead] (or a
/// custom policy with [idempotent] set to `true`).
class HttpRetryPolicy {
  const HttpRetryPolicy({
    this.maxRetries = 2,
    this.maxReceiveTimeoutRetries = 1,
    this.baseDelay = const Duration(milliseconds: 350),
    this.maxDelay = const Duration(milliseconds: 1500),
    this.jitter = true,
    this.retryableStatusCodes = defaultRetryableStatusCodes,
    this.idempotent = false,
    this.maxRetryAfter = const Duration(seconds: 5),
  });

  /// HTTP status codes considered transiently retryable.
  static const Set<int> defaultRetryableStatusCodes = <int>{
    429,
    502,
    503,
    504,
  };

  /// Default policy: retries safe methods (`GET`, `HEAD`, `OPTIONS`) up to
  /// [maxRetries] times on connectivity errors and transient 5xx/429 responses.
  static const HttpRetryPolicy standard = HttpRetryPolicy();

  /// Policy that disables all automatic retries.
  static const HttpRetryPolicy disabled = HttpRetryPolicy(
    maxRetries: 0,
    maxReceiveTimeoutRetries: 0,
  );

  /// Policy for read-only `POST` queries explicitly marked as idempotent.
  static const HttpRetryPolicy idempotentRead = HttpRetryPolicy(
    idempotent: true,
  );

  /// `RequestOptions.extra` key storing a per-request [HttpRetryPolicy].
  static const String policyExtraKey = 'chilleast.http_retry.policy';

  /// `RequestOptions.extra` key storing the current retry attempt count.
  static const String attemptExtraKey = 'chilleast.http_retry.attempt';

  /// Convenience `extra` map to mark a read-only `POST` request as retryable.
  static const Map<String, Object> idempotentReadExtra = <String, Object>{
    policyExtraKey: idempotentRead,
  };

  /// Convenience `extra` map to disable automatic retries for a request.
  static const Map<String, Object> disabledExtra = <String, Object>{
    policyExtraKey: disabled,
  };

  static final Random _defaultRandom = Random();

  final int maxRetries;
  final int maxReceiveTimeoutRetries;
  final Duration baseDelay;
  final Duration maxDelay;
  final bool jitter;
  final Set<int> retryableStatusCodes;
  final bool idempotent;
  final Duration maxRetryAfter;

  bool get isEnabled => maxRetries > 0;

  /// Returns `true` if [method] is allowed to retry under this policy.
  bool allowsMethod(String method) {
    if (idempotent) return true;
    switch (method.toUpperCase()) {
      case 'GET':
      case 'HEAD':
      case 'OPTIONS':
        return true;
      default:
        return false;
    }
  }

  /// Returns `true` if an HTTP response with [statusCode] should be retried.
  bool shouldRetryStatus(
    int statusCode,
    int attempt, {
    String method = 'GET',
  }) {
    if (!isEnabled || attempt >= maxRetries || !allowsMethod(method)) {
      return false;
    }
    return retryableStatusCodes.contains(statusCode);
  }

  /// Returns `true` if [error] represents a transient failure that should be
  /// retried at retry index [attempt] (0-based before incrementing).
  bool shouldRetryDioException(
    DioException error,
    int attempt, {
    String method = 'GET',
  }) {
    if (!isEnabled || attempt >= maxRetries || !allowsMethod(method)) {
      return false;
    }
    if (error.requestOptions.cancelToken?.isCancelled == true) {
      return false;
    }

    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.connectionError:
        return true;
      case DioExceptionType.receiveTimeout:
        return attempt < maxReceiveTimeoutRetries;
      case DioExceptionType.unknown:
        return classifyIoError(error.error) != null;
      case DioExceptionType.sendTimeout:
      case DioExceptionType.badResponse:
      case DioExceptionType.cancel:
      case DioExceptionType.badCertificate:
      default:
        return false;
    }
  }

  /// Computes the delay before retry attempt [attempt] (0-based).
  ///
  /// Honors a numeric `Retry-After` header (in seconds) clamped to
  /// [maxRetryAfter] when present. Otherwise uses capped exponential backoff
  /// with optional ±20% jitter.
  Duration computeDelay(
    int attempt, {
    String? retryAfterHeader,
    Random? random,
  }) {
    final retryAfter = parseRetryAfter(retryAfterHeader, max: maxRetryAfter);
    if (retryAfter != null) {
      return retryAfter;
    }

    final baseMs = baseDelay.inMilliseconds;
    final maxMs = maxDelay.inMilliseconds;
    if (baseMs <= 0 || maxMs <= 0) {
      return Duration.zero;
    }

    final shift = attempt < 0 ? 0 : (attempt > 10 ? 10 : attempt);
    var ms = baseMs * (1 << shift);
    if (ms > maxMs) ms = maxMs;

    if (jitter) {
      final rng = random ?? _defaultRandom;
      final factor = 0.8 + rng.nextDouble() * 0.4;
      ms = (ms * factor).round();
    }
    return Duration(milliseconds: ms);
  }

  /// Parses a numeric `Retry-After` header value in seconds, clamped to [max].
  static Duration? parseRetryAfter(
    String? header, {
    Duration max = const Duration(seconds: 5),
  }) {
    if (header == null) return null;
    final seconds = int.tryParse(header.trim());
    if (seconds == null || seconds < 0) return null;
    final candidate = Duration(seconds: seconds);
    return candidate > max ? max : candidate;
  }
}

/// Waits for [delay], resolving early if [cancelToken] is cancelled.
Future<void> waitForRetry(
  Duration delay, {
  CancelToken? cancelToken,
}) async {
  if (delay <= Duration.zero) return;
  if (cancelToken == null) {
    await Future<void>.delayed(delay);
    return;
  }
  if (cancelToken.isCancelled) return;

  final completer = Completer<void>();
  final timer = Timer(delay, () {
    if (!completer.isCompleted) {
      completer.complete();
    }
  });
  unawaited(
    cancelToken.whenCancel.then((_) {
      timer.cancel();
      if (!completer.isCompleted) {
        completer.complete();
      }
    }),
  );
  await completer.future;
}

/// Dio interceptor that retries transient network errors and 429/502/503/504
/// responses according to an [HttpRetryPolicy].
///
/// In `SessionDio`, register this **after** the WebVPN fallback interceptor
/// (so off-campus direct connection failures switch to WebVPN first) and
/// **before** the session-expiry renewal interceptor.
class TransientRetryInterceptor extends Interceptor {
  TransientRetryInterceptor({
    required this.dio,
    this.defaultPolicy = HttpRetryPolicy.standard,
    this.logger,
    this.delayFn = waitForRetry,
    this.random,
  });

  final Dio dio;
  final HttpRetryPolicy defaultPolicy;
  final CampusLogger? logger;
  final RetryDelayFn delayFn;
  final Random? random;

  HttpRetryPolicy _resolvePolicy(RequestOptions options) {
    final override = options.extra[HttpRetryPolicy.policyExtraKey];
    if (override is HttpRetryPolicy) return override;
    return defaultPolicy;
  }

  bool _canReplay(RequestOptions options) {
    if (options.cancelToken?.isCancelled == true) return false;
    if (options.data is Stream || options.data is FormData) return false;
    if (options.responseType == ResponseType.stream) return false;
    return true;
  }

  void _setAttempt(RequestOptions options, int nextAttempt) {
    final extra = Map<String, dynamic>.from(options.extra);
    extra[HttpRetryPolicy.attemptExtraKey] = nextAttempt;
    options.extra = extra;
  }

  @override
  Future<void> onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) async {
    final options = response.requestOptions;
    final policy = _resolvePolicy(options);
    final status = response.statusCode ?? 0;
    final attempt = (options.extra[HttpRetryPolicy.attemptExtraKey] as int?) ?? 0;

    if (!policy.shouldRetryStatus(status, attempt, method: options.method) ||
        !_canReplay(options)) {
      handler.next(response);
      return;
    }

    final delay = policy.computeDelay(
      attempt,
      retryAfterHeader: response.headers.value('retry-after'),
      random: random,
    );
    final nextAttempt = attempt + 1;
    _setAttempt(options, nextAttempt);

    logger?.call(
      CampusLogLevel.info,
      'HTTP retry $nextAttempt/${policy.maxRetries} for '
      '${options.method} ${options.uri.host}${options.uri.path} '
      '(status=$status, delay=${delay.inMilliseconds}ms)',
    );

    await delayFn(delay, cancelToken: options.cancelToken);
    if (options.cancelToken?.isCancelled == true) {
      handler.next(response);
      return;
    }

    try {
      final replayed = await dio.fetch<dynamic>(options);
      handler.resolve(replayed);
    } on DioException catch (error) {
      handler.reject(error, true);
    }
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    final policy = _resolvePolicy(options);
    final attempt = (options.extra[HttpRetryPolicy.attemptExtraKey] as int?) ?? 0;

    if (!policy.shouldRetryDioException(
          err,
          attempt,
          method: options.method,
        ) ||
        !_canReplay(options)) {
      handler.next(err);
      return;
    }

    final delay = policy.computeDelay(attempt, random: random);
    final nextAttempt = attempt + 1;
    _setAttempt(options, nextAttempt);

    logger?.call(
      CampusLogLevel.info,
      'HTTP retry $nextAttempt/${policy.maxRetries} for '
      '${options.method} ${options.uri.host}${options.uri.path} '
      '(error=${err.type.name}, delay=${delay.inMilliseconds}ms)',
    );

    await delayFn(delay, cancelToken: options.cancelToken);
    if (options.cancelToken?.isCancelled == true) {
      handler.next(err);
      return;
    }

    try {
      final replayed = await dio.fetch<dynamic>(options);
      handler.resolve(replayed);
    } on DioException catch (replayError) {
      handler.next(replayError);
    }
  }
}
