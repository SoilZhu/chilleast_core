import 'dart:convert';
import 'dart:typed_data';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      _handler(options);
}

ResponseBody _jsonBody(
  Map<String, dynamic> data, {
  List<String> setCookies = const [],
}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      if (setCookies.isNotEmpty) 'set-cookie': setCookies,
    },
  );
}

void main() {
  group('EhallRpcClient session handling', () {
    test('throws AuthorizationException when isAuthenticated fails after loginRelax',
        () async {
      var loginCalls = 0;
      final dio = Dio()
        ..httpClientAdapter = _ScriptedAdapter((options) async {
          if (options.uri.host == 'auth.chaoxing.com') {
            return ResponseBody.fromString(
              '',
              302,
              headers: {
                'location': [
                  'https://ehall.hunau.edu.cn/mobile/index.html?code=mock-code&state=1',
                ],
              },
            );
          }
          final body = options.data as Map<String, dynamic>;
          final method = body['method'] as String;
          if (method == '/v2/login/isAuthenticated') {
            return _jsonBody({'jsonrpc': '2.0', 'id': '1', 'result': null});
          }
          if (method == '/v2/mobile/access/userInfo/loginRelax') {
            loginCalls++;
            return _jsonBody(
              {
                'jsonrpc': '2.0',
                'id': '1',
                'result': {'id': 'u-1', 'name': 'Test'},
              },
              setCookies: const ['sid=abc; Path=/; HttpOnly'],
            );
          }
          fail('Unexpected RPC method: $method');
        });

      final client = EhallRpcClient(dio: dio);

      await expectLater(
        () => client.ensureSession(),
        throwsA(
          isA<AuthorizationException>()
              .having((e) => e.code, 'code', '401')
              .having((e) => e.message, 'message', contains('sid')),
        ),
      );
      expect(loginCalls, 1);

      // Session must remain unready so a retry re-attempts loginRelax.
      await expectLater(
        () => client.ensureSession(),
        throwsA(isA<AuthorizationException>()),
      );
      expect(loginCalls, 2);
    });

    test('invalidates session after unrecovered 401 so manual retry re-authenticates',
        () async {
      var loginCalls = 0;
      var ongoingCalls = 0;
      final dio = Dio()
        ..httpClientAdapter = _ScriptedAdapter((options) async {
          if (options.uri.host == 'auth.chaoxing.com') {
            return ResponseBody.fromString(
              '',
              302,
              headers: {
                'location': [
                  'https://ehall.hunau.edu.cn/mobile/index.html?code=mock-code&state=1',
                ],
              },
            );
          }
          final body = options.data as Map<String, dynamic>;
          final method = body['method'] as String;
          if (method == '/v2/login/isAuthenticated') {
            return _jsonBody({
              'jsonrpc': '2.0',
              'id': '1',
              'result': {'id': 'u-1', 'name': 'Test'},
            });
          }
          if (method == '/v2/mobile/access/userInfo/loginRelax') {
            loginCalls++;
            return _jsonBody({
              'jsonrpc': '2.0',
              'id': '1',
              'result': {'id': 'u-1', 'name': 'Test'},
            });
          }
          if (method == '/v2/service/portal/workorderData/ongoingPage') {
            ongoingCalls++;
            if (ongoingCalls <= 2) {
              return _jsonBody({
                'jsonrpc': '2.0',
                'id': '1',
                'error': {'code': 401, 'message': 'Login error'},
              });
            }
            return _jsonBody({
              'jsonrpc': '2.0',
              'id': '1',
              'result': {'data': <dynamic>[]},
            });
          }
          fail('Unexpected RPC method: $method');
        });

      final client = EhallRpcClient(dio: dio);

      // First call fails with 401, auto-retries once, still gets 401, then resets.
      await expectLater(
        () => client.rpc('/v2/service/portal/workorderData/ongoingPage', const []),
        throwsA(
          isA<CampusException>().having((e) => e.code, 'code', '401'),
        ),
      );
      expect(ongoingCalls, 2);

      // Manual retry re-establishes session (bypasses 5s window) and succeeds.
      final res = await client.rpc(
        '/v2/service/portal/workorderData/ongoingPage',
        const [],
      );
      expect(res, isA<Map<String, dynamic>>());
      expect(ongoingCalls, 3);
      expect(loginCalls, greaterThanOrEqualTo(1));
    });
  });
}
