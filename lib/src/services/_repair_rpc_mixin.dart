import 'package:meta/meta.dart';

import '../contracts/campus_exception.dart';
import '../contracts/repair_gateway.dart';
import '../models/repair_models.dart';
import '../parsers/repair_parser.dart';
import 'repair_catalogs.dart';

/// Shared BXPT JSON-RPC workflow implementation for direct and server repair
/// gateways.
mixin RepairRpcMixin implements RepairGateway {
  static const int _referencePageSize = 100;
  static const int _lookupPageSize = 100;
  static const int _maxChoicePages = 50;

  @protected
  Future<dynamic> invokeRepairRpc(String path, dynamic params);

  @protected
  String get repairUid;

  @protected
  String get repairRealName;

  @protected
  String get repairUsername;

  @protected
  Future<void> prepareRepairOrdersSession();

  @protected
  Future<void> prepareRepairFormSession();

  @protected
  Future<void> prepareDraftAttachmentsSession();

  @protected
  Future<void> prepareOrderDetailSession();

  @protected
  Future<void> prepareExecuteActionSession();

  @override
  Future<List<RepairOrder>> fetchOrders({
    required bool ongoing,
    bool isDraft = false,
    int pageIndex = 1,
    int pageSize = 10,
  }) async {
    await prepareRepairOrdersSession();
    final query = RepairParser.buildOrdersQuery(
      ongoing: ongoing,
      isDraft: isDraft,
      userId: repairUid,
      pageIndex: pageIndex,
      pageSize: pageSize,
    );
    final result = await invokeRepairRpc(query.method, query.params);
    return RepairParser.parseOrderList(result);
  }

  @override
  Future<RepairFormSession> loadForm(RepairCatalog catalog) async {
    await prepareRepairFormSession();
    final instanceId =
        await invokeRepairRpc('/v2/cmdb/ci/id', const <dynamic>[]);
    final detail = await invokeRepairRpc(
      '/v2/workorder/serviceitem/card/getMobileCatalogById',
      [catalog.id],
    );
    final formResult = await invokeRepairRpc(
      '/v2/workorder/view/form/getNotRelationOrderForm',
      [
        catalog.id,
        'apply',
        {
          'create_user': null,
          'id': '$instanceId',
          'service_catalog': catalog.id,
        },
      ],
    );
    final nodeId =
        '${await invokeRepairRpc('/v2/workorder/orderConfig/getNodeByServiceCatalog', [
          catalog.id,
        ])}';
    final actions =
        await invokeRepairRpc('/v2/workorder/action/list', [nodeId, '']);
    return RepairParser.parseFormSession(
      catalog: catalog,
      instanceId: instanceId,
      detail: detail,
      formResult: formResult,
      actions: actions,
      nodeId: nodeId,
      uid: repairUid,
      realName: repairRealName,
      username: repairUsername,
    );
  }

  @override
  Future<RepairFormSession> loadDraftForm(RepairOrder order) async {
    final catalog = RepairCatalogs.resolveCatalog(order);
    final session = await loadForm(catalog);
    final typeId = RepairParser.extractOrderTypeId(
      order,
      fallback: session.ciType,
    );

    var draftData = <String, dynamic>{};
    if (order.id.isNotEmpty) {
      try {
        final res = await invokeRepairRpc('/v2/workorder/data/getById', [
          typeId.isNotEmpty ? typeId : session.ciType,
          order.id,
        ]);
        if (res is Map) {
          draftData = res.cast<String, dynamic>();
        }
      } catch (_) {}
    }

    return RepairParser.buildDraftSession(
      session: session,
      order: order,
      draftData: draftData,
    );
  }

  static int _resolveTotalPage(
    dynamic result, {
    required int pageSize,
    required int currentCount,
  }) {
    if (result is! Map) return 1;
    final totalPage = (result['totalPage'] as num?)?.toInt();
    if (totalPage != null && totalPage >= 1) {
      return totalPage > _maxChoicePages ? _maxChoicePages : totalPage;
    }
    final totalRecord = (result['totalRecord'] as num?)?.toInt();
    if (totalRecord != null && totalRecord > currentCount && pageSize > 0) {
      final computed = (totalRecord + pageSize - 1) ~/ pageSize;
      return computed > _maxChoicePages ? _maxChoicePages : computed;
    }
    return 1;
  }

  Future<List<RepairChoice>> _fetchAllPagedChoices({
    required Future<dynamic> Function(int pageIndex) fetchPage,
    required List<RepairChoice> Function(dynamic result) parsePage,
    required int pageSize,
  }) async {
    final firstResult = await fetchPage(1);
    final merged = <RepairChoice>[];
    final seenIds = <String>{};

    void addChoices(List<RepairChoice> choices) {
      for (final choice in choices) {
        if (seenIds.add(choice.id)) {
          merged.add(choice);
        }
      }
    }

    final firstChoices = parsePage(firstResult);
    addChoices(firstChoices);

    final totalPage = _resolveTotalPage(
      firstResult,
      pageSize: pageSize,
      currentCount: firstChoices.length,
    );
    for (var page = 2; page <= totalPage; page++) {
      final pageResult = await fetchPage(page);
      final pageChoices = parsePage(pageResult);
      if (pageChoices.isEmpty) break;
      addChoices(pageChoices);
    }
    return merged;
  }

  @override
  Future<List<RepairChoice>> references(String type, {String query = ''}) async {
    try {
      return await _fetchAllPagedChoices(
        pageSize: _referencePageSize,
        parsePage: RepairParser.parseReferenceChoices,
        fetchPage: (pageIndex) => invokeRepairRpc('/v2/cmdb/ci/page', [
          type,
          {
            'pageSize': _referencePageSize,
            'pageIndex': pageIndex,
            'orders': [
              {'name': 'display_name', 'type': 'asc'},
              {'name': 'id', 'type': 'asc'},
            ],
            'filter': {'query': query},
          },
        ]),
      );
    } catch (_) {
      try {
        final result = await invokeRepairRpc('/v2/cmdb/ci/list', [
          type,
          {
            'attributes': ['id', 'display_name', 'name'],
            'orders': [
              {'name': 'display_name', 'type': 'asc'},
            ],
            'filter': <String, dynamic>{},
          },
        ]);
        return RepairParser.parseReferenceChoices(result);
      } catch (_) {
        return const [];
      }
    }
  }

  @override
  Future<List<RepairChoice>> lookup(
    String lookupType, {
    List<String>? notInNames,
  }) async {
    try {
      final andList = <Map<String, dynamic>>[
        {
          'simple': {
            'name': 'lookup_type',
            'operator': 'eq',
            'value': lookupType,
          },
        },
        if (notInNames != null && notInNames.isNotEmpty)
          {
            'simple': {
              'name': 'name',
              'operator': 'notin',
              'value': notInNames,
            },
          },
      ];

      return await _fetchAllPagedChoices(
        pageSize: _lookupPageSize,
        parsePage: RepairParser.parseLookupChoices,
        fetchPage: (pageIndex) => invokeRepairRpc('/v2/cmdb/meta/lookup/page', [
          {
            'orders': [
              {'name': 'index', 'type': 'asc'},
            ],
            'filter': {
              'attribute': {'and': andList},
              'query': '',
            },
            'pageSize': _lookupPageSize,
            'pageIndex': pageIndex,
          },
        ]),
      );
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<String> submit(
    RepairFormSession session,
    Map<String, dynamic> values, {
    bool isDraft = false,
  }) async {
    final params = RepairParser.buildSubmitParams(
      session,
      values,
      isDraft: isDraft,
    );
    final result = await invokeRepairRpc(
      '/v2/workorder/action/executeWithValidate',
      params,
    );
    if (result is Map && result['state'] == true) return 'ok';
    throw CampusException(isDraft ? '保存草稿失败，请稍后重试' : '提交失败，请检查必填项后重试');
  }

  @override
  Future<List<RepairAttachment>> fetchDraftAttachments(
    String instanceId,
    String fieldName,
  ) async {
    await prepareDraftAttachmentsSession();
    try {
      final res = await invokeRepairRpc('/v2/file/list', [
        {
          'filter': {
            'attribute': {
              'simple': {
                'name': 'instance',
                'operator': 'eq',
                'value': '$instanceId-$fieldName',
              },
            },
          },
          'orders': [
            {'name': 'create_time', 'type': 'asc'},
          ],
        },
      ]);
      return RepairParser.parseAttachments(res);
    } catch (_) {}
    return const [];
  }

  @override
  Future<RepairOrder> fetchOrderDetail(RepairOrder order) async {
    await prepareOrderDetailSession();

    final typeId = RepairParser.extractOrderTypeId(order);

    var detailMap = <String, dynamic>{};
    try {
      final res = await invokeRepairRpc(
        '/v2/workorder/data/getById',
        [typeId, order.id],
      );
      if (res is Map) {
        detailMap = res.cast<String, dynamic>();
      }
    } catch (_) {}

    String? nodeId;
    try {
      final res = await invokeRepairRpc(
        '/v2/workorder/orderConfig/getNodeByOrder',
        [order.id],
      );
      if (res != null) {
        nodeId = '$res';
      }
    } catch (_) {}

    var actions = <RepairAction>[];
    if (nodeId != null && nodeId.isNotEmpty) {
      try {
        final res = await invokeRepairRpc(
          '/v2/workorder/action/list',
          [nodeId, order.id],
        );
        actions = RepairParser.parseActionList(res);
      } catch (_) {}
    }

    var logs = <RepairActivityLog>[];
    try {
      final res = await invokeRepairRpc('/v2/cmdb/ci/list', [
        '737fb2a0-a9a5-41fd-b36f-d32d604e2128',
        {
          'filter': {
            'relation': [
              {
                'ids': [order.id],
                'relationType': '42e2bb1d-2d74-4cc7-a53b-ba5413b14792',
                'type': 'oneof',
              },
            ],
          },
          'orders': [
            {'name': 'create_time', 'type': 'desc'},
          ],
        },
      ]);
      logs = RepairParser.parseActivityLogs(res);
    } catch (_) {}

    var attachments = <RepairAttachment>[];
    try {
      final res = await invokeRepairRpc('/v2/file/list', [
        {
          'filter': {
            'attribute': {
              'simple': {
                'name': 'instance',
                'operator': 'eq',
                'value': '${order.id}-scwttp',
              },
            },
          },
          'orders': [
            {'name': 'create_time', 'type': 'desc'},
          ],
        },
      ]);
      attachments = RepairParser.parseAttachments(res);
    } catch (_) {}

    final merged = {
      ...order.raw,
      ...detailMap,
      if (nodeId != null) 'node_id': nodeId,
    };

    return RepairOrder.fromJson(
      merged,
      logs: logs,
      attachments: attachments,
      actions: actions,
    );
  }

  @override
  Future<RepairOrder> fetchOrderDetailById(String orderId) async {
    final allOrders = await Future.wait([
      fetchOrders(ongoing: true),
      fetchOrders(ongoing: false),
      fetchOrders(ongoing: false, isDraft: true),
    ]);
    final matched = allOrders
        .expand((x) => x)
        .where((o) => o.id == orderId || o.code == orderId)
        .firstOrNull;

    final target = matched ??
        RepairOrder(
          id: orderId,
          code: orderId,
          title: '',
          description: '',
          catalog: '',
          status: '',
          statusId: '',
          createdAt: null,
          closedAt: null,
          department: '',
        );

    return fetchOrderDetail(target);
  }

  @override
  Future<bool> executeAction(
    RepairOrder order,
    RepairAction action, {
    Map<String, dynamic>? extraValues,
  }) async {
    await prepareExecuteActionSession();

    final params = RepairParser.buildExecuteActionParams(
      order: order,
      action: action,
      realName: repairRealName,
      username: repairUsername,
      extraValues: extraValues,
    );

    final result = await invokeRepairRpc(
      '/v2/workorder/action/executeWithValidate',
      params,
    );
    if (result is Map && result['state'] == true) return true;
    final msg = result is Map && result['error'] != null
        ? '${result['error']}'
        : '操作执行失败，请稍后重试';
    throw CampusException(msg);
  }

  @override
  Future<bool> cancelOrder(RepairOrder order, {RepairAction? action}) async {
    final act = action ??
        order.actions.firstWhere(
          (a) => a.isCancel,
          orElse: () => throw const CampusException('当前环节不支持取消报修'),
        );
    return executeAction(order, act);
  }
}
