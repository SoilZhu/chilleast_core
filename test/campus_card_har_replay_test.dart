import 'dart:convert';
import 'dart:typed_data';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

/// 真实抓包回放：`chilleast/debug/付款码/finserv授权.har`
/// （`debug/付款码/finserv授权.har`，6 条 entry）。
///
/// 下面 5 跳的 URL 与 Location 是**逐字复制**的，未做任何简化——这点很重要，
/// 因为 `code`/`state` 等一次性参数参与 URL 相等性判断，一旦手写简化，
/// 自环检测就会失真，测试会变成"测我自己编的假数据"。
///
/// 链路上的两个陷阱：
/// 1. entry 1：`http://.../openCXOAuthPage` 的 Location **与自身完全相同**；
/// 2. entry 3：`http://.../openHomePage?openid=...` 的 Location 也与自身相同，
///    且 openid 在 http 这一跳就已出现，只有升级到 https 才返回 200。
///
/// 两处都必须靠 http→https 升级解开。
const String _oauthUrl =
    'http://fin-serv.hunau.edu.cn/homecx/openCXOAuthPage?urltype=1'
    '&appId=5f1cdbd2506748a8a1d7cbe737e40d32&appKey=8VT2Ov83Vv12M8ZC'
    '&uid=22073114&fidEnc=a915b52ee0aa18ad&mappId=4556968&formid=null'
    '&code=bE7BISsh&state=128516';

const String _homeUrl =
    'http://fin-serv.hunau.edu.cn/homeCX/openHomePage?openid='
    'FEA275B6280F7863C75FE57AFE4004386CD8065A797E3D462F924286B82B0C02245E9D0B4DF389D37A94891E99FC7217'
    '&usertype=2';

const String _expectedOpenId =
    'FEA275B6280F7863C75FE57AFE4004386CD8065A797E3D462F924286B82B0C02245E9D0B4DF389D37A94891E99FC7217';

/// 真实跳转表：请求 URL → (状态码, Location)。
final Map<String, ({int status, String? location})> _harTable = {
  // entry 0
  'https://auth.chaoxing.com/connect/oauth2/authorize?appid='
          '5f1cdbd2506748a8a1d7cbe737e40d32&redirect_uri=http%3A%2F%2Ffin-serv.hunau.edu.cn'
          '%2Fhomecx%2FopenCXOAuthPage%3Furltype%3D1%26appId%3D'
          '5f1cdbd2506748a8a1d7cbe737e40d32%26appKey%3D8VT2Ov83Vv12M8ZC%26uid%3D22073114'
          '%26fidEnc%3Da915b52ee0aa18ad%26mappId%3D4556968%26formid%3Dnull'
          '&response_type=code&scope=snsapi_base&state=128516':
      (status: 302, location: _oauthUrl),
  // entry 1（http 自环）
  _oauthUrl: (status: 302, location: _oauthUrl),
  // entry 2（https 正常下放）
  _oauthUrl.replaceFirst('http://', 'https://'): (
    status: 302,
    location: _homeUrl,
  ),
  // entry 3（http 自环）
  _homeUrl: (status: 302, location: _homeUrl),
  // entry 4（https 200）
  _homeUrl.replaceFirst('http://', 'https://'): (
    status: 200,
    location: null,
  ),
};

class _HarReplayAdapter implements HttpClientAdapter {
  final List<String> requests = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    requests.add(url);

    final step = _harTable[url];
    if (step == null) {
      // 抓包里没有的 URL —— 说明实现发出了不该发的请求。
      return ResponseBody.fromString(
        'unexpected url: $url',
        599,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['text/plain'],
        },
      );
    }
    if (step.location == null) {
      return ResponseBody.fromString(
        '<html><body>openHomePage ok</body></html>',
        step.status,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['text/html'],
        },
      );
    }
    return ResponseBody.fromString(
      '',
      step.status,
      headers: <String, List<String>>{'location': <String>[step.location!]},
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('真实 HAR 回放：一卡通授权链路', () {
    test('两处 http 自环都能靠 https 升级走通，最终拿到 openid', () async {
      final adapter = _HarReplayAdapter();
      final dio = Dio()..httpClientAdapter = adapter;

      final logs = <String>[];
      final gateway = CampusCardGatewayImpl(
        dio: dio,
        keyValueStore: InMemoryKeyValueStore(),
        logger: (level, message) => logs.add('${level.name}: $message'),
      );

      final openid = await gateway.authenticate();

      expect(
        openid,
        _expectedOpenId,
        reason: '应解析出抓包中的真实 openid。日志：\n${logs.join('\n')}',
      );

      // 1) 请求序列必须与真实抓包一致：
      //    http 先发一次（服务端据此绑定 code），随后才升级 https 重发。
      //    这是复刻浏览器行为的关键 —— 直接跳过 http 会让服务端拒绝 code，
      //    实测表现为 openCXOAuthPage 返回 200 + 13 字节提示页。
      final finServSteps = adapter.requests
          // 注意：auth.chaoxing.com 的 URL 里也含 "fin-serv"（在 redirect_uri
          // 参数中），因此必须按 host 过滤，不能按字符串包含。
          .where((u) => Uri.parse(u).host == 'fin-serv.hunau.edu.cn')
          .map((u) {
        final uri = Uri.parse(u);
        return '${uri.scheme}://${uri.path}';
      }).toList();

      expect(
        finServSteps,
        <String>[
          // http 先如实发一次 → 自环 → 升级 https 重发
          'http:///homecx/openCXOAuthPage',
          'https:///homecx/openCXOAuthPage',
          // openHomePage 同样先 http → 自环 → https
          'http:///homeCX/openHomePage',
          'https:///homeCX/openHomePage',
        ],
        reason: '请求序列应与真实抓包的 http→https 往返一致，'
            '实际：${adapter.requests}',
      );

      // 3) 全程不出现抓包之外的 URL。
      expect(
        adapter.requests.any((u) => !_harTable.containsKey(u)),
        isFalse,
        reason: '请求了抓包之外的 URL：${adapter.requests}',
      );
    });

    test('遇到自环且无法升级时立即止损，不空转 10 步', () async {
      var hits = 0;
      final dio = Dio()
        ..httpClientAdapter = _SelfLoopAdapter(onHit: () => hits++);

      final gateway = CampusCardGatewayImpl(
        dio: dio,
        keyValueStore: InMemoryKeyValueStore(),
        // 非 fin-serv 主机，不会触发升级 → 必然自环。
        authEntryUrl: 'https://auth.chaoxing.com/connect/oauth2/authorize',
      );

      final openid = await gateway.authenticate();
      expect(openid, isNull);
      expect(hits, lessThanOrEqualTo(2), reason: '自环应在最早的步数被发现');
    });
  });
}

/// 无论请求什么都返回指向自身的 302。
class _SelfLoopAdapter implements HttpClientAdapter {
  _SelfLoopAdapter({required this.onHit});

  final void Function() onHit;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    onHit();
    return ResponseBody.fromString(
      '',
      302,
      headers: <String, List<String>>{
        'location': <String>[options.uri.toString()],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

// 抑制未使用的 import 警告（jsonEncode 在将来扩展断言时会用到）。
// ignore: unused_element
String _unused() => jsonEncode(const <String, Object?>{});
