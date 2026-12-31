import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../contracts/campus_exception.dart';
import '../contracts/repair_gateway.dart';
import '../models/repair_models.dart';
import '_relax_stamp.dart';
import '_repair_rpc_mixin.dart';
import '_single_flight.dart';
import 'repair_catalogs.dart';

/// Pure-Dart implementation of [RepairGateway] talking to `bxpt.hunau.edu.cn`.
class RepairGatewayImpl with RepairRpcMixin implements RepairGateway {
  RepairGatewayImpl({
    required Dio dio,
    String? Function()? getUid,
    String? Function()? getRealName,
    String? Function()? getUsername,
    Future<void> Function()? reauthenticate,
    Future<void> Function()? clearDomainCookies,
    String baseUrl = defaultBaseUrl,
    String ssoUrl = defaultSsoUrl,
  })  : _dio = dio,
        _getUid = getUid,
        _getRealName = getRealName,
        _getUsername = getUsername,
        _reauthenticate = reauthenticate,
        _clearDomainCookies = clearDomainCookies,
        _baseUrl = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl,
        _ssoUrl = ssoUrl;

  static const String defaultBaseUrl = 'https://bxpt.hunau.edu.cn';
  static const String defaultSsoUrl =
      'https://sso.hunau.edu.cn/cas/login?service=http%3A%2F%2Fbxpt.hunau.edu.cn%2Frelax%2Fsso%2Fcas%2Flogin';
  static const catalogs = RepairCatalogs.catalogs;

  final Dio _dio;
  final String? Function()? _getUid;
  final String? Function()? _getRealName;
  final String? Function()? _getUsername;
  final Future<void> Function()? _reauthenticate;
  final Future<void> Function()? _clearDomainCookies;
  final String _baseUrl;
  final String _ssoUrl;

  String? _bxptUserId;

  @override
  String? get bxptUserId => _bxptUserId;

  @override
  String get repairUid => _bxptUserId ?? _getUid?.call() ?? '';

  @override
  String get repairRealName => _getRealName?.call() ?? '';

  @override
  String get repairUsername => _getUsername?.call() ?? '';

  @override
  Future<dynamic> invokeRepairRpc(String path, dynamic params) =>
      _rpc(path, params);

  @override
  Future<void> prepareRepairOrdersSession() =>
      _sessionCoordinator.ensureSession();

  @override
  Future<void> prepareRepairFormSession() async {}

  @override
  Future<void> prepareDraftAttachmentsSession() =>
      _sessionCoordinator.ensureSession();

  @override
  Future<void> prepareOrderDetailSession() =>
      _sessionCoordinator.ensureSession();

  @override
  Future<void> prepareExecuteActionSession() =>
      _sessionCoordinator.ensureSession();

  late final SingleFlightCoordinator _sessionCoordinator =
      SingleFlightCoordinator(
    establishSession: ({required bool force}) =>
        _establishRepairSession(skipReuse: force),
    onInvalidate: () => _bxptUserId = null,
  );

  @override
  void invalidateSession() => _sessionCoordinator.reset();

  Future<void> ensureSession({bool force = false}) =>
      _sessionCoordinator.ensureSession(force: force);

  Future<dynamic> rpc(String path, dynamic params) => _rpc(path, params);

  Future<dynamic> rpcRaw(
    String path,
    dynamic params, {
    bool batch = false,
  }) =>
      _rpcRaw(path, params, batch: batch);

  static String computeStamp(dynamic payload, int timestamp) =>
      computeRelaxStamp(payload, timestamp);

  static bool _isUnauthorizedError(Object e) {
    if (e is SessionExpiredException || e is AuthorizationException) {
      return true;
    }
    if (e is CampusException) {
      final code = e.code;
      final msg = e.message;
      return code == '401' ||
          code == '403' ||
          msg.contains('未登录') ||
          msg.contains('not login') ||
          msg.contains('未授权') ||
          msg.contains('凭证交换失败') ||
          msg.contains('会话已过期') ||
          msg.contains('会话已失效');
    }
    return false;
  }

