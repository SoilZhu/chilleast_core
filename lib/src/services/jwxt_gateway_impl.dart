import 'package:dio/dio.dart';

import '../auth/campus_endpoints.dart';
import '../auth/campus_session_manager.dart';
import '../auth/http_retry.dart';
import '../contracts/campus_exception.dart';
import '../contracts/jwxt_gateway.dart';
import '../models/jwxt_models.dart';
import '../parsers/jwxt_html_parser.dart';

/// Pure-Dart [JwxtGateway] implementation talking directly to
/// `http://jwxt.hunau.edu.cn/jsxsd` (transparently proxied via WebVPN when active).
class JwxtGatewayImpl implements JwxtGateway {
  JwxtGatewayImpl({
    required Dio dio,
    required CampusSessionManager sessionManager,
    this.baseUrl = CampusEndpoints.jwxtJsxsdBaseUrl,
  })  : _dio = dio,
        _session = sessionManager;

  final Dio _dio;
  final CampusSessionManager _session;
  final String baseUrl;

  Future<void> _ensureAuthenticated({bool force = false}) {
    return _session.ensureSubsystemSession(
      serviceUri: Uri.parse('$baseUrl/sso.jsp'),
      expectedHost: Uri.parse(baseUrl).host,
      sessionCookieName: 'JSESSIONID',
      force: force,
    );
  }

  Future<Response<String>> _executeWithSession(
    Future<Response<String>> Function() send,
  ) {
    return _session.runWithSession<Response<String>>((_) async {
      await _ensureAuthenticated();
      var response = await send();
      if (_isExpiredResponse(response)) {
        await _ensureAuthenticated(force: true);
        response = await send();
        if (_isExpiredResponse(response)) {
          throw const SessionExpiredException('教务系统会话已过期，请重新登录');
        }
      }
      return response;
    });
  }

