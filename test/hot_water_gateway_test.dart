import 'dart:convert';
import 'dart:typed_data';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

class _FakeSessionDelegate implements ElectricitySessionDelegate {
  _FakeSessionDelegate({this.initialOpenId = 'openid-1'});

  String? initialOpenId;
  int forceCalls = 0;

  @override
  String? get openid => initialOpenId;

  @override
  String? get idserial => '20240001';

  @override
  Future<String?> ensureAuthenticated({bool force = false}) async {
    if (force) {
      forceCalls++;
      initialOpenId = 'openid-refreshed';
    }
    return initialOpenId;
  }
}

ResponseBody _jsonBody(Object payload, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(payload),
    statusCode,
    headers: {
      'content-type': ['application/json; charset=utf-8'],
    },
  );
}

void main() {
  group('HotWaterGatewayImpl', () {
    test('start sends form payload with openid & referer and parses result',
        () async {
      late RequestOptions captured;
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) async {
          captured = options;
          return _jsonBody({
            'success': true,
            'resultData': {
              'returncode': 'SUCCESS',
              'poscode': '104121',
              'posname': '10栋412室',
            },
          });
        });

      final gateway = HotWaterGatewayImpl(
        dio: dio,
        sessionDelegate: _FakeSessionDelegate(),
      );

      final result = await gateway.start('104121');
      expect(result.poscode, '104121');
      expect(result.posname, '10栋412室');
      expect(captured.path, endsWith('/boiling/termcodeOpenValve'));
      expect(
        captured.headers['Referer'],
        'https://fin-serv.hunau.edu.cn/waterpage/waterHomePage?openid=openid-1',
      );
      expect(captured.data, {'openid': 'openid-1', 'poscode': '104121'});
    });

    test('start retries once when upstream reports openid expired', () async {
      var attempt = 0;
      final delegate = _FakeSessionDelegate();
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) async {
          attempt++;
          if (attempt == 1) {
            return _jsonBody({
              'success': false,
              'message': 'openid无效，请重新进入',
            });
          }
          return _jsonBody({
            'success': true,
            'resultData': {
              'returncode': 'SUCCESS',
              'poscode': '104121',
              'posname': '10栋412室',
            },
          });
        });

      final gateway = HotWaterGatewayImpl(
        dio: dio,
        sessionDelegate: delegate,
      );

      final result = await gateway.start('104121');
      expect(attempt, 2);
      expect(delegate.forceCalls, 1);
      expect(result.posname, '10栋412室');
    });

    test('start throws SessionExpiredException if retry still looks expired',
        () async {
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) async {
          return _jsonBody({
            'success': false,
            'message': '会话过期',
          });
        });

      final gateway = HotWaterGatewayImpl(
        dio: dio,
        sessionDelegate: _FakeSessionDelegate(),
      );

      await expectLater(
        () => gateway.start('104121'),
        throwsA(isA<SessionExpiredException>()),
      );
    });

    test('start throws AuthorizationException when openid is unavailable',
        () async {
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) async {
          fail('HTTP should not be called without openid');
        });

      final gateway = HotWaterGatewayImpl(
        dio: dio,
        sessionDelegate: _FakeSessionDelegate(initialOpenId: null),
      );

      await expectLater(
        () => gateway.start('104121'),
        throwsA(isA<AuthorizationException>()),
      );
    });

    test('start classifies busy / offline / unknown failures', () async {
      final cases = <({Map<String, dynamic> body, HotWaterValveError error})>[
        (
          body: {
            'success': true,
            'resultData': {'returncode': 'FAIL', 'cmdrecno': '9'},
          },
          error: HotWaterValveError.busy,
        ),
        (
          body: {
            'success': true,
            'resultData': {
              'returncode': 'FAIL',
              'cmdrecno': '-1',
              'returnmsg': '',
            },
          },
          error: HotWaterValveError.offline,
        ),
        (
          body: {
            'success': true,
            'resultData': {
              'returncode': 'FAIL',
              'returnmsg': '设备正在被其他人占用',
            },
          },
          error: HotWaterValveError.busy,
        ),
        (
          body: {
            'success': true,
            'resultData': {
              'returncode': 'FAIL',
              'returnmsg': '设备通讯超时',
            },
          },
          error: HotWaterValveError.offline,
        ),
        (
          body: {
            'success': true,
            'resultData': {
              'returncode': 'FAIL',
              'returnmsg': '余额不足',
            },
          },
          error: HotWaterValveError.unknown,
        ),
      ];

      for (final c in cases) {
        final dio = Dio()
          ..httpClientAdapter = _StubAdapter((_) async => _jsonBody(c.body));
        final gateway = HotWaterGatewayImpl(
          dio: dio,
          sessionDelegate: _FakeSessionDelegate(),
        );
        await expectLater(
          () => gateway.start('104121'),
          throwsA(
            isA<HotWaterValveException>()
                .having((e) => e.type, 'type', c.error),
          ),
        );
      }
    });

    test('stop succeeds when returncode is SUCCESS and throws otherwise',
        () async {
      final okDio = Dio()
        ..httpClientAdapter = _StubAdapter((options) async {
          expect(options.path, endsWith('/boiling/endUse'));
          return _jsonBody({
            'success': true,
            'resultData': {'returncode': 'SUCCESS'},
          });
        });
      final okGateway = HotWaterGatewayImpl(
        dio: okDio,
        sessionDelegate: _FakeSessionDelegate(),
      );
      await okGateway.stop('104121');

      final failDio = Dio()
        ..httpClientAdapter = _StubAdapter((_) async {
          return _jsonBody({
            'success': true,
            'resultData': {'returncode': 'FAIL', 'returnmsg': '未在用水'},
          });
        });
      final failGateway = HotWaterGatewayImpl(
        dio: failDio,
        sessionDelegate: _FakeSessionDelegate(),
      );
      await expectLater(
        () => failGateway.stop('104121'),
        throwsA(isA<CampusException>()),
      );
    });

    test('getRecords parses upstream record list', () async {
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) async {
          expect(options.path, endsWith('/bathroom/getUseWaterRecord'));
          return _jsonBody({
            'success': true,
            'resultData': {
              'returncode': 'SUCCESS',
              'data': [
                {
                  'poscode': '104121',
                  'begintimestr': '2026-12-13 21:05:12',
                  'sumtimestr': '00:08:32',
                  'txamtstr': '1.20',
                },
              ],
            },
          });
        });

      final gateway = HotWaterGatewayImpl(
        dio: dio,
        sessionDelegate: _FakeSessionDelegate(),
      );
      final records = await gateway.getRecords();
      expect(records, hasLength(1));
      expect(records.first.poscode, '104121');
      expect(records.first.beginTime, '2026-12-13 21:05:12');
      expect(records.first.duration, '00:08:32');
      expect(records.first.amount, '1.20');
    });
  });

  group('ServerCampusApi.hotWater', () {
    test('routes start / stop / getRecords to /api/campus/hot-water/*',
        () async {
      final requests = <RequestOptions>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://server.test'))
        ..httpClientAdapter = _StubAdapter((options) async {
          requests.add(options);
          if (options.path == '/api/campus/hot-water/start') {
            return _jsonBody({
              'ok': true,
              'data': {'poscode': '104121', 'posname': '10栋412室'},
            });
          }
          if (options.path == '/api/campus/hot-water/stop') {
            return _jsonBody({'ok': true, 'data': {'success': true}});
          }
          if (options.path == '/api/campus/hot-water/records') {
            return _jsonBody({
              'ok': true,
              'data': {
                'records': [
                  {
                    'poscode': '104121',
                    'beginTime': '2026-12-13 21:05:12',
                    'duration': '00:08:32',
                    'amount': '1.20',
                  },
                ],
              },
            });
          }
          return _jsonBody({'ok': false}, statusCode: 404);
        });

      final serverClient = ServerApiClient(
        baseUrl: 'https://server.test',
        keyValueStore: InMemoryKeyValueStore(),
        dio: dio,
      );
      final api = ServerCampusApi(
        serverClient: serverClient,
        keyValueStore: InMemoryKeyValueStore(),
      );

      final valve = await api.hotWater.start('104121');
      expect(valve.poscode, '104121');
      expect(valve.posname, '10栋412室');

      await api.hotWater.stop('104121');

      final records = await api.hotWater.getRecords();
      expect(records, hasLength(1));
      expect(records.first.amount, '1.20');

      expect(
        requests.map((r) => '${r.method} ${r.path}').toList(),
        [
          'POST /api/campus/hot-water/start',
          'POST /api/campus/hot-water/stop',
          'GET /api/campus/hot-water/records',
        ],
      );
    });
  });
}
