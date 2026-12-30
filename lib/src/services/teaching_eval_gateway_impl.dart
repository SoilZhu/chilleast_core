import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';

import '../contracts/campus_exception.dart';
import '../contracts/teaching_eval_gateway.dart';
import '../crypto/teaching_eval_crypto.dart';
import '../models/teaching_eval_models.dart';

/// Pure-Dart implementation of [TeachingEvalGateway] for `jxpj.hunau.edu.cn`
/// (MyCOS v4.8.0).
class TeachingEvalGatewayImpl implements TeachingEvalGateway {
  TeachingEvalGatewayImpl({
    required Dio dio,
    this.baseUrl = defaultBaseUrl,
    this.defaultOauthUrl = defaultOauthAuthorizeUrl,
    DateTime Function()? clock,
    Random? random,
  })  : _dio = dio,
        _clock = clock ?? DateTime.now,
        _random = random;

  static const String defaultBaseUrl = 'https://jxpj.hunau.edu.cn';
  static const String defaultOauthAuthorizeUrl =
      'https://auth.chaoxing.com/connect/oauth2/authorize?appid=856e61b871b4445fb53ec959cd3db659&redirect_uri=https%3A%2F%2Fjxpj.hunau.edu.cn%2Fwx%2F%3Funiversitycode%3D10537%26appId%3D856e61b871b4445fb53ec959cd3db659%26appKey%3DqpeW5i35D6y673fs%26uid%3D67661390%26fidEnc%3Da915b52ee0aa18ad%26formid%3Dnull%26mappId%3D8056745&response_type=code&scope=snsapi_base&state=128516';

  static const String _wxOriginPage =
      'https://jxpj.hunau.edu.cn/wx/ver4.8.0/index.html#/user/init';

  final Dio _dio;
  final String baseUrl;
  final String defaultOauthUrl;
  final DateTime Function() _clock;
  final Random? _random;

  final String _clientId = _generateClientId();
  TeachingEvalSession? _session;
  TeachingEvalPublicKey? _cachedPublicKey;

  TeachingEvalSession? get currentSession => _session;

  /// Clears cached session and RSA public key.
  void resetSession() {
    _session = null;
    _cachedPublicKey = null;
  }

  /// Directly exchanges an already-obtained OAuth redirect `token` fragment
  /// value (e.g. captured from WebView fallback) for a [TeachingEvalSession].
  Future<TeachingEvalSession> authenticateWithOnlyKey(String onlyKey) async {
    final json = await _postEncrypted(
      path: '/apiservice/Login/GetUserContextByToken',
      serviceType: 'apiservice',
      apiName: 'Login/GetUserContextByToken',
      requestParams: onlyKey,
      includeSession: false,
    );
    final token = '${json['Token'] ?? ''}';
    final value = json['Value'];
    if (token.isEmpty || value is! Map<String, dynamic>) {
      throw const AuthException('教学评价登录态交换失败，请稍后重试');
    }
    _session = TeachingEvalSession.fromJson(value, token: token);
    _cachedPublicKey = null;
    return _session!;
  }

  @override
  Future<TeachingEvalSession> authenticate({String? oauthAuthorizeUrl}) async {
    final onlyKey = await _followOauthForOnlyKey(
      oauthAuthorizeUrl ?? defaultOauthUrl,
    );
    return authenticateWithOnlyKey(onlyKey);
  }

  Future<String> _followOauthForOnlyKey(String startUrl) async {
    var currentUrl = startUrl;
    for (var hop = 0; hop < 8; hop++) {
      final uri = Uri.parse(currentUrl);
      final tokenFromCurrent = _extractFragmentToken(uri);
      if (tokenFromCurrent != null && tokenFromCurrent.isNotEmpty) {
        return tokenFromCurrent;
      }

      final response = await _dio.get<dynamic>(
        currentUrl,
        options: Options(
          followRedirects: false,
          validateStatus: (status) => status != null && status < 500,
          responseType: ResponseType.plain,
        ),
      );

      final location = response.headers.value('location');
      if (location == null || location.isEmpty) {
        throw const SessionExpiredException(
          '未能从超星授权获取教评凭证，请先在网页版完成登录',
        );
      }
      final nextUri = uri.resolve(location);
      final tokenFromNext = _extractFragmentToken(nextUri);
      if (tokenFromNext != null && tokenFromNext.isNotEmpty) {
        return tokenFromNext;
      }
      currentUrl = nextUri.toString();
    }
    throw const SessionExpiredException('教评授权跳转次数过多，请使用网页版登录');
  }

