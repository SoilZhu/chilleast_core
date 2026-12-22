import 'package:dio/dio.dart';
import '../auth/campus_endpoints.dart';
import '../auth/http_retry.dart';
import '../contracts/academic_gateways.dart';
import '../contracts/campus_exception.dart';
import '../contracts/host_ports.dart';
import '../models/score_model.dart';
import '../parsers/score_parser.dart';
import '_ydjwxt_client.dart';

/// Pure-Dart implementation of [ScoreGateway] talking to YDJWXT.
class ScoreGatewayImpl implements ScoreGateway {
  ScoreGatewayImpl({
    required Dio dio,
    required YdjwxtTokenDelegate tokenDelegate,
    CampusLogger? logger,
    String semesterListUrl = defaultSemesterListUrl,
    String scoreUrl = defaultScoreUrl,
    String userAgent = defaultUserAgent,
  })  : _dio = dio,
        _tokenDelegate = tokenDelegate,
        _logger = logger,
        _semesterListUrl = semesterListUrl,
        _scoreUrl = scoreUrl,
        _userAgent = userAgent;

  static const String defaultSemesterListUrl =
      'https://ydjwxt.hunau.edu.cn/njwhd/semesterList';
  static const String defaultScoreUrl =
      'https://ydjwxt.hunau.edu.cn/njwhd/student/termGPA';
  static const String defaultUserAgent = CampusEndpoints.chaoxingUserAgent;

  final Dio _dio;
  final YdjwxtTokenDelegate _tokenDelegate;
  final CampusLogger? _logger;
  final String _semesterListUrl;
  final String _scoreUrl;
  final String _userAgent;

  @override
  Future<List<SemesterModel>> fetchSemesterList() => runYdjwxtWithTokenRetry(
        tokenDelegate: _tokenDelegate,
        logger: _logger,
        logTarget: 'semesterList',
        errorPrefix: '获取学期列表失败',
        isAuthError: (e) => ScoreParser.isAuthError(e.code, e.message),
        action: (token) async {
          _logger?.call(
            CampusLogLevel.info,
            'Fetching semester list from YDJWXT...',
          );

          final response = await _dio.post<dynamic>(
            _semesterListUrl,
            options: Options(
              headers: buildYdjwxtHeaders(token: token, userAgent: _userAgent),
              extra: HttpRetryPolicy.idempotentReadExtra,
            ),
          );

          if (response.statusCode == 200 && response.data != null) {
            final data = response.data;
            if (data is Map) {
              final map = data.cast<String, dynamic>();
              final code = map['code']?.toString();
              final msg = map['Msg']?.toString();
              if (code == '1') {
                final list = map['data'] as List<dynamic>? ?? const [];
                return ScoreParser.parseSemesterList(list);
              }
              throw CampusException(msg ?? '获取学期列表失败', code: code);
            }
          }

          throw NetworkFailureException(
            '获取学期列表失败: HTTP ${response.statusCode}',
          );
        },
      );

  @override
  Future<List<ScoreModel>> fetchScores({required String semester}) =>
      runYdjwxtWithTokenRetry(
        tokenDelegate: _tokenDelegate,
        logger: _logger,
        logTarget: 'fetchScores',
        errorPrefix: '获取成绩失败',
        isAuthError: (e) => ScoreParser.isAuthError(e.code, e.message),
        action: (token) async {
          _logger?.call(
            CampusLogLevel.info,
            'Fetching scores for semester=$semester...',
          );

          final response = await _dio.post<dynamic>(
            _scoreUrl,
            queryParameters: {'semester': semester, 'type': '1'},
            options: Options(
              headers: buildYdjwxtHeaders(token: token, userAgent: _userAgent),
              extra: HttpRetryPolicy.idempotentReadExtra,
            ),
          );

          if (response.statusCode == 200 && response.data != null) {
            final data = response.data;
            if (data is Map) {
              final map = data.cast<String, dynamic>();
              final code = map['code']?.toString();
              final msg = map['Msg']?.toString();
              if (code == '1') {
                final rawList = map['data'] as List<dynamic>? ?? const [];
                return ScoreParser.parseScoreList(rawList);
              }
              throw CampusException(msg ?? '获取成绩失败', code: code);
            }
          }

          throw NetworkFailureException('获取成绩失败: HTTP ${response.statusCode}');
        },
      );
}
