import 'dart:convert';

import 'package:dio/dio.dart';

import '../auth/campus_endpoints.dart';
import '../contracts/campus_exception.dart';
import '../contracts/ehall_gateway.dart';
import '../contracts/host_ports.dart';
import '../models/ehall_models.dart';
import 'ehall_rpc_client.dart';

/// Pure-Dart implementation of [EhallGateway] backed by HUNAU ehall's
/// Chaoxing OAuth2 + JSON-RPC 2.0 mobile API.
class EhallGatewayImpl implements EhallGateway {
  EhallGatewayImpl({
    Dio? dio,
    EhallRpcClient? rpcClient,
    CampusLogger? logger,
    String userAgent = CampusEndpoints.chaoxingUserAgent,
  })  : _logger = logger,
        _client = rpcClient ??
            EhallRpcClient(
              dio: dio ??
                  (throw ArgumentError(
                    'Either dio or rpcClient must be provided',
                  )),
              logger: logger,
              userAgent: userAgent,
            );

  /// Default CMDB CI type id for service workorders used by `ongoingPage`,
  /// `finishPage`, and `officePage`.
  static const String workOrderTypeId = '37ea4a70-af77-4c1a-9422-7582afc0de41';

  /// Default root CI id (`湖南农业大学`) for department `referencetree` lookups.
  static const String rootDepartmentId = 'c6457916-26b6-4318-bb27-57f8f77ab80e';

  /// Known native service catalog IDs in `chilleast`.
  static const String emailApplyCatalogId =
      '8431e774-642a-11ea-885f-93c5bc182ae4';
  static const String undergraduateLeaveCatalogId =
      '6854e782-e24e-11ec-803c-f7395cb47cfc';

  final EhallRpcClient _client;
  final CampusLogger? _logger;

  @override
  Future<Map<String, dynamic>> ensureSession({bool forceRefresh = false}) =>
      _client.ensureSession(forceRefresh: forceRefresh);

  @override
  Future<EhallIndexCount> fetchIndexCount() async {
    final result = await _client.rpc(
      '/v2/service/portal/hall/indexCount',
      const [],
    );
    if (result is Map) {
      return EhallIndexCount.fromJson(Map<String, dynamic>.from(result));
    }
    return const EhallIndexCount();
  }

  @override
  Future<List<EhallServiceItem>> fetchHotServices() async {
    final result = await _client.rpc(
      '/v2/service/portal/business/listHot',
      const [],
    );
    return _parseServiceList(result);
  }