  static String? _extractFragmentToken(Uri uri) {
    final direct = uri.queryParameters['token'];
    if (direct != null && direct.isNotEmpty) return direct;
    final fragment = uri.fragment;
    final qIdx = fragment.indexOf('?');
    if (qIdx < 0) return null;
    final queryPart = fragment.substring(qIdx + 1);
    return Uri.splitQueryString(queryPart)['token'];
  }

  @override
  Future<List<TeachingEvalTaskSummary>> fetchTaskSummaries({
    String? semester,
    String status = 'UnFinished',
  }) async {
    final session = _requireSession();
    final json = await _postEncrypted(
      path: '/service/apis.do?ApiName=Mycos.JP.MyTask.MyTask.GetMyTaskItemByAnswerStatus',
      apiName: 'Mycos.JP.MyTask.MyTask.GetMyTaskItemByAnswerStatus',
      pageContext: const {'PageIndex': 1, 'PageSize': 50},
      requestParams: {
        'IsIncludeHistorySemester': 1,
        'Semester': semester ?? session.currentSemester,
        'Status': status,
        'Source': 'wx',
      },
    );
    final value = json['Value'];
    if (value is! Map<String, dynamic>) {
      throw const UpstreamChangedException('教评任务列表返回格式异常');
    }
    final items = (value['Items'] as List?) ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(TeachingEvalTaskSummary.fromJson)
        .toList();
  }

  @override
  Future<List<TeachingEvalItem>> fetchTaskItems({
    required TeachingEvalTaskSummary task,
    required bool answered,
    int pageSize = 100,
  }) async {
    final path = answered
        ? '/questionnaire/FinalMyTask/GetMyTaskItemDetailHadAnswerAsync'
        : '/questionnaire/FinalMyTask/GetMyTaskItemDetailAsync';
    final apiName = answered
        ? 'FinalMyTask/GetMyTaskItemDetailHadAnswerAsync'
        : 'FinalMyTask/GetMyTaskItemDetailAsync';

    final json = await _postEncrypted(
      path: path,
      serviceType: 'questionnaire',
      apiName: apiName,
      includeSemester: true,
      pageContext: {'PageIndex': 1, 'PageSize': pageSize},
      requestParams: {
        'EvaType': task.evaType,
        'EvaCode': task.ownerCode,
        'StatusNew': 1,
        'TaskId': task.taskId,
      },
    );
    final value = json['Value'];
    if (value is! Map<String, dynamic>) {
      throw const UpstreamChangedException('教评课程列表返回格式异常');
    }
    final items = (value['Items'] as List?) ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map((e) => TeachingEvalItem.fromJson(e, isAnswered: answered))
        .toList();
  }

  @override
  Future<TeachingEvalFormBundle> fetchFormBundle({
    required TeachingEvalTaskSummary task,
    required TeachingEvalItem item,
  }) async {
    final session = _requireSession();

    final findRes = await _postEncrypted(
      path: '/questionnaire/FinalTaskAndQuestionnaire/FindAsync',
      serviceType: 'questionnaire',
      apiName: 'FinalTaskAndQuestionnaire/FindAsync',
      includeSemester: true,
      requestParams: {
        'QuestionnaireType': item.evaType,
        'TaskId': task.taskId,
      },
    );
    final findValue = findRes['Value'];
    final allowModify = findValue is Map<String, dynamic> &&
        findValue['IsAllowStudentModifyAnswer'] == true;

    final headerRes = await _postEncrypted(
      path: '/questionnaire/FinalTaskAndQuestionnaire/GetFinalQuestionnaireHeaderAsync',
      serviceType: 'questionnaire',
      apiName: 'FinalTaskAndQuestionnaire/GetFinalQuestionnaireHeaderAsync',
      includeSemester: true,
      requestParams: {
        'PersonCode': item.personCode,
        'QuestionnaireId': item.questionnaireId,
        'QId': item.questionnaireId,
        'QuestionnaireType': item.evaType,
        'CourseCode': item.courseCode,
        'TaskId': '${task.taskId}',
      },
    );
    final headerValue = headerRes['Value'];
    if (headerValue is! Map<String, dynamic>) {
      throw const UpstreamChangedException('问卷配置返回格式异常');
    }
    final header = TeachingEvalHeader.fromJson(
      headerValue,
      isAllowStudentModifyAnswer: allowModify,
    );

    final questionnaireRes = await _postEncrypted(
      path: '/questionnaire/FinalTaskAndQuestionnaire/GetFinalQuestionnaireAsync',
      serviceType: 'questionnaire',
      apiName: 'FinalTaskAndQuestionnaire/GetFinalQuestionnaireAsync',
      includeSemester: true,
      requestParams: {
        'QuestionnaireType': item.evaType,
        'Id': item.questionnaireId,
      },
    );
    final qValue = questionnaireRes['Value'];
    if (qValue is! Map<String, dynamic>) {
      throw const UpstreamChangedException('问卷题目返回格式异常');
    }
    final questionnaire = TeachingEvalQuestionnaire.fromJson(qValue);

    List<TeachingEvalTagGroup> tagGroups = const [];
    try {
      final tagRes = await _postEncrypted(
        path: '/questionnaire/public/textTag/GetTextTagList',
        serviceType: 'questionnaire',
        apiName: 'public/textTag/GetTextTagList',
        includeSemester: true,
        requestParams: {
          'TypeCode': item.evaType,
          'UniversityCode': session.universityCode,
          'textTagTypeList': [1, 2],
          'rangeType': 1,
        },
      );
      final tagValue = tagRes['Value'];
      if (tagValue is List) {
        tagGroups = tagValue
            .whereType<Map<String, dynamic>>()
            .map(TeachingEvalTagGroup.fromJson)
            .toList()
          ..sort((a, b) => a.subTypeSort.compareTo(b.subTypeSort));
      }
    } catch (_) {
      // Quick tags are optional UI sugar; don't block the evaluation form.
    }

    return TeachingEvalFormBundle(
      header: header,
      questionnaire: questionnaire,
      tagGroups: tagGroups,
      resolvedDetailId: header.resolveDetailId(item),
    );
  }