  Future<void> _establishRepairSession({bool skipReuse = false}) async {
    if (!skipReuse) {
      try {
        final identity = await _rpcRaw('/v2/login/isAuthenticated', null);
        if (identity is Map && identity['id'] != null) {
          _bxptUserId = identity['id']?.toString();
          return;
        }
      } catch (_) {}
    }

    try {
      await _clearDomainCookies?.call();
    } catch (_) {}

    await _exchangeCasTicket();

    try {
      final identity = await _rpcRaw('/v2/login/isAuthenticated', null);
      if (identity is Map && identity['id'] != null) {
        _bxptUserId = identity['id']?.toString();
        return;
      }
    } catch (_) {}

    final reauthenticate = _reauthenticate;
    if (reauthenticate != null) {
      try {
        await reauthenticate();
        try {
          await _clearDomainCookies?.call();
        } catch (_) {}
        await _exchangeCasTicket();
        final refreshedIdentity =
            await _rpcRaw('/v2/login/isAuthenticated', null);
        if (refreshedIdentity is Map && refreshedIdentity['id'] != null) {
          _bxptUserId = refreshedIdentity['id']?.toString();
          return;
        }
      } catch (_) {}
    }

    throw const SessionExpiredException(
      '报修平台登录凭证交换失败，请返回个人中心重新登录后重试',
      '401',
    );
  }

