import 'dart:convert';
import 'dart:typed_data';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<Uri> requestedUris = [];
  final List<Map<String, dynamic>> requestedHeaders = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestedUris.add(options.uri);
    requestedHeaders.add(Map<String, dynamic>.from(options.headers));
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('WebVpnUrlCodec', () {
    final codec = WebVpnUrlCodec();

    test('shouldProxy includes *.hunau.edu.cn except sso and webvpn', () {
      expect(codec.shouldProxy(Uri.parse('https://portal.hunau.edu.cn/')), isTrue);
      expect(codec.shouldProxy(Uri.parse('http://xgxt.hunau.edu.cn/cas')), isTrue);
      expect(codec.shouldProxy(Uri.parse('https://hunau.edu.cn/news')), isTrue);
      expect(codec.shouldProxy(Uri.parse('https://sso.hunau.edu.cn/cas/login')), isFalse);
      expect(codec.shouldProxy(Uri.parse('https://webvpn.hunau.edu.cn/login')), isFalse);
      expect(codec.shouldProxy(Uri.parse('https://auth.chaoxing.com/')), isFalse);
    });

    test('encode and decode round-trip across schemes, ports, and query', () {
      final samples = [
        'https://portal.hunau.edu.cn/fusion/page/toWorkDesk?tab=1#top',
        'http://jwxt.hunau.edu.cn/jsxsd/',
        'https://gy.hunau.edu.cn:8443/wap/main?id=42',
        'https://fin-serv.hunau.edu.cn/pay',
      ];

      for (final raw in samples) {
        final original = Uri.parse(raw);
        final encoded = codec.encode(original);
        expect(encoded.host, equals('webvpn.hunau.edu.cn'));
        expect(codec.isWebVpnUri(encoded), isTrue);
        final decoded = codec.decode(encoded);
        expect(decoded.toString(), equals(original.toString()));
      }
    });

    test('encode leaves excluded hosts untouched', () {
      final sso = Uri.parse('https://sso.hunau.edu.cn/cas/login');
      expect(codec.encode(sso), equals(sso));
    });
  });

  group('CampusHttpClient WebVPN proxy', () {
    test('routes *.hunau.edu.cn via WebVPN, keeps sso direct, unwraps Location',
        () async {
      final controller = WebVpnProxyController(mode: CampusProxyMode.webvpn);
      final jar = CampusCookieJar();
      jar.absorbFromResponse(
        Uri.parse('https://webvpn.hunau.edu.cn/'),
        ['wengine_vpn_ticketwebvpn_hunau_edu_cn=fake-ticket-001; Path=/'],
      );

      final dio = Dio(BaseOptions(validateStatus: (_) => true));
      final adapter = _StubAdapter((options) async {
        final path = options.uri.path;
        if (options.uri.host == 'webvpn.hunau.edu.cn' &&
            path.endsWith('/cas')) {
          final encodedSso = controller.codec
              .encode(Uri.parse('https://sso.hunau.edu.cn/cas/login?service=https://xgxt.hunau.edu.cn/cas'));
          return ResponseBody.fromString(
            '',
            302,
            headers: {
              'location': [encodedSso.toString()],
            },
          );
        }
        return ResponseBody.fromString('ok', 200);
      });
      dio.httpClientAdapter = adapter;

      final client = CampusHttpClient(
        dio: dio,
        cookieJar: jar,
        proxyController: controller,
      );

      final res = await client.get(
        Uri.parse('https://xgxt.hunau.edu.cn/cas'),
        referer: Uri.parse('https://portal.hunau.edu.cn/fusion/'),
        followRedirects: false,
      );

      expect(adapter.requestedUris.single.host, equals('webvpn.hunau.edu.cn'));
      expect(
        adapter.requestedHeaders.single['Referer'],
        equals(
          controller.codec
              .encode(Uri.parse('https://portal.hunau.edu.cn/fusion/'))
              .toString(),
        ),
      );
      expect(
        res.headerValue('location'),
        equals(
          'https://sso.hunau.edu.cn/cas/login?service=https://xgxt.hunau.edu.cn/cas',
        ),
      );

      await client.get(Uri.parse('https://sso.hunau.edu.cn/cas/login'));
      expect(adapter.requestedUris.last.host, equals('sso.hunau.edu.cn'));
    });

    test('auto mode falls back to WebVPN on connectivity timeout', () async {
      final controller = WebVpnProxyController(mode: CampusProxyMode.auto);
      final jar = CampusCookieJar();
      var ticketEnsured = false;

      final dio = Dio(BaseOptions(validateStatus: (_) => true));
      final adapter = _StubAdapter((options) async {
        if (options.uri.host == 'xgxt.hunau.edu.cn') {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionTimeout,
          );
        }
        return ResponseBody.fromString(
          jsonEncode({'ok': true}),
          200,
          headers: {
            'content-type': ['application/json'],
          },
        );
      });
      dio.httpClientAdapter = adapter;

      final client = CampusHttpClient(
        dio: dio,
        cookieJar: jar,
        proxyController: controller,
        onEnsureWebVpnTicket: ({bool force = false}) async {
          ticketEnsured = true;
          jar.absorbFromResponse(
            Uri.parse('https://webvpn.hunau.edu.cn/'),
            ['wengine_vpn_ticketwebvpn_hunau_edu_cn=fake-ticket-002; Path=/'],
          );
        },
      );

      final res = await client.get(Uri.parse('https://xgxt.hunau.edu.cn/api'));
      expect(res.statusCode, equals(200));
      expect(res.finalUri.host, equals('xgxt.hunau.edu.cn'));
      expect(controller.isAutoFallbackActive, isTrue);
      expect(controller.autoFallbackHosts, contains('xgxt.hunau.edu.cn'));
      expect(ticketEnsured, isTrue);
      expect(adapter.requestedUris.first.host, equals('xgxt.hunau.edu.cn'));
      expect(adapter.requestedUris.last.host, equals('webvpn.hunau.edu.cn'));
    });

    test('auto mode fallback is scoped per host and its subdomains', () {
      final controller = WebVpnProxyController(mode: CampusProxyMode.auto);

      controller.activateAutoFallback(Uri.parse('https://jwxt.hunau.edu.cn/'));

      expect(
        controller.shouldProxy(Uri.parse('https://jwxt.hunau.edu.cn/jsxsd/')),
        isTrue,
      );
      expect(
        controller.shouldProxy(Uri.parse('https://sub.jwxt.hunau.edu.cn/api')),
        isTrue,
      );
      expect(
        controller.shouldProxy(Uri.parse('https://notjwxt.hunau.edu.cn/')),
        isFalse,
      );
      expect(
        controller.shouldProxy(Uri.parse('https://portal.hunau.edu.cn/')),
        isFalse,
      );
      expect(
        controller.canAutoFallback(Uri.parse('https://portal.hunau.edu.cn/')),
        isTrue,
      );
      expect(
        controller.canAutoFallback(Uri.parse('https://sub.jwxt.hunau.edu.cn/')),
        isFalse,
      );

      // Apex domain only matches itself and does not cascade to subdomains.
      controller.activateAutoFallback(Uri.parse('https://hunau.edu.cn/news'));
      expect(
        controller.shouldProxy(Uri.parse('https://hunau.edu.cn/index')),
        isTrue,
      );
      expect(
        controller.shouldProxy(Uri.parse('https://ehall.hunau.edu.cn/')),
        isFalse,
      );

      controller.resetAutoFallback();
      expect(controller.isAutoFallbackActive, isFalse);
      expect(controller.autoFallbackHosts, isEmpty);
      expect(
        controller.shouldProxy(Uri.parse('https://jwxt.hunau.edu.cn/')),
        isFalse,
      );
    });
  });

  group('SessionDio WebVPN proxy', () {
    test('rewrites request, attaches ticket cookie, and unwraps realUri',
        () async {
      final controller = WebVpnProxyController(mode: CampusProxyMode.webvpn);
      final jar = CampusCookieJar();
      jar.absorbFromResponse(
        Uri.parse('https://webvpn.hunau.edu.cn/'),
        ['wengine_vpn_ticketwebvpn_hunau_edu_cn=fake-ticket-003; Path=/'],
      );

      final sessionDio = SessionDio(
        cookieJar: jar,
        proxyController: controller,
        detectSessionExpiry: false,
      );
      final dio = sessionDio.dio;
      final adapter = _StubAdapter((options) async {
        return ResponseBody.fromString('{"status":"ok"}', 200);
      });
      dio.httpClientAdapter = adapter;

      final response = await dio.get<String>(
        'https://portal.hunau.edu.cn/fusion/personal/getUserInfo',
      );

      expect(response.statusCode, equals(200));
      expect(adapter.requestedUris.single.host, equals('webvpn.hunau.edu.cn'));
      expect(
        adapter.requestedHeaders.single['cookie'].toString(),
        contains('wengine_vpn_ticketwebvpn_hunau_edu_cn=fake-ticket-003'),
      );
      expect(response.realUri.host, equals('portal.hunau.edu.cn'));
    });

    test('auto mode falls back to WebVPN on SessionDio connectionTimeout',
        () async {
      final controller = WebVpnProxyController(mode: CampusProxyMode.auto);
      final jar = CampusCookieJar();

      final sessionDio = SessionDio(
        cookieJar: jar,
        proxyController: controller,
        detectSessionExpiry: false,
        onEnsureWebVpnTicket: ({bool force = false}) async {
          jar.absorbFromResponse(
            Uri.parse('https://webvpn.hunau.edu.cn/'),
            ['wengine_vpn_ticketwebvpn_hunau_edu_cn=fake-ticket-004; Path=/'],
          );
        },
      );
      final dio = sessionDio.dio;
      final adapter = _StubAdapter((options) async {
        if (options.uri.host == 'portal.hunau.edu.cn') {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionTimeout,
          );
        }
        return ResponseBody.fromString('ok', 200);
      });
      dio.httpClientAdapter = adapter;

      final response = await dio.get<String>(
        'https://portal.hunau.edu.cn/fusion/index',
      );
      expect(response.statusCode, equals(200));
      expect(controller.isAutoFallbackActive, isTrue);
      expect(adapter.requestedUris.first.host, equals('portal.hunau.edu.cn'));
      expect(adapter.requestedUris.last.host, equals('webvpn.hunau.edu.cn'));
    });
  });
}
