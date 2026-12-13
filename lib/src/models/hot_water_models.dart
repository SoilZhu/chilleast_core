import 'package:meta/meta.dart';

/// 一条宿舍热水消费记录。
@immutable
class HotWaterRecord {
  const HotWaterRecord({
    required this.poscode,
    required this.beginTime,
    required this.duration,
    required this.amount,
  });

  /// 6 位设备号。
  final String poscode;

  /// 开始时间字符串（如 `2026-12-13 21:05:12`）。
  final String beginTime;

  /// 使用时长字符串（如 `00:08:32`）。
  final String duration;

  /// 消费金额字符串（如 `1.20`）。
  final String amount;

  factory HotWaterRecord.fromJson(Map<String, dynamic> json) {
    return HotWaterRecord(
      poscode: (json['poscode'] ?? '').toString(),
      beginTime: (json['beginTime'] ?? json['begintimestr'] ?? '').toString(),
      duration: (json['duration'] ?? json['sumtimestr'] ?? '').toString(),
      amount: (json['amount'] ?? json['txamtstr'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'poscode': poscode,
        'beginTime': beginTime,
        'duration': duration,
        'amount': amount,
      };
}

/// 开阀结果：设备号与终端名称。
@immutable
class HotWaterValveResult {
  const HotWaterValveResult({
    required this.poscode,
    required this.posname,
  });

  /// 6 位设备号。
  final String poscode;

  /// 终端名称（如 `10栋412`）。
  final String posname;

  factory HotWaterValveResult.fromJson(Map<String, dynamic> json) {
    return HotWaterValveResult(
      poscode: (json['poscode'] ?? '').toString(),
      posname: (json['posname'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'poscode': poscode,
        'posname': posname,
      };
}

/// 开阀失败类型。
enum HotWaterValveError {
  /// 设备正在被他人使用。
  busy,

  /// 设备掉线 / 学校侧采集服务异常。
  offline,

  /// 其他未知原因。
  unknown,
}
