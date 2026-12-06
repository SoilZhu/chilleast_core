import 'dart:convert';
import 'dart:typed_data';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:cookie_jar/cookie_jar.dart' show Cookie;
import 'package:dio/dio.dart';
import 'package:test/test.dart';

/// 最小 [HttpClientAdapter] 假实现：按请求顺序返回预设响应，并记录收到的
/// 请求头，用于断言 Cookie 是否真正被携带。
class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.responses);

  final List<ResponseBody Function(RequestOptions)> responses;
  final List<RequestOptions> requests = <RequestOptions>[];
  int _index = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final index = _index.clamp(0, responses.length - 1);
    _index++;
    return responses[index](options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(
  Map<String, Object?> body, {
  int status = 200,
  Map<String, List<String>>? headers,
}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      ...?headers,
    },
  );
}

ResponseBody _html(String body, {int status = 200}) {
  return ResponseBody.fromString(
    body,
    status,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>['text/html'],
    },
  );
}

class _CountingRenewer implements SessionRenewer {
  int calls = 0;

  @override
  Future<void> renewSession() async {
    calls++;
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }
}

/// 复刻 `--offline` 无凭据时 `ensureAuthenticated(force: true)` 的行为。
class _FailingRenewer implements SessionRenewer {
  @override
  Future<void> renewSession() async {
    throw const AuthorizationException('缺少登录凭据，请先登录', 'missing_credentials');
  }
}

