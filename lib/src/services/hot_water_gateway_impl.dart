import 'package:dio/dio.dart';

import '../auth/campus_endpoints.dart';
import '../contracts/host_ports.dart';
import '../contracts/hot_water_gateway.dart';
import '../models/hot_water_models.dart';
import '../parsers/hot_water_parser.dart';
import '_fin_serv_client.dart';

/// Pure-Dart implementation of [HotWaterGateway] talking to
/// `fin-serv.hunau.edu.cn` (`/boiling/*`, `/bathroom/*`).
class HotWaterGatewayImpl implements HotWaterGateway {
  HotWaterGatewayImpl({
    required Dio dio,
    required ElectricitySessionDelegate sessionDelegate,
    CampusLogger? logger,
    String baseUrl = CampusEndpoints.finServBaseUrl,
    String userAgent = CampusEndpoints.chaoxingUserAgent,
  }) : _client = FinServClient(
          dio: dio,
          sessionDelegate: sessionDelegate,
          logger: logger,
          baseUrl: baseUrl,
          userAgent: userAgent,
        );

  static const String _refererPath = '/waterpage/waterHomePage';
  static const String _openValvePath = '/boiling/termcodeOpenValve';
  static const String _endUsePath = '/boiling/endUse';
  static const String _recordsPath = '/bathroom/getUseWaterRecord';

  final FinServClient _client;

  @override
  Future<HotWaterValveResult> start(String poscode) async {
    final data = await _client.postForm(
      _openValvePath,
      {'poscode': poscode},
      refererPath: _refererPath,
    );
    return HotWaterParser.parseOpenValveResponse(
      data,
      fallbackPoscode: poscode,
    );
  }

  @override
  Future<void> stop(String poscode) async {
    final data = await _client.postForm(
      _endUsePath,
      {'poscode': poscode},
      refererPath: _refererPath,
    );
    HotWaterParser.parseEndUseResponse(data);
  }

  @override
  Future<List<HotWaterRecord>> getRecords() async {
    final data = await _client.postForm(
      _recordsPath,
      const {},
      refererPath: _refererPath,
      idempotent: true,
    );
    return HotWaterParser.parseRecordsResponse(data);
  }
}
