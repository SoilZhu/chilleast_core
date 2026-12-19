import 'package:dio/dio.dart';

import '../auth/campus_endpoints.dart';
import '../contracts/email_apply_gateway.dart';
import '../contracts/host_ports.dart';
import '../models/email_apply_models.dart';
import 'ehall_rpc_client.dart';

/// Pure-Dart implementation of [EmailApplyGateway] backed by HUNAU ehall's
/// Chaoxing OAuth2 + JSON-RPC 2.0 mobile API.
class EmailApplyGatewayImpl implements EmailApplyGateway {
  EmailApplyGatewayImpl({
    Dio? dio,
    EhallRpcClient? rpcClient,
    CampusLogger? logger,
    String userAgent = CampusEndpoints.chaoxingUserAgent,
  })  : _logger = logger,
        _client = rpcClient ??
            EhallRpcClient(
              dio: dio ?? (throw ArgumentError('Either dio or rpcClient must be provided')),
              logger: logger,
              userAgent: userAgent,
            );

  static const String serviceCatalogId = '8431e774-642a-11ea-885f-93c5bc182ae4';
  static const String defaultFormId = 'a6d21eb7-ddd5-494f-8977-c7f118abae47';
  static const String defaultNodeId = '8a044d55-f878-11ee-a6c7-57c680b603b6';
  static const String defaultActionId = '8b019e1e-f878-11ee-a708-f799358612a3';
  static const String defaultCiTypeId = '94b0301a-26c2-11ea-b1d3-fb66eaf97871';
  static const String purposeLookupTypeId =
      'bbde123e-6429-11ea-8853-d33a5fbd0cac';

  final EhallRpcClient _client;
  final CampusLogger? _logger;

  /// Ensures an active ehall `sid` session using Chaoxing OAuth2 -> `loginRelax`.
  Future<Map<String, dynamic>> ensureSession({bool forceRefresh = false}) =>
      _client.ensureSession(forceRefresh: forceRefresh);

  @override
  Future<EmailApplyFormState> loadFormState({bool forceRefresh = false}) async {
    final authUser = await ensureSession(forceRefresh: forceRefresh);

    final hasPowerRaw = await _client.rpc(
      '/v2/workorder/serviceitem/card/havePower',
      [serviceCatalogId],
    );
    final hasPermission = hasPowerRaw == true;
    _logger?.call(CampusLogLevel.info, 'ehall havePower=$hasPowerRaw');

    final nodeRaw = await _client.rpc(
      '/v2/workorder/orderConfig/getNodeByServiceCatalog',
      [serviceCatalogId],
    );
    final nodeId = (nodeRaw is String && nodeRaw.isNotEmpty)
        ? nodeRaw
        : defaultNodeId;

    final recordId = EhallRpcClient.generateUuidV4();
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

    String formId = defaultFormId;
    String ciTypeId = defaultCiTypeId;
    if (formResult is List && formResult.isNotEmpty && formResult.first is Map) {
      final first = Map<String, dynamic>.from(formResult.first as Map);
      final widgetId = first['widgetId'];
      if (widgetId is String && widgetId.isNotEmpty) {
        formId = widgetId;
      }
      final ciType = first['ci_type'];
      if (ciType is Map && ciType['id'] is String) {
        ciTypeId = ciType['id'] as String;
      } else if (ciType is String && ciType.isNotEmpty) {
        ciTypeId = ciType;
      }
    }

    String actionId = defaultActionId;
    final actionsRaw = await _client.rpc('/v2/workorder/action/list', [nodeId, '']);
    if (actionsRaw is List) {
      for (final item in actionsRaw) {
        if (item is Map) {
          final name = (item['display_name'] ?? item['name'] ?? '').toString();
          final id = (item['id'] ?? '').toString();
          if (name == '提交' && id.isNotEmpty) {
            actionId = id;
            break;
          }
        }
      }
    }

    final purposes = await _loadPurposes();
    final userInfo = _extractUserInfo(authUser);

    return EmailApplyFormState(
      hasPermission: hasPermission,
      formId: formId,
      nodeId: nodeId,
      actionId: actionId,
      recordId: recordId,
      recordType: ciTypeId,
      userInfo: userInfo,
      purposes: purposes,
      rawDefaults: _buildDefaultPayload(
        recordId: recordId,
        recordType: ciTypeId,
        userInfo: userInfo,
      ),
    );
  }

  @override
  Future<EmailApplySubmitResult> submitApplication({
    required EmailApplyFormState formState,
    required String accountPrefix,
    required String password,
    String purposeName = 'personal',
  }) async {
    final prefix = accountPrefix.trim();
    final accountError = validateEmailAccountPrefix(prefix);
    if (accountError != null) {
      return EmailApplySubmitResult(
        success: false,
        message: accountError,
        fieldErrors: [accountError],
      );
    }
    final pwdError = validateEmailPassword(password, accountPrefix: prefix);
    if (pwdError != null) {
      return EmailApplySubmitResult(
        success: false,
        message: pwdError,
        fieldErrors: [pwdError],
      );
    }

    final payload = <String, dynamic>{
      ...formState.rawDefaults,
      'id': formState.recordId,
      'type': formState.recordType,
      'source': 'mobile',
      'sqyt': purposeName,
      'emailaccount': prefix,
      'password': password,
      'hunaueducn': '@hunau.edu.cn',
      'stuhunaueducn': '@stu.hunau.edu.cn',
      'F202003161800030861': formState.accountRuleHint,
      'F202003161653130377': formState.passwordRuleHint,
    };

    // Execute form rule once before submit to align with mobile portal behavior.
    try {
      await _client.rpc('/v2/workorder/formRule/execute', [
        formState.formId,
        {'param': 'sqyt', 'type': 'fieldChange'},
        {'data': payload},
      ]);
    } catch (e) {
      _logger?.call(CampusLogLevel.warning, 'ehall formRule/execute ignored: $e');
    }

    final result = await _client.rpc('/v2/workorder/action/executeWithValidate', [
      formState.actionId,
      [
        {
          'id': formState.recordId,
          'type': formState.recordType,
          'node': formState.nodeId,
        },
        payload,
        {'service_catalog': serviceCatalogId},
      ],
      [formState.formId],
    ]);

    return parseSubmitResult(result);
  }