void main() {
  group('JarBackedCookieStore', () {
    test('saves Set-Cookie into CampusCookieJar and reloads it', () async {
      final jar = CampusCookieJar();
      final store = JarBackedCookieStore(jar);
      final uri = Uri.parse('https://xgxt.hunau.edu.cn/index');

      await store.saveFromResponse(uri, <Cookie>[
        Cookie('SESSION', 'abc')
          ..path = '/'
          ..domain = 'xgxt.hunau.edu.cn',
      ]);

      expect(jar.cookieHeaderFor(uri), contains('SESSION=abc'));

      final loaded = await store.loadForRequest(uri);
      expect(loaded.map((c) => c.name), contains('SESSION'));
    });

    test('host-only cookies are not sent to sibling subdomains', () async {
      final jar = CampusCookieJar();
      jar.setCookies(<CampusCookie>[
        const CampusCookie(
          name: 'TGC',
          value: 'host-only',
          domain: 'sso.hunau.edu.cn',
          path: '/',
          hostOnly: true,
        ),
        const CampusCookie(
          name: 'SHARED',
          value: 'domain-wide',
          domain: 'hunau.edu.cn',
          path: '/',
          hostOnly: false,
        ),
      ]);

      expect(
        jar.cookieHeaderFor(Uri.parse('https://sso.hunau.edu.cn/cas/login')),
        contains('TGC=host-only'),
      );
      final other = jar.cookieHeaderFor(
        Uri.parse('https://xgxt.hunau.edu.cn/index'),
      );
      expect(other, isNot(contains('TGC')));
      expect(other, contains('SHARED=domain-wide'));
    });

    test('deleteAll clears the underlying jar', () async {
      final jar = CampusCookieJar();
      jar.setCookies(<CampusCookie>[
        const CampusCookie(
          name: 'A',
          value: '1',
          domain: 'a.hunau.edu.cn',
          path: '/',
          hostOnly: true,
        ),
      ]);
      final store = JarBackedCookieStore(jar);
      await store.deleteAll();
      expect(jar.isEmpty, isTrue);
    });
  });

  group('SessionDio', () {
    test('rejects raw CampusHttpClient.dio as a session carrier', () {
      // 回归保护：裸 Dio 不带 Cookie 拦截器，网关用它必然掉登录。
      // 注意 DIO 自带的 ImplyContentTypeInterceptor 不算 Cookie 能力。
      final raw = CampusHttpClient().dio;
      final hasCookieInterceptor = raw.interceptors.any(
        (i) => i.runtimeType.toString().contains('CookieManager'),
      );
      expect(hasCookieInterceptor, isFalse);
    });

    test('attaches cookies from jar and absorbs new Set-Cookie', () async {
      final jar = CampusCookieJar();
      jar.setCookies(<CampusCookie>[
        const CampusCookie(
          name: 'SESSION',
          value: 'old',
          domain: 'xgxt.hunau.edu.cn',
          path: '/',
          hostOnly: true,
        ),
      ]);

      final adapter = _RecordingAdapter(<ResponseBody Function(RequestOptions)>[
        (options) => _json(
              <String, Object?>{'ok': true},
              headers: <String, List<String>>{
                'set-cookie': <String>['SESSION=new; Path=/'],
              },
            ),
      ]);

      final session = SessionDio(cookieJar: jar, detectSessionExpiry: false);
      session.dio.httpClientAdapter = adapter;

      await session.dio.get<dynamic>('https://xgxt.hunau.edu.cn/api/x');

      final sentCookie = adapter.requests.single.headers['Cookie'] ??
          adapter.requests.single.headers['cookie'];
      expect(sentCookie, contains('SESSION=old'));
      expect(jar.cookieHeaderFor(Uri.parse('https://xgxt.hunau.edu.cn/')),
          contains('SESSION=new'));
    });

    test('keeps validateStatus permissive so gateways self-classify',
        () async {
      final adapter = _RecordingAdapter(<ResponseBody Function(RequestOptions)>[
        (options) => _json(<String, Object?>{'error': 'expired'}, status: 401),
      ]);
      final session = SessionDio(
        cookieJar: CampusCookieJar(),
        detectSessionExpiry: false,
      );
      session.dio.httpClientAdapter = adapter;

      final response =
          await session.dio.get<dynamic>('https://xgxt.hunau.edu.cn/api/x');
      // 关键：不抛 DioException，网关才能读到 401 自行判断。
      expect(response.statusCode, 401);
    });

    test('renews session once and replays the request on login page', () async {
      final adapter = _RecordingAdapter(<ResponseBody Function(RequestOptions)>[
        (options) => _html(
              '<html><body><form id="casLoginForm">统一身份认证</form></body></html>',
            ),
        (options) => _json(<String, Object?>{'ok': true, 'data': 'timetable'}),
      ]);
      final renewer = _CountingRenewer();
      var persistCount = 0;

      final session = SessionDio(cookieJar: CampusCookieJar())
        ..attach(
          renewer: renewer,
          onPersist: () async => persistCount++,
        );
      session.dio.httpClientAdapter = adapter;

      // 必须命中统一认证域，宽松匹配已被移除（见下方回归用例）。
      final response =
          await session.dio.get<dynamic>('https://cas.hunau.edu.cn/cas/login');

      expect(renewer.calls, 1);
      expect(persistCount, 1);
      expect(adapter.requests.length, 2);
      final replaysAsTimetable =
          jsonEncode(response.data).contains('timetable');
      expect(replaysAsTimetable, isTrue);
    });

    test(
      'BUG-1: 一卡通 OAuth 302 握手不被误判为会话过期',
      () async {
        // 回归：auth.chaoxing.com 的 302 Location 里带 "login"，
        // 旧实现用 contains('login') 会误触发强制重登，
        // 在 --offline 下抛 missing_credentials 打断 OAuth 握手。
        final adapter = _RecordingAdapter(<ResponseBody Function(RequestOptions)>[
          (options) => ResponseBody.fromString(
                '',
                302,
                headers: <String, List<String>>{
                  'location': <String>[
                    'https://auth.chaoxing.com/login?redirect=fin-serv',
                  ],
                },
              ),
        ]);
        final renewer = _CountingRenewer();
        final session = SessionDio(cookieJar: CampusCookieJar())
          ..attach(renewer: renewer, onPersist: () async {});
        session.dio.httpClientAdapter = adapter;

        final response = await session.dio.get<dynamic>(
          'https://auth.chaoxing.com/connect/oauth2/authorize',
          options: Options(
            followRedirects: false,
            maxRedirects: 0,
            responseType: ResponseType.plain,
          ),
        );

        expect(renewer.calls, 0, reason: '手动握手的 302 不应触发重登');
        expect(response.statusCode, 302);
        expect(adapter.requests.length, 1);
      },
    );

    test('BUG-1: 手动重定向请求整体跳过重登保护', () async {
      final adapter = _RecordingAdapter(<ResponseBody Function(RequestOptions)>[
        (options) => ResponseBody.fromString(
              '',
              302,
              headers: <String, List<String>>{
                'location': <String>['https://cas.hunau.edu.cn/cas/login'],
              },
            ),
      ]);
      final renewer = _CountingRenewer();
      final session = SessionDio(cookieJar: CampusCookieJar())
        ..attach(renewer: renewer, onPersist: () async {});
      session.dio.httpClientAdapter = adapter;

      final response = await session.dio.get<dynamic>(
        'https://fin-serv.hunau.edu.cn/homecx/openCXOAuthPage',
        options: Options(followRedirects: false, maxRedirects: 0),
      );

      expect(renewer.calls, 0);
      expect(response.statusCode, 302);
    });

    test('重登后仍是登录页时不递归重放（只重登一次）', () async {
      // 回归：重放请求复用同一拦截器链，若它再次命中登录页特征，
      // 旧实现会 renew -> replay -> renew -> ... 无限递归直到超时
      // （实测 30s 内触发 1700+ 次重登，对统一认证是灾难性的频控冲击）。
      final adapter = _RecordingAdapter(<ResponseBody Function(RequestOptions)>[
        (options) => _html('<html><form id="casLoginForm"></form></html>'),
        (options) => _html('<html><form id="casLoginForm"></form></html>'),
      ]);
      final renewer = _CountingRenewer();
      var persistCount = 0;

      final session = SessionDio(cookieJar: CampusCookieJar())
        ..attach(
          renewer: renewer,
          onPersist: () async => persistCount++,
        );
      session.dio.httpClientAdapter = adapter;

      final response = await session.dio
          .get<dynamic>('https://cas.hunau.edu.cn/cas/login')
          .timeout(const Duration(seconds: 10));

      expect(renewer.calls, 1, reason: '重登必须只发生一次');
      expect(adapter.requests.length, 2, reason: '首跳 + 一次重放，不得继续递归');
      expect(persistCount, 1);
      // 放弃后把登录页原样交给网关，由其抛 SessionExpiredException。
      expect(response.data, isA<String>());
    });

    test('重登失败时抛出携带原始错误码的 DioException', () async {
      final adapter = _RecordingAdapter(<ResponseBody Function(RequestOptions)>[
        (options) => _html('<html>id="casLoginForm"</html>'),
      ]);
      final session = SessionDio(cookieJar: CampusCookieJar())
        ..attach(renewer: _FailingRenewer(), onPersist: () async {});
      session.dio.httpClientAdapter = adapter;

      await expectLater(
        session.dio.get<dynamic>('https://cas.hunau.edu.cn/cas/login'),
        throwsA(
          isA<DioException>().having(
            (e) => (e.error as CampusException?)?.code,
            'error.code',
            'missing_credentials',
          ),
        ),
      );
    });

    test('does not replay when no renewer is configured', () async {
      final adapter = _RecordingAdapter(<ResponseBody Function(RequestOptions)>[
        (options) => _html('<html>cas/login</html>'),
      ]);
      final session = SessionDio(cookieJar: CampusCookieJar());
      session.dio.httpClientAdapter = adapter;

      final response =
          await session.dio.get<dynamic>('https://cas.hunau.edu.cn/cas/login');
      expect(adapter.requests.length, 1);
      expect(response.statusCode, 200);
    });

    test('looksLikeLoginPage only matches unified auth hosts', () {
      Response<dynamic> make(
        String body, {
        String uri = 'https://cas.hunau.edu.cn/cas/login',
        int status = 200,
        Map<String, List<String>>? headers,
      }) =>
          Response<dynamic>(
            requestOptions: RequestOptions(path: uri),
            data: body,
            statusCode: status,
            headers: headers == null ? null : Headers.fromMap(headers),
          );

      // 统一认证域上的 CAS 登录页 → 命中。
      expect(
        SessionDio.looksLikeLoginPage(
          make('<html><form id="casLoginForm"></form></html>'),
        ),
        isTrue,
      );
      // 认证域上的 CAS 表单标识 → 命中。
      expect(
        SessionDio.looksLikeLoginPage(make('name="execution" value="e1"')),
        isTrue,
      );
      // 普通业务响应 → 不命中。
      expect(
        SessionDio.looksLikeLoginPage(
          make('{"ok":true,"data":[]}', uri: 'https://ydjwxt.hunau.edu.cn/x'),
        ),
        isFalse,
      );
      // 非认证域但正文含 CAS 表单标识 → 不命中（避免误杀）。
      expect(
        SessionDio.looksLikeLoginPage(
          make('name="execution"', uri: 'https://auth.chaoxing.com/login'),
        ),
        isFalse,
      );
      // 认证域下的**正常 JSON 接口** → 不命中。
      // 回归：早期实现 "URI 命中登录入口即算掉线"，把统一认证域名下返回
      // JSON 的接口成功响应判成登录页，进而重登后再"掉线"，抖动不止。
      expect(
        SessionDio.looksLikeLoginPage(
          make('{"ok":true,"data":"timetable"}'),
        ),
        isFalse,
        reason: '仅凭 URI 落在认证域登录路径，不足以判定会话过期',
      );
    });

    test('looksLikeLoginPage ignores non-auth 302 locations', () {
      Response<dynamic> redirect(String location, String from) =>
          Response<dynamic>(
            requestOptions: RequestOptions(path: from),
            statusCode: 302,
            headers: Headers.fromMap(<String, List<String>>{
              'location': <String>[location],
            }),
          );

      // 超星 OAuth 的 login 跳转 → 不命中。
      expect(
        SessionDio.looksLikeLoginPage(
          redirect(
            'https://auth.chaoxing.com/login?redirect=x',
            'https://auth.chaoxing.com/connect/oauth2/authorize',
          ),
        ),
        isFalse,
      );
      // 指向 CAS 登录 → 命中。
      expect(
        SessionDio.looksLikeLoginPage(
          redirect(
            'https://cas.hunau.edu.cn/cas/login?service=x',
            'https://ydjwxt.hunau.edu.cn/api',
          ),
        ),
        isTrue,
      );
    });
  });

  group('TieredCredentialSource', () {
    const creds = CampusCredentials(username: 'u1', password: 'p1');

    test('CLI wins over environment and keyring', () async {
      final resolved = await TieredCredentialSource(
        cli: creds,
        environment: const <String, String>{
          TieredCredentialSource.envUsernameKey: 'env-user',
          TieredCredentialSource.envPasswordKey: 'env-pass',
        },
      ).resolve();
      expect(resolved?.source, CredentialSource.cli);
      expect(resolved?.credentials.username, 'u1');
    });

    test('falls back to environment when CLI is absent', () async {
      final resolved = await TieredCredentialSource(
        environment: const <String, String>{
          TieredCredentialSource.envUsernameKey: 'env-user',
          TieredCredentialSource.envPasswordKey: 'env-pass',
        },
      ).resolve();
      expect(resolved?.source, CredentialSource.environment);
      expect(resolved?.credentials.username, 'env-user');
    });

    test('returns null when nothing is configured', () async {
      final resolved = await TieredCredentialSource(
        environment: const <String, String>{},
      ).resolve();
      expect(resolved, isNull);
    });

    test('ReadOnlyCredentialStore ignores writes', () async {
      final store = ReadOnlyCredentialStore(creds);
      await store.saveCredentials(
        const CampusCredentials(username: 'x', password: 'y'),
      );
      expect((await store.readCredentials())?.username, 'u1');
      await store.clearCredentials();
      expect(await store.readCredentials(), isNotNull);
    });
  });

  group('CampusApi', () {
    test('lazily builds gateways sharing one cookie jar', () {
      final store = InMemoryKeyValueStore();
      final api = CampusApi(
        keyValueStore: store,
        authGateway: _NoopAuthGateway(),
      );

      expect(api.sessionDio.cookieJar, same(api.cookieJar));
      // 构造不触发网络：网关仅在访问时创建。
      expect(api.electricitySessionDelegate.openid, isNull);
    });

    test('组合根不得用浏览器 UA 覆盖网关专属的超星 UA', () async {
      // 回归：CampusApi 曾统一传 `userAgent: _dioOptions.userAgent`
      // （普通 Chrome UA），把 6 个网关的 `defaultUserAgent`
      // （ChaoXingStudy_...）全部覆盖掉，导致 fin-serv / auth.chaoxing.com
      // 拒绝握手，/api/campus/card 报 forbidden。
      final seenUas = <String>[];
      final api = CampusApi(
        keyValueStore: InMemoryKeyValueStore(),
        authGateway: _NoopAuthGateway(),
      );
      api.sessionDio.dio.httpClientAdapter = _RecordingAdapter(
        <ResponseBody Function(RequestOptions)>[
          (options) {
            seenUas.add(options.headers['User-Agent'] as String? ?? '');
            return ResponseBody.fromString(
              '',
              302,
              headers: <String, List<String>>{
                'location': <String>[
                  'http://fin-serv.hunau.edu.cn/homecx/openCXOAuthPage?code=x',
                ],
              },
            );
          },
        ],
      );

      await (api.campusCard as CampusCardGatewayImpl).authenticate();

      expect(seenUas, isNotEmpty);
      expect(
        seenUas.first,
        contains('ChaoXingStudy'),
        reason: '一卡通握手必须带超星学习通 UA',
      );
      // SessionDio 的默认 UA 不该出现在网关请求里。
      expect(seenUas.first, isNot(equals(api.dioOptions.userAgent)));
    });

    test('logout clears persisted session but keeps credentials contract',
        () async {
      final store = InMemoryKeyValueStore();
      final api = CampusApi(
        keyValueStore: store,
        authGateway: _NoopAuthGateway(),
        credentialStore: ReadOnlyCredentialStore(
          const CampusCredentials(username: 'u', password: 'p'),
        ),
      );
      api.cookieJar.setCookies(<CampusCookie>[
        const CampusCookie(
          name: 'TGC',
          value: 'v',
          domain: 'sso.hunau.edu.cn',
          path: '/',
          hostOnly: true,
        ),
      ]);
      await api.sessionManager.persistCookies();
      expect(
        await store.getString(CampusSessionManager.defaultCookieStorageKey),
        isNotNull,
      );

      await api.logout();
      expect(api.cookieJar.isEmpty, isTrue);
      expect(
        await store.getString(CampusSessionManager.defaultCookieStorageKey),
        isNull,
      );
    });
  });
}

class _NoopAuthGateway implements AuthGateway {
  @override
  Future<AuthLoginResult> login(
    String username,
    String password, {
    CampusCookieJar? targetJar,
    void Function(String message)? onProgress,
  }) async {
    throw UnimplementedError();
  }

  @override
  Future<bool> verifySsoSession(CampusHttpClient client) async => false;

  @override
  Future<void> exchangeCasTicket(
    CampusHttpClient client, {
    required Uri serviceUri,
    required String expectedHost,
    String? sessionCookieName,
    List<String> upgradeInsecureHosts = const <String>[],
    Uri? referer,
    int maxHops = 10,
  }) async {}

  @override
  Future<String> fetchYdjwxtToken(
    CampusHttpClient client, {
    Uri? oauthUri,
  }) async {
    throw UnimplementedError();
  }
}
