import 'dart:convert';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:test/test.dart';

void main() {
  group('Ehall models parsing', () {
    test('parses service item internal vs external link', () {
      final external = EhallServiceItem.fromJson({
        'id': 'svc-ext',
        'display_name': ' Undergraduate Leave ',
        'service_form': {'name': '外部链接'},
        'link_pc': 'https://example.edu.cn/pc',
        'link_wechat': 'https://example.edu.cn/mobile',
        'serviceclassify': {'id': 'cat-1', 'display_name': '本科生事务'},
        'responsible_department': {'id': 'dep-1', 'display_name': '学工部'},
      });
      expect(external.isExternalLink, isTrue);
      expect(external.displayName, 'Undergraduate Leave');
      expect(external.externalUrl, 'https://example.edu.cn/mobile');
      expect(external.classifyId, 'cat-1');
      expect(external.departmentName, '学工部');

      final internal = EhallServiceItem.fromJson({
        'id': 'svc-int',
        'display_name': '电子邮箱申请',
        'service_form': {'name': '服务流程'},
      });
      expect(internal.isExternalLink, isFalse);
      expect(internal.externalUrl, isEmpty);
    });

    test('parses index count', () {
      final count = EhallIndexCount.fromJson({
        'myLaunch': {'all': 3, 'inhand': 1, 'light': true},
      });
      expect(count.myLaunchAll, 3);
      expect(count.myLaunchInhand, 1);
      expect(count.light, isTrue);
    });

    test('parses paginated orders', () {
      final page = EhallGatewayImpl.parseOrderPage({
        'pageIndex': 1,
        'pageSize': 20,
        'totalPage': 2,
        'totalRecord': 25,
        'data': [
          {
            'id': 'ord-1',
            'type': 'type-1',
            'code': 'RE000000000001',
            'dynamic_title': '测试学生的申请',
            'flow_status': {'name': 'CLOSED', 'display_name': '已完成'},
            'service_catalog': {'id': 'svc-1', 'display_name': '电子邮箱申请'},
            'start_time': 1700000000000,
          },
        ],
      });
      expect(page.hasMore, isTrue);
      expect(page.totalRecord, 25);
      expect(page.data.single.code, 'RE000000000001');
      expect(page.data.single.flowStatusDisplayName, '已完成');
      expect(page.data.single.startTime, isNotNull);
    });

    test('parses constructData components and detects unsupported editors', () {
      final constructData = jsonEncode({
        'components': [
          {
            'id': 'c1',
            'name': 'title',
            'label': '标题',
            'editor': 'text',
            'dataType': 'STRING',
            'required': true,
          },
          {
            'id': 'c2',
            'name': 'detail',
            'label': '说明',
            'editor': 'textarea',
            'dataType': 'STRING',
            'validate': {'maxLength': 500},
          },
          {
            'id': 'c3',
            'name': 'custom_widget',
            'label': '未知控件',
            'editor': 'subtable',
            'hidden': false,
          },
        ],
      });
      final comps = EhallGatewayImpl.parseConstructDataComponents(constructData);
      expect(comps, hasLength(3));
      expect(comps[0].required, isTrue);
      expect(comps[1].maxLength, 500);
      expect(comps[2].isNativelySupported, isFalse);

      final formState = EhallDynamicFormState(
        serviceCatalogId: 'svc-1',
        hasPermission: true,
        formId: 'f-1',
        nodeId: 'n-1',
        recordId: 'r-1',
        recordType: 't-1',
        submitActionId: 'a-1',
        actions: const [],
        components: comps,
        triggers: const [],
        values: const {'title': 'old'},
        authUser: const {},
      );
      expect(formState.unsupportedVisibleComponents.single.name, 'custom_widget');

      final patch = EhallRulePatch.fromJson({
        'fields': [
          {'name': 'detail', 'hidden': true, 'readonly': true, 'required': false},
        ],
        'values': {'title': 'updated'},
      });
      final applied = formState.applyRulePatch(patch, comps, formState.values);
      expect(applied.components[1].hidden, isTrue);
      expect(applied.components[1].readonly, isTrue);
      expect(applied.values['title'], 'updated');
    });

    test('parses submit validation result', () {
      final ok = EhallGatewayImpl.parseSubmitResult({'state': true});
      expect(ok.success, isTrue);

      final err = EhallGatewayImpl.parseSubmitResult({
        'state': false,
        'validate': {
          'form': [
            {'message': '必填项未填写'},
          ],
          'fields': [
            {'display_name': '电话格式不正确'},
          ],
        },
      });
      expect(err.success, isFalse);
      expect(err.fieldErrors, ['必填项未填写', '电话格式不正确']);
    });
  });

  group('Ehall relationship parsing', () {
    test('parses constructData.relationship mappings cleanly', () {
      final raw = jsonEncode({
        'relationship': {
          'apply_user': {'yyrxm': 'display_name', 'bm': 'department'},
          'bm': <String, dynamic>{},
        },
      });
      final rel = EhallGatewayImpl.parseConstructDataRelationship(raw);
      expect(rel['apply_user'], {
        'yyrxm': 'display_name',
        'bm': 'department',
      });
      expect(rel.containsKey('bm'), isFalse);
    });
  });

  group('Relax stamp helper', () {
    test('RepairGatewayImpl.computeStamp returns deterministic md5+hex', () {
      final a = RepairGatewayImpl.computeStamp({'jsonrpc': '2.0'}, 1700000000000);
      final b = RepairGatewayImpl.computeStamp({'jsonrpc': '2.0'}, 1700000000000);
      expect(a, equals(b));
      expect(a.endsWith(1700000000000.toRadixString(16)), isTrue);
    });
  });
}