  @override
  Future<TeachingEvalQuestionnaire> fetchSubmittedAnswer({
    required TeachingEvalItem item,
    int? taskId,
  }) async {
    var detailId = item.detailId;
    if (detailId <= 0 && taskId != null) {
      final headerRes = await _postEncrypted(
        path: '/questionnaire/FinalTaskAndQuestionnaire/GetFinalQuestionnaireHeaderAsync',
        serviceType: 'questionnaire',
        apiName: 'FinalTaskAndQuestionnaire/GetFinalQuestionnaireHeaderAsync',
        includeSemester: true,
        requestParams: {
          'PersonCode': item.personCode,
          'QuestionnaireId': item.questionnaireId,
          'QId': item.questionnaireId,
          'QuestionnaireType': item.evaType,
          'CourseCode': item.courseCode,
          'TaskId': '$taskId',
        },
      );
      final headerValue = headerRes['Value'];
      if (headerValue is Map<String, dynamic>) {
        detailId =
            TeachingEvalHeader.fromJson(headerValue).resolveDetailId(item);
      }
    }
    final res = await _postEncrypted(
      path: '/questionnaire/FinalTaskAndQuestionnaire/GetFinalQuestionnaireAnswerAsync',
      serviceType: 'questionnaire',
      apiName: 'FinalTaskAndQuestionnaire/GetFinalQuestionnaireAnswerAsync',
      includeSemester: true,
      requestParams: {
        'QuestionnaireId': item.questionnaireId,
        'PersonCode': item.personCode,
        'QuestionnaireType': item.evaType,
        'Id': item.questionnaireId,
        'DetailId': detailId,
      },
    );
    final value = res['Value'];
    if (value is! Map<String, dynamic>) {
      throw const UpstreamChangedException('已评详情返回格式异常');
    }
    return TeachingEvalQuestionnaire.fromJson(value);
  }

  @override
  Future<void> submitAnswer({
    required TeachingEvalItem item,
    required int version,
    required int totalAnsweredSeconds,
    required List<TeachingEvalSubjectAnswer> subjects,
    String? evaluateReason,
  }) async {
    final pubKey = await _ensurePublicKey();
    final rawAuth = '${item.detailId}&${item.personCode}';
    final authKey = TeachingEvalCrypto.encryptAuthKey(
      rawAuth,
      publicKeyHex: pubKey.publicKeyHex,
      modulusHex: pubKey.modulusHex,
      random: _random,
    );

    final trimmedReason = evaluateReason?.trim();
    final params = <String, dynamic>{
      'DetailId': item.detailId,
      'QuestionnaireId': item.questionnaireId,
      'QuestionnaireType': item.evaType,
      'Version': version,
      'PersonCode': item.personCode,
      'TotalAnsweredSecond': totalAnsweredSeconds,
      'ClientType': 1,
      'Subjects': subjects.map((e) => e.toJson()).toList(),
      if (trimmedReason != null && trimmedReason.isNotEmpty)
        'QTResultValue': jsonEncode({'EvaluateReason': trimmedReason}),
      'AuthKey': authKey,
      'IsChange': 0,
    };

    final res = await _postEncrypted(
      path: '/service/apis.do?ApiName=Mycos.JP.Questionnaire.SaveAnswer',
      apiName: 'Mycos.JP.Questionnaire.SaveAnswer',
      includeSemester: true,
      requestParams: params,
    );

    final ok = res['Value'] == true || res['Success'] == true;
    if (!ok) {
      final msg = '${res['Message'] ?? ''}'.trim();
      throw CampusException(msg.isNotEmpty ? msg : '提交教学评价失败');
    }
  }

