import 'package:dio/dio.dart';

import '../auth/http_retry.dart';
import '../contracts/academic_gateways.dart';
import '../contracts/campus_exception.dart';
import '../contracts/host_ports.dart';
import '../models/student_profile_model.dart';
import '../parsers/score_parser.dart';
import '../parsers/student_profile_parser.dart';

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
  static const String defaultUserAgent =
      'Mozilla/5.0 (Linux; Android 16; MEIZU 20 Build/BQ2A.251110.001-BP2A.250605.031.A3; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/147.0.7727.55 Mobile Safari/537.36 (device:MEIZU 20) Language/zh_CN com.chaoxing.mobile.hunannongyedaxue/ChaoXingStudy_1000257_5.3_android_phone_53_234 (Kalimdor)';

  final Dio _dio;
  final YdjwxtTokenDelegate _tokenDelegate;
  final CampusLogger? _logger;
  final String _profileUrl;
  final String _userAgent;

  void _log(CampusLogLevel level, String message) {
    _logger?.call(level, message);
  }

  Map<String, String> _buildHeaders(String token) => {
        'token': token,
        'User-Agent': _userAgent,
        'Referer': 'https://ydjwxt.hunau.edu.cn/hnnydx/',
        'Accept': 'application/json, text/plain, */*',
        'Origin': 'https://ydjwxt.hunau.edu.cn',
      };

  @override
  Future<StudentProfile> fetchStudentProfile() =>
      _fetchStudentProfileInternal(isRetry: false);

  Future<StudentProfile> _fetchStudentProfileInternal({
    required bool isRetry,
  }) async {
    try {
      final token = await _tokenDelegate.getToken(forceRefresh: isRetry);
      _log(CampusLogLevel.info, 'Fetching student profile from YDJWXT...');

      final response = await _dio.post<dynamic>(
        _profileUrl,
        options: Options(
          headers: _buildHeaders(token),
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
          } else if (!isRetry && ScoreParser.isAuthError(code, msg)) {
            _log(
              CampusLogLevel.warning,
              'Token expired in student/my, retrying with fresh token...',
            );
            return await _fetchStudentProfileInternal(isRetry: true);
          } else {
            throw CampusException(msg ?? '获取个人信息失败', code: code);
          }
        }
        throw const UpstreamChangedException('移动教务个人信息响应格式异常');
      }

      throw NetworkFailureException('获取个人信息失败: HTTP ${response.statusCode}');
    } on DioException catch (e, st) {
      if (!isRetry &&
          (e.response?.statusCode == 401 || e.response?.statusCode == 403)) {
        _log(
          CampusLogLevel.warning,
          'HTTP ${e.response?.statusCode} in student/my, retrying...',
        );
        return _fetchStudentProfileInternal(isRetry: true);
      }
      throw NetworkFailureException(
        '获取个人信息失败: ${e.message}',
        e.response?.statusCode?.toString(),
        e,
        st,
      );
    }
  }
}