  Future<Response<String>> _get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) {
    return _executeWithSession(
      () => _dio.get<String>(
        '$baseUrl$path',
        queryParameters: queryParameters,
        options: Options(
          responseType: ResponseType.plain,
          followRedirects: false,
          validateStatus: (_) => true,
          extra: HttpRetryPolicy.idempotentReadExtra,
        ),
      ),
    );
  }

  Future<Response<String>> _postForm(
    String path, {
    required Map<String, String> fields,
  }) {
    return _executeWithSession(
      () => _dio.post<String>(
        '$baseUrl$path',
        data: fields,
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          responseType: ResponseType.plain,
          followRedirects: false,
          validateStatus: (_) => true,
          extra: HttpRetryPolicy.idempotentReadExtra,
        ),
      ),
    );
  }

  bool _isExpiredResponse(Response<String> response) {
    final status = response.statusCode ?? 0;
    if (status == 401 || status == 302) {
      final loc = response.headers.value('location') ?? '';
      if (loc.contains('cas/login') || loc.contains('sso.jsp')) {
        return true;
      }
    }
    final body = response.data ?? '';
    return body.contains('cas/login') || body.contains('请先登录');
  }

  String _requireBody(Response<String> response, String endpoint) {
    final status = response.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw NetworkFailureException(
        '教务系统请求失败（HTTP $status）',
        'jwxt_http_$status',
      );
    }
    final body = response.data;
    if (body == null || body.isEmpty) {
      throw NetworkFailureException(
        '教务系统返回空响应（$endpoint）',
        'jwxt_empty_body',
      );
    }
    return body;
  }

  @override
  Future<JwxtQueryOptions> fetchPersonalTimetableOptions() async {
    final res = await _get('/xskb/xskb_list.do');
    return JwxtHtmlParser.parseQueryOptions(
      _requireBody(res, '/xskb/xskb_list.do'),
    );
  }

  @override
  Future<JwxtQueryOptions> fetchMatrixFilterOptions(
    JwxtMatrixQueryType type,
  ) async {
    final res = await _get(type.pagePath);
    return JwxtHtmlParser.parseQueryOptions(
      _requireBody(res, type.pagePath),
    );
  }

  @override
  Future<JwxtQueryOptions> fetchAdjustmentOptions() async {
    final res = await _get('/xskb/xskb_ttkmx.do');
    return JwxtHtmlParser.parseQueryOptions(
      _requireBody(res, '/xskb/xskb_ttkmx.do'),
    );
  }

  @override
  Future<List<JwxtTimetableCellEntry>> fetchPersonalTimetable({
    String? semester,
    String? week,
    String? kbjcmsId,
  }) async {
    final hasParams = semester != null || week != null || kbjcmsId != null;
    final res = hasParams
        ? await _postForm(
            '/xskb/xskb_list.do',
            fields: <String, String>{
              if (semester != null) 'xnxq01id': semester,
              if (week != null) 'zc': week,
              if (kbjcmsId != null) 'kbjcmsid': kbjcmsId,
            },
          )
        : await _get('/xskb/xskb_list.do');
    return JwxtHtmlParser.parsePersonalTimetable(
      _requireBody(res, '/xskb/xskb_list.do'),
    );
  }

  @override
  Future<List<JwxtTimetableCellEntry>> fetchClassTimetable(
    JwxtClassTimetableFilter filter,
  ) async {
    final res = await _postForm(
      '/kbcx/kbxx_xzb_ifr',
      fields: filter.toFormFields(),
    );
    return JwxtHtmlParser.parseMatrixTimetable(
      _requireBody(res, '/kbcx/kbxx_xzb_ifr'),
    );
  }

  @override
  Future<List<JwxtTimetableCellEntry>> fetchTeacherTimetable(
    JwxtTeacherTimetableFilter filter,
  ) async {
    final res = await _postForm(
      '/kbcx/kbxx_teacher_ifr',
      fields: filter.toFormFields(),
    );
    return JwxtHtmlParser.parseMatrixTimetable(
      _requireBody(res, '/kbcx/kbxx_teacher_ifr'),
    );
  }

  @override
  Future<List<JwxtTimetableCellEntry>> fetchClassroomTimetable(
    JwxtClassroomTimetableFilter filter,
  ) async {
    final res = await _postForm(
      '/kbcx/kbxx_classroom_ifr',
      fields: filter.toFormFields(),
    );
    return JwxtHtmlParser.parseMatrixTimetable(
      _requireBody(res, '/kbcx/kbxx_classroom_ifr'),
    );
  }

  @override
  Future<List<JwxtTimetableCellEntry>> fetchCourseTimetable(
    JwxtCourseTimetableFilter filter,
  ) async {
    final res = await _postForm(
      '/kbcx/kbxx_kc_ifr',
      fields: filter.toFormFields(),
    );
    return JwxtHtmlParser.parseMatrixTimetable(
      _requireBody(res, '/kbcx/kbxx_kc_ifr'),
    );
  }

  @override
  Future<List<JwxtOption>> fetchMajors({
    required String departmentId,
    String grade = '',
  }) async {
    final res = await _get(
      '/kbcx/getZyByAjax',
      queryParameters: <String, dynamic>{
        'skyx': departmentId,
        'sknj': grade,
      },
    );
    return JwxtHtmlParser.parseAjaxOptions(
      _requireBody(res, '/kbcx/getZyByAjax'),
    );
  }

  @override
  Future<List<JwxtOption>> fetchBuildings({required String campusId}) async {
    final res = await _postForm(
      '/kbcx/getJxlByAjax',
      fields: <String, String>{'xqid': campusId},
    );
    return JwxtHtmlParser.parseAjaxOptions(
      _requireBody(res, '/kbcx/getJxlByAjax'),
    );
  }

  @override
  Future<int> fetchSectionCount({
    required String semester,
    String kbjcmsId = defaultJwxtKbjcmsId,
  }) async {
    final res = await _get(
      '/kbxx/initJc',
      queryParameters: <String, dynamic>{
        'xnxq': semester,
        'kbjcmsid': kbjcmsId,
      },
    );
    return JwxtHtmlParser.parseSectionCount(
      _requireBody(res, '/kbxx/initJc'),
    );
  }

  @override
  Future<List<JwxtScheduleAdjustment>> fetchScheduleAdjustments({
    required String semester,
  }) async {
    final res = await _postForm(
      '/xskb/loadTtkMxList',
      fields: <String, String>{'xnxqid': semester},
    );
    return JwxtHtmlParser.parseScheduleAdjustments(
      _requireBody(res, '/xskb/loadTtkMxList'),
    );
  }

  @override
  Future<JwxtTrainingProgram> fetchTrainingProgram() async {
    final res = await _get('/pyfa/topyfamx');
    return JwxtHtmlParser.parseTrainingProgram(
      _requireBody(res, '/pyfa/topyfamx'),
    );
  }

  @override
  Future<List<JwxtTrainingPlanCourse>> fetchTrainingPlanExecution({
    String select = '',
  }) async {
    final res = select.isEmpty
        ? await _get('/pyfa/pyfa_query')
        : await _postForm(
            '/pyfa/pyfa_query',
            fields: <String, String>{'select': select},
          );
    return JwxtHtmlParser.parseTrainingPlanExecution(
      _requireBody(res, '/pyfa/pyfa_query'),
    );
  }

  @override
  Future<JwxtGradeQueryOptions> fetchGradeQueryOptions() async {
    final queryRes = await _get('/kscj/cjcx_query');
    final queryHtml = _requireBody(queryRes, '/kscj/cjcx_query');
    String? frameHtml;
    try {
      final frameRes = await _get('/kscj/cjcx_frm');
      if ((frameRes.statusCode ?? 0) >= 200 &&
          (frameRes.statusCode ?? 0) < 300) {
        frameHtml = frameRes.data;
      }
    } catch (_) {
      // Frame HTML is only used to discover the default semester.
    }
    return JwxtHtmlParser.parseGradeQueryOptions(
      queryHtml,
      frameHtml: frameHtml,
    );
  }

  @override
  Future<JwxtGradeResult> fetchGrades(JwxtGradeFilter filter) async {
    final res = await _postForm(
      '/kscj/cjcx_list',
      fields: filter.toFormFields(),
    );
    return JwxtHtmlParser.parseGrades(
      _requireBody(res, '/kscj/cjcx_list'),
    );
  }
}
