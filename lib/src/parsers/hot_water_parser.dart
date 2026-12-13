import 'dart:convert';

import '../contracts/campus_exception.dart';
import '../models/hot_water_models.dart';

/// 开阀失败异常，携带分类后的原因与后台原始信息。
class HotWaterValveException extends CampusException {
  HotWaterValveException({
    required this.type,
    required String message,
    this.rawMessage = '',
    this.cmdrecno = '',
    super.cause,
    super.stackTrace,
  }) : super(message, code: type.name);

  final HotWaterValveError type;

  /// 后台原始提示，便于排查。
  final String rawMessage;

  /// 后台命令记录号/错误码（如 `-1`、`-`、`9`）。
  final String cmdrecno;
}

/// Pure-Dart parser for `fin-serv.hunau.edu.cn` hot water responses.
class HotWaterParser {
  HotWaterParser._();

  /// 提取 `resultData`；若 `success == false` 或格式非法则抛出异常。
  static Map<String, dynamic> extractResultData(dynamic data) {
    var payload = data;
    if (payload is String) {
      try {
        payload = jsonDecode(payload);
      } catch (_) {
        // 非 JSON 字符串交由下方 Map 校验统一报错。
      }
    }
    if (payload is! Map) {
      throw const UpstreamChangedException('服务器返回格式异常，请稍后重试');
    }

    if (payload['success'] == false || payload['success'] == 'false') {
      final message = (payload['message'] ?? payload['msg'] ?? '').toString();
      throw CampusException(
        message.isNotEmpty ? message : '请求失败，请稍后重试',
      );
    }

    final result = payload['resultData'];
    if (result is Map) return Map<String, dynamic>.from(result);
    if (result is String && result.isNotEmpty) {
      try {
        final parsed = jsonDecode(result);
        if (parsed is Map) return Map<String, dynamic>.from(parsed);
      } catch (_) {
        // 非 JSON 字符串时走下方兜底。
      }
    }
    return Map<String, dynamic>.from(payload);
  }

  /// 解析开阀响应（`/boiling/termcodeOpenValve`）。
  static HotWaterValveResult parseOpenValveResponse(
    dynamic data, {
    String fallbackPoscode = '',
  }) {
    final result = extractResultData(data);
    final code = (result['returncode'] ?? '').toString();
    if (code != 'SUCCESS') {
      final message =
          (result['returnmsg'] ?? result['message'] ?? '').toString();
      final cmdrecno = (result['cmdrecno'] ?? '').toString();
      final type = classifyOpenFailure(cmdrecno, message);
      throw HotWaterValveException(
        type: type,
        message: failureText(type, message),
        rawMessage: message,
        cmdrecno: cmdrecno,
      );
    }

    final poscode = (result['poscode'] ?? '').toString();
    return HotWaterValveResult(
      poscode: poscode.isNotEmpty ? poscode : fallbackPoscode,
      posname: (result['posname'] ?? '').toString(),
    );
  }

  /// 解析结束用水响应（`/boiling/endUse`）。
  static void parseEndUseResponse(dynamic data) {
    final result = extractResultData(data);
    final code = (result['returncode'] ?? '').toString();
    if (code != 'SUCCESS') {
      final message =
          (result['returnmsg'] ?? result['message'] ?? '').toString();
      throw CampusException(
        message.isNotEmpty ? message : '结束使用失败，请稍后重试',
      );
    }
  }

  /// 解析用水记录响应（`/bathroom/getUseWaterRecord`）。
  static List<HotWaterRecord> parseRecordsResponse(dynamic data) {
    final result = extractResultData(data);
    final list = result['data'];
    if (list is! List) return const [];

    return list
        .whereType<Map>()
        .map((item) => HotWaterRecord.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  /// 后台失败码：`-1` = 采集服务未启动；`9` = 设备正在被使用（此时 `returnmsg` 为空）。
  /// 其余按 `returnmsg` 文案兜底区分。
  static HotWaterValveError classifyOpenFailure(
    String cmdrecno,
    String message,
  ) {
    if (cmdrecno == '-1') return HotWaterValveError.offline;
    if (cmdrecno == '9') return HotWaterValveError.busy;

    if (message.contains('使用') ||
        message.contains('占用') ||
        message.contains('有人')) {
      return HotWaterValveError.busy;
    }

    const offlineHints = [
      '离线',
      '掉线',
      '不在线',
      '未启动',
      '采集',
      '故障',
      '超时',
      '连接',
      '无响应',
      '通讯',
    ];
    if (offlineHints.any(message.contains)) {
      return HotWaterValveError.offline;
    }

    return HotWaterValveError.unknown;
  }

  static String failureText(HotWaterValveError type, String message) {
    switch (type) {
      case HotWaterValveError.busy:
        return '该设备正在被使用，请稍后再试或换一台设备';
      case HotWaterValveError.offline:
        return '设备掉线或学校采集服务异常，与你的操作无关，请稍后重试';
      case HotWaterValveError.unknown:
        return message.isNotEmpty ? message : '开阀失败，请检查设备号后重试';
    }
  }
}
