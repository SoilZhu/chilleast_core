import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';

import '../auth/campus_endpoints.dart';
import '../contracts/campus_exception.dart';
import '../contracts/email_apply_gateway.dart';
import '../contracts/host_ports.dart';
import '../models/email_apply_models.dart';
import 'repair_gateway_impl.dart';

/// Pure-Dart implementation of [EmailApplyGateway] backed by HUNAU ehall's
/// Chaoxing OAuth2 + JSON-RPC 2.0 mobile API.
class EmailApplyGatewayImpl implements EmailApplyGateway {
  EmailApplyGatewayImpl({
    required Dio dio,
    CampusLogger? logger,
    String userAgent = CampusEndpoints.chaoxingUserAgent,
  })  : _dio = dio,
        _logger = logger,
        _userAgent = userAgent;

  static const String serviceCatalogId = '8431e774-642a-11ea-885f-93c5bc182ae4';
  static const String defaultFormId = 'a6d21eb7-ddd5-494f-8977-c7f118abae47';
  static const String defaultNodeId = '8a044d55-f878-11ee-a6c7-57c680b603b6';
  static const String defaultActionId = '8b019e1e-f878-11ee-a708-f799358612a3';
  static const String defaultCiTypeId = '94b0301a-26c2-11ea-b1d3-fb66eaf97871';
  static const String purposeLookupTypeId =
      'bbde123e-6429-11ea-8853-d33a5fbd0cac';

  final Dio _dio;
  final CampusLogger? _logger;
  final String _userAgent;

  Map<String, dynamic>? _cachedAuthUser;

  /// Ensures an active ehall `sid` session using Chaoxing OAuth2 -> `loginRelax`.
  Future<Map<String, dynamic>> ensureSession({bool forceRefresh = false}) async {
    if (!forceRefresh) {
      final existing = await _checkAuthenticated();
      if (existing != null) {
        _cachedAuthUser = existing;
        return existing;
      }
    }

    _logger?.call(CampusLogLevel.info, 'Exchanging Chaoxing OAuth2 for ehall session');
    final callbackUri = await _followOAuthAuthorize(
      Uri.parse(CampusEndpoints.ehallOAuthUrl),
    );
    final qp = callbackUri.queryParameters;
    final code = qp['code'] ?? '';
    if (code.isEmpty) {
      throw const AuthorizationException(
        '获取办事大厅登录凭证失败（未返回 OAuth code），请确认学习通登录状态',
      );
    }

    final state = qp['state'] ?? '128516';
    final loginParams = <String, dynamic>{
      'id': 'id',
      'code': code,
      'state': state,
      'cb_url': '%23%2Fcommon',
      'agent': 'chaoxing',
      'params': {
        'appId': qp['appId'] ?? 'b90d1387d9ea42e7bba56450e6eb7087',
        'appKey': qp['appKey'] ?? 'I7JYq0kU87gKgF2b',
        'code': code,
        'fidEnc': qp['fidEnc'] ?? 'a915b52ee0aa18ad',
        'formid': qp['formid'] ?? '',
        'mappId': qp['mappId'] ?? '4311705',
        'state': state,
        'uid': qp['uid'] ?? '22073114',
        'useragent': qp['useragent'] ?? 'chaoxing',
      },
    };

    final loginRes = await _rpcWithResponse(
      '/v2/mobile/access/userInfo/loginRelax',
      [loginParams],
      referer: callbackUri.toString(),
    );
    final result = loginRes.result;
    if (result is! Map<String, dynamic> || result.isEmpty) {
      throw const AuthorizationException('办事大厅登录换票失败，返回结果为空');
    }
    final setCookieNames = (loginRes.setCookies)
        .map((c) => c.split('=').first.trim())
        .where((n) => n.isNotEmpty)
        .toList(growable: false);
    final check = await _checkAuthenticated();
    _logger?.call(
      CampusLogLevel.info,
      'ehall loginRelax ok (userKeys=${result.keys.length}, setCookieNames=$setCookieNames, authenticatedAfter=${check != null})',
    );
    _cachedAuthUser = result;
    return result;
  }

