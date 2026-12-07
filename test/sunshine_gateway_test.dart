import 'dart:convert';
import 'dart:typed_data';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';
import 'package:fast_gbk/fast_gbk.dart';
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

ResponseBody _gbkBody(String text, {int statusCode = 200}) {
  final bytes = Uint8List.fromList(gbk.encode(text));
  return ResponseBody.fromBytes(
    bytes,
    statusCode,
    headers: {
      'content-type': ['text/html; charset=gb2312'],
    },
  );
}

void main() {
  group('SunshineParser & SunshineModels', () {
    test('encodeGbkForm encodes Chinese in GBK and drops emoji', () {
      final encoded = SunshineParser.encodeGbkForm({
        'title': '宿舍 漏水😀',
      });
      expect(encoded, startsWith('title='));
      expect(encoded, contains('+'));
      expect(encoded, isNot(contains('😀')));
      // '宿' in GBK is 0xCB 0xDE
      expect(encoded, contains('%CB%DE'));
    });

    test('extractSurname handles single and compound surnames', () {
      expect(SunshineTicketDetail.extractSurname('张三'), '张');
      expect(SunshineTicketDetail.extractSurname('欧阳修'), '欧阳');
      expect(SunshineTicketDetail.extractSurname(''), '');
    });

    test('SunshineIdentity.fromHtml extracts hidden form fields', () {
      const html = '''
        <form>
          <input id="h_CardCode" value="20230001" />
          <input id="UserName" value="张三" />
          <input id="telPhone" value="13800138000" />
          <input id="email" value="a@b.com" />
        </form>
      ''';
      final id = SunshineIdentity.fromHtml(html);
      expect(id, isNotNull);
      expect(id!.cardCode, '20230001');
      expect(id.name, '张三');
      expect(id.phone, '13800138000');
      expect(id.email, 'a@b.com');
    });
  });

  group('SunshineGatewayImpl', () {
    test('fetches statistics, letters, detail, form, and submits GBK form',
        () async {
      var formCalls = 0;
      String? lastSubmitBody;

      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        final uri = options.uri;
        if (uri.host == 'sso.hunau.edu.cn') {
          return ResponseBody.fromString('ok', 200);
        }
        if (uri.path == '/AJAX/index.ashx') {
          if (uri.queryParameters['AFlag'] == 'Statistics') {
            return _gbkBody(
                jsonEncode({'TCount': 100, 'ZCount': 10, 'YCount': 90}));
          }
          if (uri.queryParameters['AFlag'] == 'MySuggestion') {
            final body = options.data;
            expect(body, isA<Map>());
            expect((body as Map)['cardcode'], '20230001');
            expect(options.headers['Referer'], endsWith('/mysuggest.aspx'));
            return _gbkBody(jsonEncode({
              'total': 1,
              'rows': [
                {
                  'ID': '12793',
                  'CardCode': '20230001',
                  'Title': '数字化通知平台建议',
                  'LinkName': '张三',
                  'DepName': '校领导',
                  'CirDepName': '信息与网络中心',
                  'JieTime': '2026-11-17',
                  'WanTime': '2026-11-17',
                  'Status': '2',
                  'Content': '建议统一发布通知',
                  'Remark': '感谢您的宝贵建议',
                  'bTypeName': '建议',
                },
              ],
            }));
          }
          return _gbkBody(jsonEncode({
            'rows': [
              {
                'ID': '12',
                'Title': '图书馆空调',
                'CirDepName': '后勤处',
                'bTypeName': '建议',
                'AddTime': '2026-12-01 10:00:00',
                'Status': '2',
              },
            ],
          }));
        }
        if (uri.path == '/form.aspx') {
          formCalls++;
          if (formCalls == 1) {
            return ResponseBody.fromString('', 302);
          }
          return _gbkBody('''
            <input id="h_CardCode" value="20230001" />
            <input id="UserName" value="张三" />
            <input id="telPhone" value="13800000000" />
            <input id="email" value="test@hunau.edu.cn" />
          ''');
        }
        if (uri.path == '/AJAX/form.ashx') {
          if (uri.queryParameters['AFlag'] == 'insert') {
            lastSubmitBody = options.data?.toString();
            return _gbkBody('1');
          }
          final data = options.data;
          if (data is Map && data['AFlag'] == 'Detail') {
            return _gbkBody(jsonEncode({
              'rows': [
                {
                  'ID': '12',
                  'Title': '图书馆空调',
                  'LinkName': '欧阳修',
                  'DepName': '后勤处',
                  'CirDepName': '后勤处',
                  'Status': '2',
                  'Content': '请调低温度',
                  'Remark': '已处理',
                },
              ],
            }));
          }
          return _gbkBody(jsonEncode({
            'rows': [
              {'Company_code': 'D01', 'Company_name': '后勤保障处'},
            ],
          }));
        }
        return _gbkBody('not found', statusCode: 404);
      });

      final gateway = SunshineGatewayImpl(dio: dio);

      final stats = await gateway.fetchStatistics();
      expect(stats.total, '100');
      expect(stats.processing, '10');
      expect(stats.completed, '90');

      final letters = await gateway.fetchLetters();
      expect(letters, hasLength(1));
      expect(letters.first.title, '图书馆空调');

      final detail = await gateway.fetchTicketDetail('12');
      expect(detail.submitter, '欧阳');
      expect(detail.isCompleted, isTrue);

      final myTickets = await gateway.fetchMyTickets();
      expect(myTickets, hasLength(1));
      expect(myTickets.first.id, '12793');
      expect(myTickets.first.title, '数字化通知平台建议');
      expect(myTickets.first.submitter, '张');
      expect(myTickets.first.handlingDepartment, '信息与网络中心');
      expect(myTickets.first.content, '建议统一发布通知');
      expect(myTickets.first.remark, '感谢您的宝贵建议');
      expect(myTickets.first.isCompleted, isTrue);

      final form = await gateway.fetchForm();
      expect(form.identity.cardCode, '20230001');
      expect(form.departments, hasLength(1));

      final result = await gateway.submit(
        identity: form.identity,
        department: form.departments.first,
        type: '1',
        title: '测试标题',
        content: '测试内容',
        phone: '13800000000',
        email: 'test@hunau.edu.cn',
        finishTime: '2026-12-10',
      );
      expect(result, '1');
      expect(lastSubmitBody, contains('CardCode=20230001'));
    });

    test('fetchMyTickets returns empty list when upstream rows is empty',
        () async {
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        final uri = options.uri;
        if (uri.path == '/form.aspx') {
          return _gbkBody('''
            <input id="h_CardCode" value="20230002" />
            <input id="UserName" value="李四" />
          ''');
        }
        if (uri.path == '/AJAX/index.ashx' &&
            uri.queryParameters['AFlag'] == 'MySuggestion') {
          return _gbkBody(jsonEncode({'total': 0, 'rows': []}));
        }
        return _gbkBody('not found', statusCode: 404);
      });

      final gateway = SunshineGatewayImpl(dio: dio);
      final tickets = await gateway.fetchMyTickets();
      expect(tickets, isEmpty);
    });

    test('fetchCompletedLetters retries auth on 302 and parses paginated page',
        () async {
      var listCalls = 0;
      var ssoCalls = 0;
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        final uri = options.uri;
        if (uri.host == 'sso.hunau.edu.cn') {
          ssoCalls++;
          return ResponseBody.fromString('ok', 200);
        }
        if (uri.path == '/AJAX/form.ashx' &&
            uri.queryParameters['AFlag'] == 'SuggestList') {
          listCalls++;
          expect(uri.queryParameters['pageIndex'], '2');
          expect(uri.queryParameters['pageSize'], '20');
          expect(options.headers['Referer'], endsWith('/listsuggest.aspx'));
          if (listCalls == 1) {
            return ResponseBody.fromString('', 302);
          }
          return _gbkBody(jsonEncode({
            'total': 45,
            'rows': [
              {
                'Row': '21',
                'ID': '12795',
                'Status': '2',
                'AddTime': '2026/11/10 0:00:00',
                'CirDepName': '后勤保障中心',
                'Title': '单车雨棚建议',
                'bTypeName': '建议',
              },
            ],
          }));
        }
        return _gbkBody('not found', statusCode: 404);
      });

      final gateway = SunshineGatewayImpl(dio: dio);
      final page = await gateway.fetchCompletedLetters(pageIndex: 2, pageSize: 20);
      expect(ssoCalls, 1);
      expect(listCalls, 2);
      expect(page.total, 45);
      expect(page.pageIndex, 2);
      expect(page.pageSize, 20);
      expect(page.hasMore, isTrue);
      expect(page.items, hasLength(1));
      expect(page.items.first.id, '12795');
      expect(page.items.first.statusLabel, '已办结');
    });
  });
}
