import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options, int callIndex)
      _handler;

  int callCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final index = callCount++;
    return _handler(options, index);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _textResponse(
  String body, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) {
  return ResponseBody.fromString(
    body,
    statusCode,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>['text/plain; charset=utf-8'],
      ...?headers,
    },
  );
}

ResponseBody _jsonResponse(
  Object body, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>['application/json; charset=utf-8'],
      ...?headers,
    },
  );
}

Future<void> _noDelay(Duration delay, {CancelToken? cancelToken}) async {}

void main() {
  group('HttpRetryPolicy', () {
    test('allows safe methods by default and blocks mutations', () {
      const policy = HttpRetryPolicy.standard;
      expect(policy.allowsMethod('GET'), isTrue);
      expect(policy.allowsMethod('HEAD'), isTrue);
      expect(policy.allowsMethod('OPTIONS'), isTrue);
      expect(policy.allowsMethod('POST'), isFalse);
      expect(policy.allowsMethod('PUT'), isFalse);
      expect(policy.allowsMethod('DELETE'), isFalse);

      expect(HttpRetryPolicy.idempotentRead.allowsMethod('POST'), isTrue);
    });

    test('retries only configured transient status codes', () {
      const policy = HttpRetryPolicy.standard;
      expect(policy.shouldRetryStatus(429, 0), isTrue);
      expect(policy.shouldRetryStatus(502, 0), isTrue);
      expect(policy.shouldRetryStatus(503, 1), isTrue);
      expect(policy.shouldRetryStatus(504, 1), isTrue);
      expect(policy.shouldRetryStatus(503, 2), isFalse);
      expect(policy.shouldRetryStatus(400, 0), isFalse);
      expect(policy.shouldRetryStatus(401, 0), isFalse);
      expect(policy.shouldRetryStatus(403, 0), isFalse);
      expect(policy.shouldRetryStatus(500, 0), isFalse);
      expect(policy.shouldRetryStatus(502, 0, method: 'POST'), isFalse);
    });

    test('classifies DioException types safely', () {
      const policy = HttpRetryPolicy.standard;
      final req = RequestOptions(path: 'https://example.edu.cn/test');

      DioException err(DioExceptionType type) =>
          DioException(requestOptions: req, type: type);

      expect(
        policy.shouldRetryDioException(err(DioExceptionType.connectionError), 0),
        isTrue,
      );
      expect(
        policy.shouldRetryDioException(
          err(DioExceptionType.connectionTimeout),
          0,
        ),
        isTrue,
      );
      expect(
        policy.shouldRetryDioException(err(DioExceptionType.receiveTimeout), 0),
        isTrue,
      );
      expect(
        policy.shouldRetryDioException(err(DioExceptionType.receiveTimeout), 1),
        isFalse,
      );
      expect(
        policy.shouldRetryDioException(err(DioExceptionType.sendTimeout), 0),
        isFalse,
      );
      expect(
        policy.shouldRetryDioException(err(DioExceptionType.badCertificate), 0),
        isFalse,
      );
      expect(
        policy.shouldRetryDioException(err(DioExceptionType.cancel), 0),
        isFalse,
      );
      expect(
        policy.shouldRetryDioException(err(DioExceptionType.badResponse), 0),
        isFalse,
      );
    });

    test('computes exponential backoff and clamps Retry-After', () {
      const policy = HttpRetryPolicy(
        baseDelay: Duration(milliseconds: 300),
        maxDelay: Duration(milliseconds: 1000),
        jitter: false,
        maxRetryAfter: Duration(seconds: 5),
      );
      expect(policy.computeDelay(0), const Duration(milliseconds: 300));
      expect(policy.computeDelay(1), const Duration(milliseconds: 600));
      expect(policy.computeDelay(2), const Duration(milliseconds: 1000));
      expect(
        policy.computeDelay(0, retryAfterHeader: '2'),
        const Duration(seconds: 2),
      );
      expect(
        policy.computeDelay(0, retryAfterHeader: '30'),
        const Duration(seconds: 5),
      );
      expect(
        policy.computeDelay(0, retryAfterHeader: 'invalid'),
        const Duration(milliseconds: 300),
      );
    });

    test('applies jitter within +/-20%', () {
      const policy = HttpRetryPolicy(
        baseDelay: Duration(milliseconds: 1000),
        maxDelay: Duration(milliseconds: 2000),
        jitter: true,
      );
      final delay = policy.computeDelay(0, random: Random(42));
      expect(delay.inMilliseconds, inInclusiveRange(800, 1200));
    });
  });

  group('SessionDio with TransientRetryInterceptor', () {
    test('retries GET on 503 and connectionError until success', () async {
      final sessionDio = SessionDio(
        cookieJar: CampusCookieJar(),
        detectSessionExpiry: false,
        retryDelayFn: _noDelay,
      );
      final dio = sessionDio.dio;
      final adapter = _ScriptedAdapter((options, index) async {
        if (index == 0) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          );
        }
        if (index == 1) {
          return _textResponse('bad gateway', statusCode: 503);
        }
        return _textResponse('ok', statusCode: 200);
      });
      dio.httpClientAdapter = adapter;

      final response = await dio.get<String>('https://example.edu.cn/data');
      expect(response.statusCode, 200);
      expect(response.data, 'ok');
      expect(adapter.callCount, 3);
    });

    test('stops retrying GET after maxRetries and returns final 502', () async {
      final sessionDio = SessionDio(
        cookieJar: CampusCookieJar(),
        detectSessionExpiry: false,
        retryDelayFn: _noDelay,
      );
      final dio = sessionDio.dio;
      final adapter = _ScriptedAdapter(
        (options, index) async => _textResponse('gateway down', statusCode: 502),
      );
      dio.httpClientAdapter = adapter;

      final response = await dio.get<String>('https://example.edu.cn/data');
      expect(response.statusCode, 502);
      expect(adapter.callCount, 3);
    });

    test('does not retry POST by default but retries when marked idempotent',
        () async {
      final sessionDio = SessionDio(
        cookieJar: CampusCookieJar(),
        detectSessionExpiry: false,
        retryDelayFn: _noDelay,
      );
      final dio = sessionDio.dio;

      final defaultAdapter = _ScriptedAdapter(
        (options, index) async => _textResponse('err', statusCode: 503),
      );
      dio.httpClientAdapter = defaultAdapter;

      final defaultResp = await dio.post<String>(
        'https://example.edu.cn/submit',
        data: const {'k': 'v'},
      );
      expect(defaultResp.statusCode, 503);
      expect(defaultAdapter.callCount, 1);

      final idempotentAdapter = _ScriptedAdapter((options, index) async {
        if (index == 0) return _textResponse('err', statusCode: 503);
        return _textResponse('ok', statusCode: 200);
      });
      dio.httpClientAdapter = idempotentAdapter;

      final idempotentResp = await dio.post<String>(
        'https://example.edu.cn/query',
        data: const {'k': 'v'},
        options: Options(
          extra: HttpRetryPolicy.idempotentReadExtra,
        ),
      );
      expect(idempotentResp.statusCode, 200);
      expect(idempotentResp.data, 'ok');
      expect(idempotentAdapter.callCount, 2);
    });

    test('skips retry for FormData and Stream requests', () async {
      final sessionDio = SessionDio(
        cookieJar: CampusCookieJar(),
        detectSessionExpiry: false,
        retryDelayFn: _noDelay,
      );
      final dio = sessionDio.dio;
      final adapter = _ScriptedAdapter(
        (options, index) async => _textResponse('err', statusCode: 503),
      );
      dio.httpClientAdapter = adapter;

      await dio.post<String>(
        'https://example.edu.cn/upload',
        data: FormData.fromMap(<String, dynamic>{'a': '1'}),
        options: Options(
          extra: HttpRetryPolicy.idempotentReadExtra,
        ),
      );
      expect(adapter.callCount, 1);

      adapter.callCount = 0;
      await dio.post<String>(
        'https://example.edu.cn/stream',
        data: Stream<List<int>>.value(const <int>[1, 2, 3]),
        options: Options(
          extra: HttpRetryPolicy.idempotentReadExtra,
        ),
      );
      expect(adapter.callCount, 1);
    });

    test('aborts retry loop when CancelToken is cancelled during delay',
        () async {
      final cancelToken = CancelToken();
      final sessionDio = SessionDio(
        cookieJar: CampusCookieJar(),
        detectSessionExpiry: false,
        retryDelayFn: (delay, {cancelToken}) async {
          cancelToken?.cancel('user left');
        },
      );
      final dio = sessionDio.dio;
      final adapter = _ScriptedAdapter(
        (options, index) async => _textResponse('err', statusCode: 503),
      );
      dio.httpClientAdapter = adapter;

      await expectLater(
        () => dio.get<String>(
          'https://example.edu.cn/data',
          cancelToken: cancelToken,
        ),
        throwsA(
          isA<DioException>().having(
            (e) => e.type,
            'type',
            DioExceptionType.cancel,
          ),
        ),
      );
      expect(adapter.callCount, 1);
    });
  });

  group('CampusHttpClient retry', () {
    test('retries GET on connectionError and 503', () async {
      final dio = Dio(BaseOptions(validateStatus: (_) => true));
      final adapter = _ScriptedAdapter((options, index) async {
        if (index == 0) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          );
        }
        if (index == 1) {
          return _textResponse('unavailable', statusCode: 503);
        }
        return _textResponse('hello', statusCode: 200);
      });
      dio.httpClientAdapter = adapter;

      final client = CampusHttpClient(
        dio: dio,
        retryDelayFn: _noDelay,
      );
      final response =
          await client.get(Uri.parse('https://example.edu.cn/hello'));
      expect(response.statusCode, 200);
      expect(response.body, 'hello');
      expect(adapter.callCount, 3);
    });

    test('does not retry postForm by default, retries with idempotentRead',
        () async {
      final dio = Dio(BaseOptions(validateStatus: (_) => true));
      final adapter = _ScriptedAdapter((options, index) async {
        if (index == 0) return _textResponse('err', statusCode: 503);
        return _textResponse('ok', statusCode: 200);
      });
      dio.httpClientAdapter = adapter;

      final client = CampusHttpClient(dio: dio, retryDelayFn: _noDelay);
      final resp1 = await client.postForm(
        Uri.parse('https://example.edu.cn/submit'),
        const {'a': '1'},
      );
      expect(resp1.statusCode, 503);
      expect(adapter.callCount, 1);

      adapter.callCount = 0;
      final resp2 = await client.postForm(
        Uri.parse('https://example.edu.cn/query'),
        const {'a': '1'},
        retryPolicy: HttpRetryPolicy.idempotentRead,
      );
      expect(resp2.statusCode, 200);
      expect(resp2.body, 'ok');
      expect(adapter.callCount, 2);
    });
  });

  group('ServerApiClient retry', () {
    test('retries GET and getBytes on transient errors', () async {
      final dio = Dio(
        BaseOptions(
          baseUrl: 'https://api.example.test',
          validateStatus: (_) => true,
        ),
      );
      final adapter = _ScriptedAdapter((options, index) async {
        if (index == 0) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          );
        }
        return _jsonResponse({'ok': true, 'data': {'value': 42}});
      });
      dio.httpClientAdapter = adapter;

      final client = ServerApiClient(
        baseUrl: 'https://api.example.test',
        dio: dio,
        retryDelayFn: _noDelay,
      );

      final data = await client.get<Map<String, dynamic>>('/api/test');
      expect(data['value'], 42);
      expect(adapter.callCount, 2);

      final bytesAdapter = _ScriptedAdapter((options, index) async {
        if (index == 0) return _textResponse('err', statusCode: 502);
        return ResponseBody.fromBytes(const <int>[1, 2, 3], 200);
      });
      dio.httpClientAdapter = bytesAdapter;

      final bytes = await client.getBytes('/api/file');
      expect(bytes, const <int>[1, 2, 3]);
      expect(bytesAdapter.callCount, 2);
    });

    test('does not retry server business errors or default POST', () async {
      final dio = Dio(
        BaseOptions(
          baseUrl: 'https://api.example.test',
          validateStatus: (_) => true,
        ),
      );
      final businessErrAdapter = _ScriptedAdapter(
        (options, index) async => _jsonResponse(
          {
            'ok': false,
            'error': {'code': 'session_expired', 'message': 'expired'},
          },
          statusCode: 401,
        ),
      );
      dio.httpClientAdapter = businessErrAdapter;

      final client = ServerApiClient(
        baseUrl: 'https://api.example.test',
        dio: dio,
        retryDelayFn: _noDelay,
      );

      await expectLater(
        () => client.get<Map<String, dynamic>>('/api/protected'),
        throwsA(isA<SessionExpiredException>()),
      );
      expect(businessErrAdapter.callCount, 1);

      final postAdapter = _ScriptedAdapter(
        (options, index) async => _textResponse('err', statusCode: 503),
      );
      dio.httpClientAdapter = postAdapter;

      await expectLater(
        () => client.post<Map<String, dynamic>>('/api/mutate', data: const {}),
        throwsA(isA<NetworkFailureException>()),
      );
      expect(postAdapter.callCount, 1);
    });
  });
}