  Future<void> _exchangeCasTicket() async {
    var current = Uri.parse(_ssoUrl);
    final baseHost = Uri.parse(_baseUrl).host;
    for (var i = 0; i < 8; i++) {
      final response = await _dio.getUri<dynamic>(
        current,
        options: Options(
          responseType: ResponseType.plain,
          followRedirects: false,
          validateStatus: (status) => status != null && status < 500,
          receiveTimeout: const Duration(seconds: 25),
          headers: const {
            'Accept':
                'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          },
        ),
      );
      final location = response.headers.value('location');
      if (location == null || location.isEmpty) break;
      var next = current.resolve(location);
      if (next.host == baseHost && next.scheme == 'http') {
        next = next.replace(scheme: 'https');
      }
      if (next == current) break;
      current = next;
    }
  }

  Future<dynamic> _rpc(String path, dynamic params) {
    return _sessionCoordinator.runWithSessionRetry(
      () => _rpcRaw(path, params),
      shouldRetryError: _isUnauthorizedError,
    );
  }

  Future<dynamic> _rpcRaw(
    String path,
    dynamic params, {
    bool batch = false,
  }) async {
    final payload = batch
        ? params
        : {'jsonrpc': '2.0', 'method': path, 'id': '1', 'params': params};
    final now = DateTime.now().millisecondsSinceEpoch;
    final stamp = computeStamp(payload, now);
    final response = await _dio.post<dynamic>(
      '$_baseUrl/relax/mobile/rpc',
      queryParameters: {'p': path, 't': now},
      data: payload,
      options: Options(
        contentType: Headers.jsonContentType,
        responseType: ResponseType.plain,
        receiveTimeout: const Duration(seconds: 25),
        headers: {
          'Origin': _baseUrl,
          'Referer': '$_baseUrl/relax/mobile/index.html',
          'X-Requested-With': 'XMLHttpRequest',
          'X-User-Lang': 'zh-CN',
          'X-SR-A': stamp,
          'Accept': '*/*',
        },
      ),
    );

    dynamic body = response.data;
    if (body is String) {
      final rawBody = body;
      try {
        body = jsonDecode(rawBody);
      } catch (_) {
        try {
          body = jsonDecode(utf8.decode(base64Decode(rawBody)));
        } catch (_) {}
      }
    }
    if (body is List) {
      return body.map((e) => e is Map ? e['result'] : e).toList();
    }
    if (body is! Map) {
      if (response.statusCode == 401 ||
          response.statusCode == 302 ||
          (response.data is String &&
              ((response.data as String).contains('cas/login') ||
                  (response.data as String).contains('<html')))) {
        throw const SessionExpiredException('报修会话已过期，请重新登录', '401');
      }
      throw const UpstreamChangedException('报修平台暂时不可用，请稍后重试');
    }
    if (body['error'] != null) {
      final err = body['error'];
      final errCode = err is Map && err['code'] != null
          ? '${err['code']}'
          : (response.statusCode == 401 ? '401' : null);
      final msg = err is Map
          ? (err['message'] ?? err['data'] ?? '').toString()
          : err.toString();
      if (errCode == '401' || errCode == '403') {
        throw SessionExpiredException(
          msg.isNotEmpty ? '报修服务异常: $msg' : '报修会话已过期，请重新登录',
          errCode,
        );
      }
      throw CampusException(
        msg.isNotEmpty ? '报修服务异常: $msg' : '报修平台暂时不可用，请稍后重试',
        code: errCode,
      );
    }
    return body['result'];
  }

  @override
  Future<Uint8List?> fetchAuthenticatedImageBytes(String url) async {
    final res = await _dio.get<List<int>>(
      url,
      options: Options(
        responseType: ResponseType.bytes,
        headers: {
          'Referer': '$_baseUrl/relax/mobile/index.html',
        },
      ),
    );
    final data = res.data;
    if (data == null || data.isEmpty) return null;
    final contentType = res.headers.value('content-type') ?? '';
    if (res.statusCode != 200 ||
        (!contentType.toLowerCase().startsWith('image/') &&
            !contentType.toLowerCase().startsWith('application/octet-stream') &&
            contentType.isNotEmpty)) {
      return null;
    }
    return Uint8List.fromList(data);
  }

  @override
  Future<RepairAttachment> uploadAttachment(
    RepairFormSession session,
    RepairField field, {
    required List<int> bytes,
    required String fileName,
  }) {
    return _sessionCoordinator.runWithSessionRetry(
      () async {
        final instance = '${session.instanceId}-${field.name}';
        final formData = FormData.fromMap({
          'uploadFile': MultipartFile.fromBytes(bytes, filename: fileName),
          'fileName': 'uploadFile',
          'subsystem': 'eui',
          'instance': instance,
        });

        final tm = DateTime.now().millisecondsSinceEpoch;
        final response = await _dio.post<dynamic>(
          '$_baseUrl/relax/mobile/rpc?tm=$tm&method=/v2/file/upload',
          data: formData,
          options: Options(
            headers: {
              'Origin': _baseUrl,
              'Referer': '$_baseUrl/relax/mobile/index.html',
              'X-Requested-With': 'XMLHttpRequest',
            },
          ),
        );

        dynamic resData = response.data;
        if (resData is String) {
          try {
            resData = jsonDecode(resData);
          } catch (_) {}
        }

        if (resData is! Map) {
          if (response.statusCode == 401 ||
              response.statusCode == 302 ||
              (response.data is String &&
                  ((response.data as String).contains('cas/login') ||
                      (response.data as String).contains('<html')))) {
            throw const SessionExpiredException('报修会话已过期，请重新登录', '401');
          }
          throw const UpstreamChangedException('上传附件失败，服务器未返回有效数据');
        }
        if (resData['error'] != null) {
          final err = resData['error'];
          final errCode = err is Map && err['code'] != null
              ? '${err['code']}'
              : (response.statusCode == 401 ? '401' : null);
          final msg = err is Map
              ? (err['message'] ?? err['data'] ?? '').toString()
              : err.toString();
          throw CampusException(
            msg.isNotEmpty ? '上传附件失败: $msg' : '上传附件失败，服务器未返回有效数据',
            code: errCode,
          );
        }

        final attachment =
            RepairAttachment.fromJson(resData.cast<String, dynamic>());

        try {
          final user = repairRealName.isNotEmpty ? repairRealName : '用户';
          final logRes = await _rpc('/v2/cmdb/ci/create', [
            {
              'type': '737fb2a0-a9a5-41fd-b36f-d32d604e2128',
              'create_user': repairUid,
              'description':
                  '$user在“开始“节点，上传附件\$\$"${attachment.fileName}"\$\$<<rpc?method=/v2/file/download&id=${attachment.id}>>',
            },
          ]);
          if (logRes != null) {
            await _rpc('/v2/cmdb/relation/create', [
              {
                'type': '42e2bb1d-2d74-4cc7-a53b-ba5413b14792',
                'source': session.instanceId,
                'destination': '$logRes',
              },
            ]);
          }
        } catch (_) {}

        return attachment;
      },
      shouldRetryError: _isUnauthorizedError,
    );
  }

  @override
  Future<void> deleteAttachment(String fileId) async {
    await _sessionCoordinator.ensureSession();
    try {
      await _rpc('/v2/file/deleteById', [fileId]);
    } catch (e, st) {
      if (e is CampusException) rethrow;
      throw CampusException('删除附件失败: $e', cause: e, stackTrace: st);
    }
  }
}