  Future<TeachingEvalPublicKey> _ensurePublicKey() async {
    final cached = _cachedPublicKey;
    if (cached != null &&
        cached.publicKeyHex.isNotEmpty &&
        cached.modulusHex.isNotEmpty) {
      return cached;
    }
    final res = await _postEncrypted(
      path: '/apiservice/Login/GetPublicKey',
      serviceType: 'apiservice',
      apiName: 'Login/GetPublicKey',
      includeSemester: true,
      requestParams: const <String, dynamic>{},
    );
    final value = res['Value'];
    if (value is! Map<String, dynamic>) {
      throw const UpstreamChangedException('获取教评提交公钥失败');
    }
    final key = TeachingEvalPublicKey.fromJson(value);
    if (key.publicKeyHex.isEmpty || key.modulusHex.isEmpty) {
      throw const UpstreamChangedException('教评提交公钥字段缺失');
    }
    _cachedPublicKey = key;
    return key;
  }

  Future<Map<String, dynamic>> _postEncrypted({
    required String path,
    required String apiName,
    required Object requestParams,
    String? serviceType,
    bool includeSession = true,
    bool includeSemester = false,
    Map<String, dynamic>? pageContext,
  }) async {
    final session = includeSession ? _requireSession() : null;
    final systemParams = <String, dynamic>{
      if (includeSemester && session != null)
        'Semester': session.currentSemester,
      'DegreeLevel': session?.degreeLevel ?? 0,
      if (session != null) 'Token': session.token,
      if (session != null) 'UserCode': session.userCode,
      if (session != null) 'UniversityCode': session.universityCode,
      'ClientTime': _formatClientTime(_clock()),
      'ClientId': _clientId,
      'ClientType': 1,
      if (serviceType != null) 'SERVICE_TYPE': serviceType,
      'ApiName': apiName,
      if (pageContext != null) 'PageContext': pageContext,
      'RequestOriginPageAddress': _wxOriginPage,
    };

    final body = TeachingEvalCrypto.encryptRequestPayload({
      'SystemParams': systemParams,
      'RequestParams': requestParams,
    });

    final url = path.startsWith('http') ? path : '$baseUrl$path';
    final Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        url,
        data: body,
        options: Options(
          contentType: 'application/json; charset=utf-8',
          responseType: ResponseType.plain,
        ),
      );
    } on DioException catch (e, st) {
      throw NetworkFailureException(
        '教评接口请求失败：${e.message ?? e.type.name}',
        null,
        e,
        st,
      );
    }

    final raw = response.data;
    final Map<String, dynamic> decoded;
    if (raw is Map<String, dynamic>) {
      decoded = raw;
    } else if (raw is String && raw.trim().isNotEmpty) {
      try {
        final parsed = jsonDecode(raw);
        if (parsed is! Map<String, dynamic>) {
          throw const UpstreamChangedException('教评接口返回非 JSON 对象');
        }
        decoded = parsed;
      } catch (e, st) {
        if (e is CampusException) rethrow;
        throw UpstreamChangedException(
          '教评接口响应解析失败',
          null,
          e,
          st,
        );
      }
    } else {
      throw const UpstreamChangedException('教评接口返回为空');
    }

    // Rotate rolling token whenever the backend issues a fresh one.
    final nextToken = decoded['Token'];
    if (nextToken is String && nextToken.isNotEmpty && _session != null) {
      _session = _session!.copyWith(token: nextToken);
    }

    final success = decoded['Success'];
    final status = decoded['Status'];
    if (success == false || (status is int && status != 200 && status != 0)) {
      final msg = '${decoded['Message'] ?? ''}'.trim();
      if (status == 401 || msg.contains('登录') || msg.contains('失效')) {
        throw SessionExpiredException(msg.isNotEmpty ? msg : '教评登录态已失效');
      }
      throw CampusException(msg.isNotEmpty ? msg : '教评请求失败 ($status)');
    }

    return decoded;
  }

  TeachingEvalSession _requireSession() {
    final s = _session;
    if (s == null || s.token.isEmpty) {
      throw const SessionExpiredException('请先登录教学评价系统');
    }
    return s;
  }

  static String _formatClientTime(DateTime dt) {
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${p2(dt.month)}-${p2(dt.day)} '
        '${p2(dt.hour)}:${p2(dt.minute)}:${p2(dt.second)}';
  }

  static String _generateClientId() {
    final rng = Random.secure();
    final buf = StringBuffer();
    for (var i = 0; i < 16; i++) {
      buf.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }
}