  /// Parses the response `result` from `/v2/workorder/action/executeWithValidate`.
  static EmailApplySubmitResult parseSubmitResult(dynamic result) {
    if (result is! Map) {
      return const EmailApplySubmitResult(
        success: false,
        message: '提交返回格式异常，请稍后重试',
      );
    }
    final map = Map<String, dynamic>.from(result);
    final state = map['state'] == true;
    if (state) {
      return const EmailApplySubmitResult(
        success: true,
        message: '电子邮箱申请已提交，请留意办事大厅审核结果',
      );
    }

    final messages = <String>[];
    final validate = map['validate'];
    if (validate is Map) {
      final formIssues = validate['form'];
      if (formIssues is List) {
        for (final issue in formIssues) {
          if (issue is Map) {
            final msg = (issue['message'] ?? issue['display_name'] ?? '')
                .toString()
                .trim();
            if (msg.isNotEmpty) messages.add(msg);
          }
        }
      }
      final fieldIssues = validate['fields'];
      if (fieldIssues is List) {
        for (final issue in fieldIssues) {
          if (issue is Map) {
            final msg = (issue['message'] ?? issue['display_name'] ?? '')
                .toString()
                .trim();
            if (msg.isNotEmpty) messages.add(msg);
          }
        }
      }
    }

    final joined = messages.isNotEmpty ? messages.join('\n') : '提交未通过校验，请检查填写内容';
    final alreadyApplied =
        joined.contains('已有一个企业邮箱') || joined.contains('只能申请一个邮箱');

    return EmailApplySubmitResult(
      success: false,
      message: joined,
      isAlreadyApplied: alreadyApplied,
      fieldErrors: messages,
    );
  }

  Future<List<EmailApplyPurpose>> _loadPurposes() async {
    try {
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
                    'value': purposeLookupTypeId,
                  },
                },
              ],
            },
          },
          'pageSize': 20,
          'pageIndex': 1,
        },
      ]);
      if (result is Map && result['data'] is List) {
        return (result['data'] as List)
            .whereType<Map>()
            .map((e) => EmailApplyPurpose.fromJson(Map<String, dynamic>.from(e)))
            .toList(growable: false);
      }
    } catch (e) {
      _logger?.call(CampusLogLevel.warning, 'Failed to load email purposes: $e');
    }
    return const [
      EmailApplyPurpose(
        id: 'de643ed2-6429-11ea-8858-43632a46d9e5',
        name: 'personal',
        displayName: '个人使用',
      ),
    ];
  }

  EmailApplyUserInfo _extractUserInfo(Map<String, dynamic> auth) {
    final source = auth.isNotEmpty ? auth : (_client.authUser ?? const {});
    final userId = (source['id'] ?? '').toString();
    final name = (source['display_name'] ?? source['name'] ?? '').toString();
    final studentId = (source['account'] ?? source['code'] ?? '').toString();

    String deptId = '';
    String deptName = '';
    final dept = source['department'];
    final xy = source['xy'];
    if (dept is Map) {
      deptId = (dept['id'] ?? '').toString();
      deptName = (dept['display_name'] ?? dept['name'] ?? '').toString();
    } else if (dept is String) {
      deptId = dept;
    }
    if (xy is Map) {
      if (deptId.isEmpty) deptId = (xy['id'] ?? '').toString();
      if (deptName.isEmpty) {
        deptName = (xy['display_name'] ?? xy['name'] ?? '').toString();
      }
    }

    final mobile = (source['mobile_phone'] ?? source['phone'] ?? '').toString();
    final userTypeMap = source['user_type'];
    final userTypeName = userTypeMap is Map
        ? (userTypeMap['display_name'] ?? userTypeMap['name'] ?? '').toString()
        : (userTypeMap ?? '').toString();
    final isStudent = !userTypeName.contains('教工') &&
        !userTypeName.contains('教师') &&
        !userTypeName.contains('老师');

    return EmailApplyUserInfo(
      userId: userId,
      name: name,
      studentId: studentId,
      departmentId: deptId,
      departmentName: deptName,
      mobilePhone: mobile,
      isStudent: isStudent,
    );
  }

  Map<String, dynamic> _buildDefaultPayload({
    required String recordId,
    required String recordType,
    required EmailApplyUserInfo userInfo,
  }) {
    return {
      'id': recordId,
      'type': recordType,
      'source': 'mobile',
      'apply_user': userInfo.userId,
      'F202003161650260041': null,
      'xm': userInfo.name,
      'xgh': userInfo.studentId,
      'bumen': userInfo.departmentId,
      'mobile_phone': userInfo.mobilePhone,
      'user_type': null,
      'emailtype': null,
      'F202003161651410925': null,
      'sqyt': 'personal',
      'usedepartment': null,
      'emailaccount': '',
      'hunaueducn': '@hunau.edu.cn',
      'stuhunaueducn': '@stu.hunau.edu.cn',
      'F202003161800030861': EmailApplyFormState.defaultAccountRuleHint,
      'password': '',
      'F202003161653130377': EmailApplyFormState.defaultPasswordRuleHint,
      'F202008261748270574': null,
      'bmld': null,
    };
  }
}
