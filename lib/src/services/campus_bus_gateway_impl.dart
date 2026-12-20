import 'dart:convert';

import 'package:dio/dio.dart';

import '../auth/http_retry.dart';
import '../contracts/campus_bus_gateway.dart';
import '../contracts/campus_exception.dart';
import '../contracts/host_ports.dart';
import '../models/campus_bus_models.dart';

/// Pure-Dart implementation of [CampusBusGateway] talking to `bus.jingzhixx.com`.
class CampusBusGatewayImpl implements CampusBusGateway {
  CampusBusGatewayImpl({
    Dio? dio,
    CampusLogger? logger,
    String baseUrl = defaultBaseUrl,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 8),
                receiveTimeout: const Duration(seconds: 8),
                sendTimeout: const Duration(seconds: 8),
              ),
            ),
        _logger = logger,
        _baseUrl = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl;

  static const String defaultBaseUrl = 'https://bus.jingzhixx.com';

  final Dio _dio;
  final CampusLogger? _logger;
  final String _baseUrl;

  @override
  Future<CampusBusSnapshot> fetchLiveGps() async {
    final url = '$_baseUrl/index.php/api/device/busGps';
    try {
      final response = await _dio.post<Object?>(
        url,
        options: Options(
          responseType: ResponseType.json,
          headers: const {'Cache-Control': 'no-cache'},
          extra: HttpRetryPolicy.idempotentReadExtra,
        ),
      );

      final raw = response.data;
      final Map<String, dynamic> jsonMap;
      if (raw is Map<String, dynamic>) {
        jsonMap = raw;
      } else if (raw is Map) {
        jsonMap = Map<String, dynamic>.from(raw);
      } else if (raw is String) {
        final decoded = jsonDecode(raw);
        if (decoded is! Map) {
          throw const UpstreamChangedException(
            'Unexpected non-object busGps payload',
          );
        }
        jsonMap = Map<String, dynamic>.from(decoded);
      } else {
        throw const UpstreamChangedException(
          'Empty or invalid busGps response payload',
        );
      }

      return CampusBusSnapshot.fromJson(jsonMap);
    } on CampusException {
      rethrow;
    } on DioException catch (e, st) {
      _logger?.call(
        CampusLogLevel.warning,
        'CampusBusGatewayImpl.fetchLiveGps failed: ${e.message}',
      );
      throw NetworkFailureException(
        '获取校车实时位置失败',
        e.response?.statusCode?.toString(),
        e,
        st,
      );
    } on FormatException catch (e, st) {
      _logger?.call(
        CampusLogLevel.warning,
        'CampusBusGatewayImpl.fetchLiveGps parse error: ${e.message}',
      );
      throw UpstreamChangedException(
        '校车数据格式异常: ${e.message}',
        null,
        e,
        st,
      );
    }
  }
}