  @override
  Future<EmailApplyFormState> loadFormState({bool forceRefresh = false}) async {
    final authUser = await ensureSession(forceRefresh: forceRefresh);

    final hasPowerRaw = await _rpc(
      '/v2/workorder/serviceitem/card/havePower',
      [serviceCatalogId],
    );
    final hasPermission = hasPowerRaw == true;
    _logger?.call(CampusLogLevel.info, 'ehall havePower=$hasPowerRaw');

    final nodeRaw = await _rpc(
      '/v2/workorder/orderConfig/getNodeByServiceCatalog',
      [serviceCatalogId],
    );
    final nodeId = (nodeRaw is String && nodeRaw.isNotEmpty)
        ? nodeRaw
        : defaultNodeId;

    final recordId = _generateUuidV4();
    final formResult = await _rpc(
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
    final actionsRaw = await _rpc('/v2/workorder/action/list', [nodeId, '']);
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
      await _rpc('/v2/workorder/formRule/execute', [
        formState.formId,
        {'param': 'sqyt', 'type': 'fieldChange'},
        {'data': payload},
      ]);
    } catch (e) {
      _logger?.call(CampusLogLevel.warning, 'ehall formRule/execute ignored: $e');
    }

    final result = await _rpc('/v2/workorder/action/executeWithValidate', [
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

  Future<Map<String, dynamic>?> _checkAuthenticated() async {
    try {
      final result = await _rpc('/v2/login/isAuthenticated', null);
      if (result is Map && result.isNotEmpty) {
        return Map<String, dynamic>.from(result);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<Uri> _followOAuthAuthorize(Uri startUri) async {
    var current = startUri;
    for (var hop = 0; hop < 6; hop++) {
      final response = await _dio.get<dynamic>(
        current.toString(),
        options: Options(
          followRedirects: false,
          validateStatus: (status) => status != null && status < 400,
          responseType: ResponseType.plain,
          headers: {
            'User-Agent': _userAgent,
          },
        ),
      );

      final location = response.headers.value('location');
      if (location == null || location.isEmpty) {
        return current;
      }
      final next = current.resolve(location);
      if (next.host == 'ehall.hunau.edu.cn' &&
          next.queryParameters.containsKey('code')) {
        return next;
      }
      current = next;
    }
    return current;
  }

  Future<List<EmailApplyPurpose>> _loadPurposes() async {
    try {
      final result = await _rpc('/v2/cmdb/meta/lookup/page', [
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

  Future<dynamic> _rpc(
    String method,
    List<dynamic>? params, {
    String? referer,
  }) async {
    return (await _rpcWithResponse(method, params, referer: referer)).result;
  }

  Future<({dynamic result, List<String> setCookies})> _rpcWithResponse(
    String method,
    List<dynamic>? params, {
    String? referer,
  }) async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final url = '${CampusEndpoints.ehallRpcUrl}?p=$method&t=$ts';
    final body = <String, dynamic>{
      'jsonrpc': '2.0',
      'method': method,
      'id': '1',
      if (params != null) 'params': params,
    };
    final stamp = RepairGatewayImpl.computeStamp(body, ts);

    final response = await _dio.post<dynamic>(
      url,
      data: body,
      options: Options(
        contentType: Headers.jsonContentType,
        responseType: ResponseType.plain,
        headers: {
          'Accept': '*/*',
          'User-Agent': _userAgent,
          'Origin': CampusEndpoints.ehallBaseUrl,
          'Referer': referer ?? '${CampusEndpoints.ehallBaseUrl}/mobile/index.html',
          'X-Requested-With': 'XMLHttpRequest',
          'X-User-Lang': 'zh-CN',
          'X-SR-A': stamp,
        },
      ),
    );

    final raw = response.data;
    final decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is! Map) {
      _logger?.call(
        CampusLogLevel.warning,
        'ehall RPC $method unexpected response (status=${response.statusCode}, type=${raw.runtimeType})',
      );
      throw CampusException(
        '办事大厅接口返回格式异常（$method, HTTP ${response.statusCode}）',
      );
    }
    final map = Map<String, dynamic>.from(decoded);
    final error = map['error'];
    if (error != null) {
      final msg = error is Map
          ? (error['message'] ?? error.toString()).toString()
          : error.toString();
      _logger?.call(
        CampusLogLevel.warning,
        'ehall RPC $method error: $msg',
      );
      throw CampusException('办事大厅请求失败：$msg');
    }
    return (
      result: map['result'],
      setCookies: response.headers['set-cookie'] ?? const <String>[],
    );
  }

  EmailApplyUserInfo _extractUserInfo(Map<String, dynamic> auth) {
    final source = auth.isNotEmpty ? auth : (_cachedAuthUser ?? const {});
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

  static String _generateUuidV4() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int start, int end) =>
        bytes.sublist(start, end).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
  }
}
