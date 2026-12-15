import '../models/campus_bus_models.dart';

/// Pure-Dart gateway interface for HUNAU live campus shuttle GPS data.
abstract interface class CampusBusGateway {
  /// Fetches the current live GPS snapshot from the upstream shuttle service.
  Future<CampusBusSnapshot> fetchLiveGps();
}
