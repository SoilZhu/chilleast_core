import 'package:dio/dio.dart';

import '../auth/campus_endpoints.dart';
import '../auth/http_retry.dart';
import '../contracts/academic_gateways.dart';
import '../contracts/campus_exception.dart';
import '../contracts/host_ports.dart';
import '../models/student_profile_model.dart';
import '../parsers/score_parser.dart';
import '../parsers/student_profile_parser.dart';
import '_ydjwxt_client.dart';

/// Pure-Dart implementation of [StudentProfileGateway] talking to YDJWXT.
class StudentProfileGatewayImpl implements StudentProfileGateway {
  StudentProfileGatewayImpl({
    required Dio dio,
    required YdjwxtTokenDelegate tokenDelegate,
    CampusLogger? logger,
    String profileUrl = defaultProfileUrl,
    String userAgent = defaultUserAgent,
  })  : _dio = dio,
        _tokenDelegate = tokenDelegate,
        _logger = logger,
        _profileUrl = profileUrl,
        _userAgent = userAgent;

  static const String defaultProfileUrl =
      'https://ydjwxt.hunau.edu.cn/njwhd/student/my';
  static const String defaultUserAgent = CampusEndpoints.chaoxingUserAgent;

  final Dio _dio;
  final YdjwxtTokenDelegate _tokenDelegate;
  final CampusLogger? _logger;
  final String _profileUrl;
  final String _userAgent;

  @override
  Future<StudentProfile> fetchStudentProfile() => runYdjwxtWithTokenRetry(
        tokenDelegate: _tokenDelegate,
        logger: _logger,
        logTarget: 'student/my',
        errorPrefix: '获取个人信息失败',
        isAuthError: (e) => ScoreParser.isAuthError(e.code, e.message),
        action: (token) async {
          _logger?.call(
            CampusLogLevel.info,
            'Fetching student profile from YDJWXT...',
          );

          final response = await _dio.post<dynamic>(
            _profileUrl,
            options: Options(
              headers: buildYdjwxtHeaders(
                token: token,
                userAgent: _userAgent,
                contentType: null,
              ),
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
                return StudentProfileParser.parseProfileData(map['data']);
              }
              throw CampusException(msg ?? '获取个人信息失败', code: code);
            }
            throw const UpstreamChangedException('移动教务个人信息响应格式异常');
          }

          throw NetworkFailureException(
            '获取个人信息失败: HTTP ${response.statusCode}',
          );
        },
      );
}
