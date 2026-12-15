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

ResponseBody _jsonRpc(dynamic result, {Map<String, dynamic>? error}) =>
    ResponseBody.fromString(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': '1',
        if (error != null) 'error': error else 'result': result,
      }),
      200,
      headers: {
        'content-type': ['application/json; charset=utf-8'],
      },
    );

void main() {
  group('RepairGatewayImpl', () {
    test('computeStamp matches MD5("jsonrpc: ...") + hex timestamp', () {
      final stamp = RepairGatewayImpl.computeStamp({'a': 1}, 16);
      expect(stamp.endsWith('10'), isTrue);
      expect(stamp.length, 34); // 32 hex md5 + '10'
    });

    test('authenticates, fetches orders, submits order, and uploads bytes',
        () async {
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        final uri = options.uri;
        if (uri.host == 'sso.hunau.edu.cn') {
          return ResponseBody.fromString('ok', 200);
        }
        final method = uri.queryParameters['p'] ?? uri.queryParameters['method'];
        switch (method) {
          case '/v2/login/isAuthenticated':
            return _jsonRpc({'id': 'u123', 'name': '20230001'});
          case '/v2/service/portal/workorderData/ongoingPage':
            return _jsonRpc({
              'data': [
                {
                  'id': 'ord1',
                  'code': 'BX2026001',
                  'dynamic_title': '水龙头漏水',
                  'wtmsh': '洗手间水龙头漏水',
                  'flow_status': {'id': 'PROCESSING', 'display_name': '处理中'},
                },
              ],
            });
          case '/v2/cmdb/ci/id':
            return _jsonRpc('inst1');
          case '/v2/workorder/serviceitem/card/getMobileCatalogById':
            return _jsonRpc({'ci_type': 'type1', 'form_rule_id': 'rule1'});
          case '/v2/workorder/view/form/getNotRelationOrderForm':
            return _jsonRpc({
              'fields': [
                {
                  'name': 'wtmsh',
                  'display_name': '问题描述',
                  'editor': 'textarea',
                  'required': true,
                },
              ],
              'data': {},
            });
          case '/v2/workorder/orderConfig/getNodeByServiceCatalog':
            return _jsonRpc('node1');
          case '/v2/workorder/action/list':
            return _jsonRpc([
              {
                'id': 'act_submit',
                'name': '提交',
                'display_name': '提交',
                'possessor': 'node1',
              },
            ]);
          case '/v2/workorder/action/executeWithValidate':
            return _jsonRpc({'state': true});
          case '/v2/file/upload':
            return ResponseBody.fromString(
              jsonEncode({
                'id': 'file1',
                'upload_file_name': 'photo.jpg',
              }),
              200,
              headers: {
                'content-type': ['application/json']
              },
            );
          case '/v2/cmdb/ci/create':
            return _jsonRpc('log1');
          case '/v2/cmdb/relation/create':
            return _jsonRpc(true);
        }
        return ResponseBody.fromString('not found', 404);
      });

      final gateway = RepairGatewayImpl(
        dio: dio,
        getUid: () => 'u123',
        getRealName: () => '张三',
        getUsername: () => '20230001',
      );

      final orders = await gateway.fetchOrders(ongoing: true);
      expect(orders, hasLength(1));
      expect(orders.first.code, 'BX2026001');
      expect(gateway.bxptUserId, 'u123');

      final session = await gateway.loadForm(RepairCatalogs.catalogs.first);
      expect(session.instanceId, 'inst1');
      expect(session.submitActionId, 'act_submit');

      final attachment = await gateway.uploadAttachment(
        session,
        const RepairField(
          name: 'scwttp',
          label: '图片',
          editor: 'upload',
          required: false,
          hidden: false,
          readonly: false,
        ),
        bytes: [1, 2, 3],
        fileName: 'photo.jpg',
      );
      expect(attachment.id, 'file1');
      expect(attachment.fileName, 'photo.jpg');

      final submitRes = await gateway.submit(session, {'wtmsh': '漏水'});
      expect(submitRes, 'ok');
    });

    test('retries once on 401 RPC error and re-establishes session', () async {
      var orderCalls = 0;
      var authCalls = 0;
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        final method = options.uri.queryParameters['p'];
        if (options.uri.host == 'sso.hunau.edu.cn') {
          return ResponseBody.fromString('ok', 200);
        }
        if (method == '/v2/login/isAuthenticated') {
          authCalls++;
          return _jsonRpc({'id': 'u123'});
        }
        if (method == '/v2/service/portal/workorderData/ongoingPage') {
          orderCalls++;
          if (orderCalls == 1) {
            return _jsonRpc(null, error: {'code': 401, 'message': '未登录'});
          }
          return _jsonRpc({'records': []});
        }
        return ResponseBody.fromString('not found', 404);
      });

      final gateway = RepairGatewayImpl(dio: dio);
      final orders = await gateway.fetchOrders(ongoing: true);
      expect(orders, isEmpty);
      expect(orderCalls, 2);
      expect(authCalls, 2);
    });

    test('references and lookup fetch all pages without 100-item truncation',
        () async {
      final requestedRefPages = <int>[];
      final requestedLookupPages = <int>[];
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        final method = options.uri.queryParameters['p'];
        if (method == '/v2/login/isAuthenticated') {
          return _jsonRpc({'id': 'u123', 'name': '20230001'});
        }
        final body = (options.data is String
            ? jsonDecode(options.data as String)
            : options.data) as Map<String, dynamic>;
        final params = body['params'] as List<dynamic>;

        if (method == '/v2/cmdb/ci/page') {
          final query = params[1] as Map<String, dynamic>;
          final pageIndex = query['pageIndex'] as int;
          requestedRefPages.add(pageIndex);
          if (pageIndex == 1) {
            return _jsonRpc({
              'pageIndex': 1,
              'pageSize': 100,
              'totalPage': 2,
              'totalRecord': 129,
              'data': [
                for (var i = 1; i <= 100; i++)
                  {'id': 'loc-$i', 'display_name': '地点$i'},
              ],
            });
          }
          return _jsonRpc({
            'pageIndex': 2,
            'pageSize': 100,
            'totalPage': 2,
            'totalRecord': 129,
            'data': [
              for (var i = 101; i <= 129; i++)
                {'id': 'loc-$i', 'display_name': '地点$i'},
            ],
          });
        }

        if (method == '/v2/cmdb/meta/lookup/page') {
          final query = params[0] as Map<String, dynamic>;
          final pageIndex = query['pageIndex'] as int;
          requestedLookupPages.add(pageIndex);
          if (pageIndex == 1) {
            return _jsonRpc({
              'pageIndex': 1,
              'pageSize': 100,
              'totalPage': 2,
              'data': [
                {'name': 'area_1', 'display_name': '区域1'},
              ],
            });
          }
          return _jsonRpc({
            'pageIndex': 2,
            'pageSize': 100,
            'totalPage': 2,
            'data': [
              {'name': 'area_2', 'display_name': '区域2'},
            ],
          });
        }

        return ResponseBody.fromString('not found', 404);
      });

      final gateway = RepairGatewayImpl(dio: dio);

      final refs =
          await gateway.references('f3fe4b2e-b6ef-11eb-ba50-273142cf377d');
      expect(requestedRefPages, [1, 2]);
      expect(refs, hasLength(129));
      expect(refs.first.label, '地点1');
      expect(refs.last.label, '地点129');

      final lookups =
          await gateway.lookup('0f04a876-b6ed-11eb-8b7a-3714bb8be307');
      expect(requestedLookupPages, [1, 2]);
      expect(lookups, hasLength(2));
      expect(lookups.last.label, '区域2');
    });
  });
}
