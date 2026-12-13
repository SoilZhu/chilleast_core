import '../models/hot_water_models.dart';

/// Pure-Dart gateway interface for dormitory hot water valve control and
/// consumption records (`fin-serv.hunau.edu.cn`).
abstract interface class HotWaterGateway {
  /// Opens the hot water valve for the 6-digit [poscode].
  Future<HotWaterValveResult> start(String poscode);

  /// Ends hot water usage for [poscode] and settles the bill.
  Future<void> stop(String poscode);

  /// Fetches hot water consumption records in upstream order (newest first).
  Future<List<HotWaterRecord>> getRecords();
}