  @override
  Future<List<EhallClassify>> fetchClassifies() async {
    final result = await _client.rpc(
      '/v2/service/portal/filterService/getFilterClassify',
      const [],
    );
    if (result is! List) return const [];
    return result
        .whereType<Map>()
        .map((e) => EhallClassify.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  @override
  Future<List<EhallDepartment>> fetchDepartments() async {
    final result = await _client.rpc(
      '/v2/service/portal/filterService/getFilterDepartment',
      const [],
    );
    if (result is! List) return const [];
    return result
        .whereType<Map>()
        .map((e) => EhallDepartment.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  @override
  Future<List<EhallServiceItem>> fetchServices({
    String? classifyId,
    String? departmentId,
  }) async {
    if ((classifyId == null || classifyId.isEmpty) &&
        (departmentId == null || departmentId.isEmpty)) {
      final classifies = await fetchClassifies();
      final byId = <String, EhallServiceItem>{};
      final lists = await Future.wait(
        classifies.map((c) => _fetchCatalogCard('serviceclassify', c.id)),
      );
      for (final list in lists) {
        for (final item in list) {
          if (item.id.isNotEmpty) byId[item.id] = item;
        }
      }
      return byId.values.toList(growable: false);
    }

    if (classifyId != null && classifyId.isNotEmpty) {
      return _fetchCatalogCard('serviceclassify', classifyId);
    }
    return _fetchCatalogCard('responsible_department', departmentId!);
  }

  Future<List<EhallServiceItem>> _fetchCatalogCard(
    String field,
    String value,
  ) async {
    final result = await _client.rpc(
      '/v2/service/portal/hall/getServiceCatalogCard',
      [
        {
          'filter': {
            'attribute': {
              'and': [
                {
                  'simple': {
                    'name': field,
                    'operator': 'eq',
                    'value': value,
                  },
                },
              ],
            },
          },
          'attributes': const <String>[],
        },
      ],
    );
    return _parseServiceList(result);
  }

  @override
  Future<bool> hasPermission(String serviceCatalogId) async {
    final result = await _client.rpc(
      '/v2/workorder/serviceitem/card/havePower',
      [serviceCatalogId],
    );
    return result == true;
  }

  @override
  Future<EhallServiceDetail> fetchServiceDetail(String serviceCatalogId) async {
    final results = await Future.wait<dynamic>([
      _client.rpc(
        '/v2/workorder/serviceitem/card/getMobileCatalogById',
        [serviceCatalogId],
      ),
      _client.rpc(
        '/v2/workorder/serviceitem/card/havePower',
        [serviceCatalogId],
      ),
      _fetchAdditionalLinks(serviceCatalogId),
    ]);

    final catalogRaw = results[0];
    if (catalogRaw is! Map) {
      throw const CampusException('未找到该服务信息');
    }
    return EhallServiceDetail(
      service: EhallServiceItem.fromJson(Map<String, dynamic>.from(catalogRaw)),
      hasPermission: results[1] == true,
      additionalLinks: results[2] as List<EhallAdditionalLink>,
    );
  }

  Future<List<EhallAdditionalLink>> _fetchAdditionalLinks(
    String serviceCatalogId,
  ) async {
    try {
      final infos = await _client.rpc(
        '/v2/workorder/serviceIntroduce/getAdditionalInfos',
        [serviceCatalogId, const <String>[]],
      );
      if (infos is! List || infos.isEmpty) return const [];
      final ids = infos
          .whereType<Map>()
          .map((e) => (e['id'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toList(growable: false);
      if (ids.isEmpty) return const [];
      final contentRaw = await _client.rpc(
        '/v2/workorder/serviceIntroduce/getAdditionalInfoContentList',
        [ids],
      );
      if (contentRaw is! List) return const [];
      return contentRaw
          .whereType<Map>()
          .map((e) => EhallAdditionalLink.fromJson(Map<String, dynamic>.from(e)))
          .where((link) => link.url.isNotEmpty)
          .toList(growable: false);
    } catch (e) {
      _logger?.call(
        CampusLogLevel.warning,
        'Failed to load ehall additional links: $e',
      );
      return const [];
    }
  }

  @override
  Future<EhallPage<EhallOrderItem>> fetchOrders({
    required EhallOrderStatus status,
    int pageIndex = 1,
    int pageSize = 20,
    String query = '',
  }) async {
    final auth = await ensureSession();
    final userId = (auth['id'] ?? '').toString();

    final String method;
    final List<Map<String, dynamic>> filters;
    final List<String> attributes;
    final String orderBy;
    switch (status) {
      case EhallOrderStatus.ongoing:
        method = '/v2/service/portal/workorderData/ongoingPage';
        orderBy = 'start_time';
        attributes = const [
          'id',
          'type',
          'code',
          'service_catalog',
          'apply_user',
          'apply_description',
          'flow_status',
          'create_time',
          'start_time',
          'process',
          'process_instance_id',
          'classify',
          'dynamic_title',
        ];
        filters = [
          {
            'simple': {
              'name': 'id',
              'operator': 'in-lookup',
              'value': const ['0', '1'],
            },
          },
          {
            'or': [
              {
                'simple': {
                  'name': 'apply_user',
                  'operator': 'eq',
                  'value': userId,
                },
              },
              {
                'simple': {
                  'name': 'create_user',
                  'operator': 'eq',
                  'value': userId,
                },
              },
            ],
          },
        ];
      case EhallOrderStatus.finished:
        method = '/v2/service/portal/workorderData/finishPage';
        orderBy = 'start_time';
        attributes = const [
          'id',
          'type',
          'code',
          'node_id',
          'node_name',
          'service_catalog',
          'apply_description',
          'flow_status',
          'start_time',
          'create_time',
          'close_time',
          'process',
          'process_instance_id',
          'classify',
          'dynamic_title',
        ];
        filters = [
          {
            'and': [
              {
                'or': [
                  {
                    'simple': {
                      'name': 'flow_status',
                      'operator': 'ne',
                      'value': 'NEW',
                    },
                  },
                  {
                    'simple': {
                      'name': 'flow_status',
                      'operator': 'isnull',
                    },
                  },
                ],
              },
              {
                'simple': {
                  'name': 'apply_user',
                  'operator': 'eq',
                  'value': userId,
                },
              },
            ],
          },
          {
            'simple': {
              'name': 'close_time',
              'operator': 'isnotnull',
            },
          },
        ];
      case EhallOrderStatus.draft:
        method = '/v2/workorder/data/officePage';
        orderBy = 'create_time';
        attributes = const [
          'id',
          'type',
          'code',
          'service_catalog',
          'apply_user',
          'apply_description',
          'flow_status',
          'create_time',
          'classify',
          'dynamic_title',
          'start_time',
          'modify_time',
        ];
        filters = [
          {
            'simple': {
              'name': 'flow_status',
              'operator': 'eq',
              'value': 'NEW',
            },
          },
          {
            'simple': {
              'name': 'create_user',
              'operator': 'eq',
              'value': userId,
            },
          },
        ];
    }

    final result = await _client.rpc(method, [
      workOrderTypeId,
      {
        'attributes': attributes,
        'filter': {
          'attribute': {'and': filters},
          'query': query,
        },
        'orders': [
          {'name': orderBy, 'type': 'desc'},
        ],
        'pageSize': pageSize,
        'pageIndex': pageIndex,
      },
    ]);

    return parseOrderPage(result);
  }

  @override
  Future<EhallOrderDetail> fetchOrderDetail({
    required String orderId,
    required String orderType,
    String processInstanceId = '',
  }) async {
    final dataRaw = await _client.rpc(
      '/v2/workorder/data/getById',
      [orderType, orderId],
    );
    final data = dataRaw is Map
        ? Map<String, dynamic>.from(dataRaw)
        : const <String, dynamic>{};

    final nodeRaw = await _client.rpc(
      '/v2/workorder/orderConfig/getNodeByOrder',
      [orderId],
    );
    final nodeId = nodeRaw?.toString() ?? '';

    final effectiveProcInstId = processInstanceId.isNotEmpty
        ? processInstanceId
        : (data['process_instance_id'] ?? '').toString();
    final processRef = data['process'];
    final processId = processRef is Map
        ? (processRef['id'] ?? '').toString()
        : (processRef ?? '').toString();

    final phasesFuture = effectiveProcInstId.isNotEmpty
        ? _fetchProcessPhases(effectiveProcInstId, processId)
        : Future.value(const <EhallProcessPhase>[]);
    final logsFuture = _fetchActiveLogs(orderId);
    final schemaFuture = _fetchDetailComponents(data, orderType, orderId);

    final phases = await phasesFuture;
    final logs = await logsFuture;
    final components = await schemaFuture;

    final title = (data['dynamic_title'] ??
            (data['service_catalog'] is Map
                ? data['service_catalog']['display_name']
                : '') ??
            '')
        .toString()
        .trim();

    return EhallOrderDetail(
      id: orderId,
      type: orderType,
      code: (data['code'] ?? '').toString(),
      title: title,
      data: data,
      nodeId: nodeId,
      phases: phases,
      activeLogGroups: logs,
      components: components,
    );
  }

  Future<List<EhallProcessPhase>> _fetchProcessPhases(
    String processInstanceId,
    String processId,
  ) async {
    try {
      final result = await _client.rpc(
        '/v2/workorder/processDefine/getProcessPhaseComponent',
        [
          processInstanceId,
          {
            'filter': {
              'attribute': {
                'and': [
                  if (processId.isNotEmpty)
                    {
                      'simple': {
                        'name': 'process',
                        'operator': 'eq',
                        'value': processId,
                      },
                    },
                ],
              },
            },
          },
        ],
      );
      if (result is! List) return const [];
      return result
          .whereType<Map>()
          .map((e) => EhallProcessPhase.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    } catch (e) {
      _logger?.call(
        CampusLogLevel.warning,
        'Failed to load ehall process phases: $e',
      );
      return const [];
    }
  }

  Future<List<EhallActiveLogGroup>> _fetchActiveLogs(String orderId) async {
    try {
      final result = await _client.rpc(
        '/v2/workorder/workorderactivelog/getActiveLog',
        [orderId],
      );
      if (result is! List) return const [];
      return result
          .whereType<Map>()
          .map((e) => EhallActiveLogGroup.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    } catch (e) {
      _logger?.call(
        CampusLogLevel.warning,
        'Failed to load ehall active logs: $e',
      );
      return const [];
    }
  }

  Future<List<EhallFormComponent>> _fetchDetailComponents(
    Map<String, dynamic> data,
    String orderType,
    String orderId,
  ) async {
    try {
      final raw = await _client.rpc(
        '/v2/workorder/view/form/getDetailFormConfig',
        [
          {
            'id': orderId,
            'type': {'id': orderType},
            if (data['service_catalog'] != null)
              'service_catalog': data['service_catalog'] is Map
                  ? data['service_catalog']['id']
                  : data['service_catalog'],
          },
        ],
      );
      if (raw is List && raw.isNotEmpty && raw.first is Map) {
        return parseConstructDataComponents(raw.first['constructData']);
      }
      if (raw is Map && raw['constructData'] != null) {
        return parseConstructDataComponents(raw['constructData']);
      }
    } catch (e) {
      _logger?.call(
        CampusLogLevel.warning,
        'Failed to load ehall detail form config: $e',
      );
    }
    return const [];
  }

  @override
  Future<EhallDynamicFormState> loadDynamicForm(String serviceCatalogId) async {
    final auth = await ensureSession();
    final hasPowerRaw = await _client.rpc(
      '/v2/workorder/serviceitem/card/havePower',
      [serviceCatalogId],
    );
    final nodeRaw = await _client.rpc(
      '/v2/workorder/orderConfig/getNodeByServiceCatalog',
      [serviceCatalogId],
    );
    final nodeId = nodeRaw?.toString() ?? '';

    String recordId;
    try {
      final serverId = await _client.rpc('/v2/cmdb/ci/id', const []);
      recordId = (serverId is String && serverId.isNotEmpty)
          ? serverId
          : EhallRpcClient.generateUuidV4();
    } catch (_) {
      recordId = EhallRpcClient.generateUuidV4();
    }

    final formResult = await _client.rpc(
      '/v2/workorder/view/form/getNotRelationOrderForm',
      [
        serviceCatalogId,
        'apply',
        {
          'create_user': null,
          'id': recordId,
          'service_catalog': serviceCatalogId,
        },
      ],
    );

    String formId = '';
    String recordType = '';
    var components = const <EhallFormComponent>[];
    var relationship = const <String, Map<String, String>>{};
    if (formResult is List && formResult.isNotEmpty && formResult.first is Map) {
      final first = Map<String, dynamic>.from(formResult.first as Map);
      formId = (first['widgetId'] ?? '').toString();
      final ciType = first['ci_type'];
      if (ciType is Map && ciType['id'] is String) {
        recordType = ciType['id'] as String;
      } else if (ciType is String) {
        recordType = ciType;
      }
      components = parseConstructDataComponents(first['constructData']);
      relationship = parseConstructDataRelationship(first['constructData']);
    }

    final actionsRaw = nodeId.isNotEmpty
        ? await _client.rpc('/v2/workorder/action/list', [nodeId, ''])
        : const [];
    final actions = actionsRaw is List
        ? actionsRaw
            .whereType<Map>()
            .map((e) => EhallFormAction.fromJson(Map<String, dynamic>.from(e)))
            .toList(growable: false)
        : const <EhallFormAction>[];
    final submitAction = actions.firstWhere(
      (a) => a.displayName == '提交' || a.name == 'submit',
      orElse: () => actions.isNotEmpty
          ? actions.first
          : const EhallFormAction(id: '', name: 'submit', displayName: '提交'),
    );

    final triggersRaw = formId.isNotEmpty
        ? await _client.rpc('/v2/workorder/formRule/getTriggerList', [formId])
        : const [];
    final triggers = triggersRaw is List
        ? triggersRaw
            .whereType<Map>()
            .map((e) => EhallFormTrigger.fromJson(Map<String, dynamic>.from(e)))
            .toList(growable: false)
        : const <EhallFormTrigger>[];

    // Pre-populate apply user & fields declared by `constructData.relationship`.
    final resolvedLabels = <String, String>{};
    final values = _buildInitialValues(
      recordId: recordId,
      recordType: recordType,
      auth: auth,
      components: components,
      relationship: relationship,
      resolvedLabels: resolvedLabels,
    );

    // Resolve display names for any `reference` / `referencetree` fields that
    // already hold an ID but lack a human-readable label.
    await _resolveReferenceLabels(
      components: components,
      values: values,
      resolvedLabels: resolvedLabels,
    );

    // Preload lookup options for lookup/radiogroup/checkbox fields.
    final lookups = <String, List<EhallLookupOption>>{};
    final refTypes = components
        .where(
          (c) =>
              (c.editor == 'lookup' ||
                  c.editor == 'radiogroup' ||
                  c.editor == 'checkbox') &&
              c.referenceType.isNotEmpty,
        )
        .map((c) => c.referenceType)
        .toSet();
    await Future.wait(
      refTypes.map((refType) async {
        try {
          lookups[refType] = await fetchLookupOptions(refType);
        } catch (e) {
          _logger?.call(
            CampusLogLevel.warning,
            'Failed to preload lookup $refType: $e',
          );
        }
      }),
    );

    var state = EhallDynamicFormState(
      serviceCatalogId: serviceCatalogId,
      hasPermission: hasPowerRaw == true,
      formId: formId,
      nodeId: nodeId,
      recordId: recordId,
      recordType: recordType,
      submitActionId: submitAction.id,
      actions: actions,
      components: components,
      triggers: triggers,
      values: values,
      authUser: auth,
      lookups: lookups,
      relationship: relationship,
      resolvedLabels: resolvedLabels,
    );

    // Execute `init` rule if declared by `getTriggerList`.
    final hasInit = triggers.any((t) => t.type == 'init');
    if (hasInit && formId.isNotEmpty) {
      try {
        final patch = await executeFormRule(
          formId: formId,
          triggerType: 'init',
          triggerParam: true,
          data: values,
        );
        final applied = state.applyRulePatch(patch, components, values);
        state = EhallDynamicFormState(
          serviceCatalogId: state.serviceCatalogId,
          hasPermission: state.hasPermission,
          formId: state.formId,
          nodeId: state.nodeId,
          recordId: state.recordId,
          recordType: state.recordType,
          submitActionId: state.submitActionId,
          actions: state.actions,
          components: applied.components,
          triggers: state.triggers,
          values: applied.values,
          authUser: state.authUser,
          lookups: state.lookups,
          relationship: state.relationship,
          resolvedLabels: state.resolvedLabels,
        );
      } catch (e) {
        _logger?.call(
          CampusLogLevel.warning,
          'ehall init formRule ignored: $e',
        );
      }
    }

    return state;
  }

  @override
  Future<EhallRulePatch> executeFormRule({
    required String formId,
    required String triggerType,
    required dynamic triggerParam,
    required Map<String, dynamic> data,
  }) async {
    final result = await _client.rpc('/v2/workorder/formRule/execute', [
      formId,
      {'type': triggerType, 'param': triggerParam},
      {'data': data},
    ]);
    if (result is Map) {
      return EhallRulePatch.fromJson(Map<String, dynamic>.from(result));
    }
    return const EhallRulePatch();
  }

  @override
  Future<List<EhallLookupOption>> fetchLookupOptions(
    String lookupTypeId, {
    int pageSize = 50,
  }) async {
    final result = await _client.rpc('/v2/cmdb/meta/lookup/page', [
      {
        'orders': [
          {'name': 'index', 'type': 'asc'},
        ],
        'filter': {
          'attribute': {
            'and': [
              {
                'simple': {
                  'name': 'lookup_type',
                  'operator': 'eq',
                  'value': lookupTypeId,
                },
              },
            ],
          },
        },
        'pageSize': pageSize,
        'pageIndex': 1,
      },
    ]);
    if (result is Map && result['data'] is List) {
      return (result['data'] as List)
          .whereType<Map>()
          .map((e) => EhallLookupOption.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    }
    return const [];
  }

  @override
  Future<Map<String, String>> fetchCiDisplayNames({
    required String ciTypeId,
    required List<String> ids,
  }) async {
    final cleanIds = ids.where((id) => id.trim().isNotEmpty).toSet().toList();
    if (ciTypeId.isEmpty || cleanIds.isEmpty) return const {};
    final result = await _client.rpc('/v2/cmdb/ci/list', [
      ciTypeId,
      {
        'filter': {
          'attribute': {
            'and': [
              {
                'simple': {
                  'name': 'id',
                  'operator': 'in',
                  'value': cleanIds,
                },
              },
            ],
          },
        },
      },
    ]);
    if (result is! List) return const {};
    final map = <String, String>{};
    for (final item in result.whereType<Map>()) {
      final id = (item['id'] ?? '').toString();
      final label =
          (item['display_name'] ?? item['name'] ?? '').toString().trim();
      if (id.isNotEmpty && label.isNotEmpty) {
        map[id] = label;
      }
    }
    return map;
  }

  @override
  Future<List<EhallTreeNode>> fetchTreeChildren({
    required String ciTypeId,
    required String parentId,
  }) async {
    final result = await _client.rpc('/v2/cmdb/ci/tree', [
      ciTypeId,
      {
        'filter': {
          'attribute': {
            'and': [
              {
                'simple': {
                  'name': 'parent',
                  'operator': 'eq',
                  'value': parentId,
                },
              },
            ],
          },
        },
        'orders': [
          {'name': 'index', 'type': 'asc'},
        ],
      },
    ]);
    if (result is! List) return const [];
    return result
        .whereType<Map>()
        .map((e) => EhallTreeNode.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  @override
  Future<EhallPage<EhallUserCandidate>> fetchUserCandidates({
    required Map<String, dynamic> workOrderData,
    required Map<String, dynamic> userScope,
    String query = '',
    int pageIndex = 1,
    int pageSize = 20,
  }) async {
    final normalizedScope = <String, dynamic>{
      'deptRoles': userScope['deptRoles'] ?? userScope['deptroles'] ?? const [],
      'dynamicUsers': userScope['dynamicUsers'] ??
          const {'type': 'attributeName', 'value': []},
      'roles': userScope['roles'] ?? const {'type': 'Role', 'value': []},
      'users': userScope['users'] ?? const {'type': 'User', 'value': []},
    };
    final result = await _client.rpc(
      '/v2/workorder/orderConfig/getHandlerByDesc',
      [
        {'workOrder': workOrderData},
        normalizedScope,
        {
          'filter': {
            'query': query,
            'attribute': {'and': const []},
          },
          'orders': [
            {'name': 'display_name', 'type': 'desc'},
          ],
          'attributes': const [
            'id',
            'name',
            'account',
            'display_name',
            'telephone',
            'mobile',
            'domain',
            'create_time',
            'department',
          ],
          'totalPage': 0,
          'totalRecord': 0,
          'pageSize': pageSize,
          'pageIndex': pageIndex,
        },
      ],
    );
    return _parsePage<EhallUserCandidate>(
      result,
      EhallUserCandidate.fromJson,
    );
  }

  @override
  Future<List<EhallUploadedFile>> listUploadedFiles(String instance) async {
    final result = await _client.rpc('/v2/file/list', [
      {
        'filter': {
          'attribute': {
            'simple': {
              'name': 'instance',
              'operator': 'eq',
              'value': instance,
            },
          },
        },
        'orders': [
          {'name': 'create_time', 'type': 'asc'},
        ],
      },
    ]);
    if (result is! List) return const [];
    return result
        .whereType<Map>()
        .map((e) => EhallUploadedFile.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  @override
  Future<EhallUploadedFile> uploadAttachment({
    required String instance,
    required String filename,
    required List<int> bytes,
    String? contentType,
  }) async {
    final map = await _client.uploadFile(
      instance: instance,
      filename: filename,
      bytes: bytes,
      contentType: contentType,
    );
    return EhallUploadedFile.fromJson(map);
  }

  @override
  Future<List<EhallFormComponent>> fetchFormTableSchema(
    String childCiTypeId,
  ) async {
    final result = await _client.rpc('/v2/cmdb/ui/view/getByContext', [
      {
        'filter': {
          'attribute': {
            'and': [
              {
                'simple': {
                  'name': 'ci_type',
                  'operator': 'eq',
                  'value': childCiTypeId,
                },
              },
              {
                'simple': {
                  'name': 'view_type',
                  'operator': 'eq',
                  'value': 'form',
                },
              },
              {
                'simple': {
                  'name': 'type',
                  'operator': 'eq',
                  'value': '9eba9745-e696-4dd7-88aa-947d3c6a897c',
                },
              },
            ],
          },
        },
      },
    ]);
    if (result is Map && result['children'] is List) {
      for (final ch in result['children'] as List) {
        if (ch is Map && ch['config'] is Map) {
          final cfg = ch['config'] as Map;
          if (cfg['constructData'] != null) {
            return parseConstructDataComponents(cfg['constructData']);
          }
        }
      }
    }
    return const [];
  }

  @override
  Future<List<Map<String, dynamic>>> fetchFormTableRows({
    required String recordId,
    required String fieldName,
    required String relationTypeId,
  }) async {
    final result = await _client.rpc('/v2/plugin/formtable/list', [
      recordId,
      fieldName,
      relationTypeId,
    ]);
    if (result is! List) return const [];
    return result
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  @override
  Future<Map<String, List<String>>> saveFormTableRows({
    required String recordType,
    required String recordId,
    required Map<String, List<Map<String, dynamic>>> tables,
  }) async {
    final result = await _client.rpc('/v2/plugin/formtable/save', [
      recordType,
      recordId,
      tables,
    ]);
    if (result is! Map) return const {};
    final saved = <String, List<String>>{};
    for (final entry in result.entries) {
      final raw = entry.value;
      if (raw is List) {
        saved[entry.key.toString()] =
            raw.map((e) => e.toString()).toList(growable: false);
      }
    }
    return saved;
  }

  @override
  Future<bool> deleteAttachment(String fileId) async {
    final result = await _client.rpc('/v2/file/deleteById', [fileId]);
    return result == 1 || result == true || result == '1';
  }

  @override
  Future<EhallSubmitResult> submitDynamicForm({
    required EhallDynamicFormState formState,
    required Map<String, dynamic> payload,
    String? actionId,
  }) async {
    final effectiveActionId = (actionId != null && actionId.isNotEmpty)
        ? actionId
        : formState.submitActionId;
    if (effectiveActionId.isEmpty) {
      return const EhallSubmitResult(
        success: false,
        message: '未找到可用的提交动作，请在网页版办理',
      );
    }

    final mergedPayload = <String, dynamic>{
      ...payload,
      'id': formState.recordId,
      'type': formState.recordType,
      'source': 'mobile',
    };

    final result = await _client.rpc('/v2/workorder/action/executeWithValidate', [
      effectiveActionId,
      [
        {
          'id': formState.recordId,
          'type': formState.recordType,
          'node': formState.nodeId,
        },
        mergedPayload,
        {'service_catalog': formState.serviceCatalogId},
      ],
      [formState.formId],
    ]);

    return parseSubmitResult(result);
  }

  /// Parses `constructData.relationship` into a nested field -> source-attr map.
  static Map<String, Map<String, String>> parseConstructDataRelationship(
    dynamic constructData,
  ) {
    if (constructData == null) return const {};
    final decoded =
        constructData is String ? jsonDecode(constructData) : constructData;
    if (decoded is! Map) return const {};
    final raw = decoded['relationship'];
    if (raw is! Map) return const {};
    final result = <String, Map<String, String>>{};
    for (final entry in raw.entries) {
      if (entry.value is Map) {
        final inner = <String, String>{};
        for (final pair in (entry.value as Map).entries) {
          final target = pair.key.toString();
          final sourceAttr = pair.value?.toString() ?? '';
          if (target.isNotEmpty && sourceAttr.isNotEmpty) {
            inner[target] = sourceAttr;
          }
        }
        if (inner.isNotEmpty) {
          result[entry.key.toString()] = inner;
        }
      }
    }
    return result;
  }

  Future<void> _resolveReferenceLabels({
    required List<EhallFormComponent> components,
    required Map<String, dynamic> values,
    required Map<String, String> resolvedLabels,
  }) async {
    final idsByType = <String, List<({String fieldName, String id})>>{};
    for (final c in components) {
      if (c.editor != 'reference' && c.editor != 'referencetree') continue;
      if (resolvedLabels.containsKey(c.name)) continue;
      final rawVal = values[c.name];
      if (rawVal is! String || rawVal.trim().isEmpty) continue;
      final ciTypeId =
          (c.raw['reference'] ?? c.referenceType).toString().trim();
      if (ciTypeId.isEmpty) continue;
      idsByType
          .putIfAbsent(ciTypeId, () => [])
          .add((fieldName: c.name, id: rawVal.trim()));
    }
    for (final entry in idsByType.entries) {
      try {
        final names = await fetchCiDisplayNames(
          ciTypeId: entry.key,
          ids: entry.value.map((e) => e.id).toList(growable: false),
        );
        for (final ref in entry.value) {
          final label = names[ref.id];
          if (label != null && label.isNotEmpty) {
            resolvedLabels[ref.fieldName] = label;
          }
        }
      } catch (e) {
        _logger?.call(
          CampusLogLevel.warning,
          'Failed to resolve CI labels for ${entry.key}: $e',
        );
      }
    }
  }

  /// Parses `constructData` (JSON string or decoded Map) into [EhallFormComponent] list.
  static List<EhallFormComponent> parseConstructDataComponents(
    dynamic constructData,
  ) {
    if (constructData == null) return const [];
    final decoded =
        constructData is String ? jsonDecode(constructData) : constructData;
    if (decoded is! Map) return const [];
    final comps = decoded['components'];
    if (comps is! List) return const [];
    return comps
        .whereType<Map>()
        .map((e) => EhallFormComponent.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  /// Parses a paginated order response from `ongoingPage` / `finishPage` / `officePage`.
  static EhallPage<EhallOrderItem> parseOrderPage(dynamic result) =>
      _parsePage<EhallOrderItem>(result, EhallOrderItem.fromJson);

  /// Parses the response `result` from `/v2/workorder/action/executeWithValidate`.
  static EhallSubmitResult parseSubmitResult(dynamic result) {
    if (result is! Map) {
      return const EhallSubmitResult(
        success: false,
        message: '提交返回格式异常，请稍后重试',
      );
    }
    final map = Map<String, dynamic>.from(result);
    if (map['state'] == true) {
      return const EhallSubmitResult(
        success: true,
        message: '申请已提交，可在「我的办件」中查看进度',
      );
    }

    final messages = <String>[];
    final validate = map['validate'];
    if (validate is Map) {
      for (final key in const ['form', 'fields']) {
        final issues = validate[key];
        if (issues is List) {
          for (final issue in issues) {
            if (issue is Map) {
              final msg = (issue['message'] ?? issue['display_name'] ?? '')
                  .toString()
                  .trim();
              if (msg.isNotEmpty) messages.add(msg);
            }
          }
        }
      }
    }
    return EhallSubmitResult(
      success: false,
      message: messages.isNotEmpty
          ? messages.join('\n')
          : '提交未通过校验，请检查填写内容',
      fieldErrors: messages,
    );
  }

  static List<EhallServiceItem> _parseServiceList(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => EhallServiceItem.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  static EhallPage<T> _parsePage<T>(
    dynamic raw,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw is! Map) {
      return EhallPage<T>(
        data: const [],
        pageIndex: 1,
        pageSize: 20,
        totalPage: 0,
        totalRecord: 0,
      );
    }
    int parseInt(dynamic v, int fallback) =>
        v is num ? v.toInt() : int.tryParse(v?.toString() ?? '') ?? fallback;
    final rawData = raw['data'];
    final items = rawData is List
        ? rawData
            .whereType<Map>()
            .map((e) => fromJson(Map<String, dynamic>.from(e)))
            .toList(growable: false)
        : <T>[];
    return EhallPage<T>(
      data: items,
      pageIndex: parseInt(raw['pageIndex'], 1),
      pageSize: parseInt(raw['pageSize'], 20),
      totalPage: parseInt(raw['totalPage'], 0),
      totalRecord: parseInt(raw['totalRecord'], items.length),
    );
  }

  Map<String, dynamic> _buildInitialValues({
    required String recordId,
    required String recordType,
    required Map<String, dynamic> auth,
    required List<EhallFormComponent> components,
    required Map<String, Map<String, String>> relationship,
    required Map<String, String> resolvedLabels,
  }) {
    final userId = (auth['id'] ?? '').toString();
    final name = (auth['display_name'] ?? auth['name'] ?? '').toString();
    final account = (auth['account'] ?? auth['code'] ?? '').toString();
    final mobile = (auth['mobile_phone'] ?? auth['phone'] ?? '').toString();
    final dept = auth['department'] ?? auth['xy'];
    final deptId = dept is Map ? (dept['id'] ?? '').toString() : '';

    final values = <String, dynamic>{
      'id': recordId,
      'type': recordType,
      'source': 'mobile',
    };

    String applyUserField = 'apply_user';
    for (final c in components) {
      if (c.name.isEmpty) continue;
      if (c.editor == 'applyuser' || c.name == 'apply_user') {
        applyUserField = c.name;
        values[c.name] = userId;
      } else if (c.name == 'xm' && name.isNotEmpty) {
        values[c.name] = name;
      } else if (c.name == 'xgh' && account.isNotEmpty) {
        values[c.name] = account;
      } else if (c.name == 'mobile_phone' && mobile.isNotEmpty) {
        values[c.name] = mobile;
      } else if (c.name == 'bumen' && deptId.isNotEmpty) {
        values[c.name] = deptId;
        if (dept is Map) {
          final deptName = (dept['display_name'] ?? dept['name'] ?? '').toString().trim();
          if (deptName.isNotEmpty) resolvedLabels[c.name] = deptName;
        }
      } else if (c.editor != 'group' && c.editor != 'label') {
        values[c.name] = null;
      }
    }

    // Root-cause metadata-driven prefill from `constructData.relationship`.
    final applyMappings = relationship[applyUserField] ?? const <String, String>{};
    for (final entry in applyMappings.entries) {
      final targetField = entry.key;
      final sourceAttr = entry.value;
      final raw = auth[sourceAttr];
      if (raw == null) continue;
      if (raw is Map) {
        final id = (raw['id'] ?? '').toString();
        final label = (raw['display_name'] ?? raw['name'] ?? '').toString().trim();
        if (id.isNotEmpty) values[targetField] = id;
        if (label.isNotEmpty) resolvedLabels[targetField] = label;
      } else {
        final text = raw.toString();
        if (text.isNotEmpty) values[targetField] = raw;
      }
    }

    return values;
  }
}
