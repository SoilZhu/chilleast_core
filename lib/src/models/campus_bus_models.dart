import 'package:meta/meta.dart';

/// A geographic coordinate on the campus shuttle map.
@immutable
class CampusBusPoint {
  const CampusBusPoint(this.lat, this.lng);

  final double lat;
  final double lng;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CampusBusPoint && lat == other.lat && lng == other.lng;

  @override
  int get hashCode => Object.hash(lat, lng);
}

/// Raw vehicle telemetry item returned by the upstream `busGps` endpoint.
@immutable
class CampusBusRawPoint {
  const CampusBusRawPoint({
    required this.busId,
    required this.lat,
    required this.lng,
    required this.status,
    required this.age,
    required this.stale,
    this.direct,
    this.speed,
    this.updatedAt,
  });

  factory CampusBusRawPoint.fromJson(Map<String, dynamic> json) {
    return CampusBusRawPoint(
      busId: _asInt(json['bus_id']) ?? -1,
      lat: _asDouble(json['lat']) ?? double.nan,
      lng: _asDouble(json['lng']) ?? double.nan,
      status: _asInt(json['status']) ?? -1,
      age: _asDouble(json['age']) ?? double.infinity,
      stale: json['stale'] == true || json['stale'] == 1,
      direct: _asDouble(json['direct']),
      speed: _asDouble(json['speed']),
      updatedAt: _asDouble(json['updated_at']),
    );
  }

  final int busId;
  final double lat;
  final double lng;
  final int status;
  final double age;
  final bool stale;
  final double? direct;
  final double? speed;
  final double? updatedAt;
}

/// Raw snapshot returned by [CampusBusGateway.fetchLiveGps].
@immutable
class CampusBusSnapshot {
  const CampusBusSnapshot({
    required this.rawPoints,
    required this.offlineBusIds,
    this.serverTime,
    this.serviceStart,
    this.serviceEnd,
  });

  factory CampusBusSnapshot.fromJson(Map<String, dynamic> json) {
    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Missing data object in busGps response');
    }
    final gpsList = data['gps_data'];
    if (gpsList is! List) {
      throw const FormatException('Missing gps_data list in busGps response');
    }

    final rawPoints = <CampusBusRawPoint>[];
    for (final item in gpsList) {
      if (item is Map<String, dynamic>) {
        rawPoints.add(CampusBusRawPoint.fromJson(item));
      } else if (item is Map) {
        rawPoints.add(
          CampusBusRawPoint.fromJson(Map<String, dynamic>.from(item)),
        );
      }
    }

    final offlineSet = <int>{};
    final offlineList = data['offline_buses'];
    if (offlineList is List) {
      for (final entry in offlineList) {
        if (entry is num) {
          offlineSet.add(entry.toInt());
        } else if (entry is Map) {
          final id = _asInt(entry['bus_id'] ?? entry['id']);
          if (id != null) offlineSet.add(id);
        }
      }
    }

    String? serviceStart;
    String? serviceEnd;
    final serviceTime = data['service_time'];
    if (serviceTime is Map) {
      serviceStart = serviceTime['start']?.toString();
      serviceEnd = serviceTime['end']?.toString();
    }

    return CampusBusSnapshot(
      rawPoints: List<CampusBusRawPoint>.unmodifiable(rawPoints),
      offlineBusIds: Set<int>.unmodifiable(offlineSet),
      serverTime: _asDouble(data['server_time']),
      serviceStart: serviceStart,
      serviceEnd: serviceEnd,
    );
  }

  final List<CampusBusRawPoint> rawPoints;
  final Set<int> offlineBusIds;
  final double? serverTime;
  final String? serviceStart;
  final String? serviceEnd;

  String get serviceHoursText =>
      (serviceStart != null &&
              serviceStart!.isNotEmpty &&
              serviceEnd != null &&
              serviceEnd!.isNotEmpty)
          ? '$serviceStart – $serviceEnd'
          : '07:00 – 21:30';
}

/// A named stop along a campus shuttle ring route.
@immutable
class CampusBusStop {
  const CampusBusStop({
    required this.name,
    required this.point,
    required this.pos,
  });

  final String name;
  final CampusBusPoint point;
  final double pos;
}

/// A directed polyline segment on a campus shuttle route.
@immutable
class CampusBusSegment {
  const CampusBusSegment({
    required this.point,
    required this.size,
    required this.start,
    required this.unitEast,
    required this.unitNorth,
  });

  final CampusBusPoint point;
  final double size;
  final double start;
  final double unitEast;
  final double unitNorth;
}

/// A complete ring route (inner clockwise or outer counter-clockwise).
@immutable
class CampusBusRoute {
  const CampusBusRoute({
    required this.line,
    required this.label,
    required this.segments,
    required this.stops,
    required this.length,
    this.isLoop = true,
  });

  final int line;
  final String label;
  final List<CampusBusSegment> segments;
  final List<CampusBusStop> stops;
  final double length;
  final bool isLoop;
}

/// Tracked shuttle vehicle state after direction inference and debounce filtering.
@immutable
class CampusBusVehicle {
  const CampusBusVehicle({
    required this.id,
    required this.point,
    required this.line,
    required this.pos,
    required this.moving,
    required this.offline,
    required this.nearText,
  });

  final int id;
  final CampusBusPoint point;

  /// `0` = inner ring (clockwise), `1` = outer ring (counter-clockwise),
  /// `-1` = direction pending.
  final int line;
  final double pos;
  final bool moving;
  final bool offline;
  final String nearText;

  CampusBusVehicle copyWith({
    CampusBusPoint? point,
    int? line,
    double? pos,
    bool? moving,
    bool? offline,
    String? nearText,
  }) {
    return CampusBusVehicle(
      id: id,
      point: point ?? this.point,
      line: line ?? this.line,
      pos: pos ?? this.pos,
      moving: moving ?? this.moving,
      offline: offline ?? this.offline,
      nearText: nearText ?? this.nearText,
    );
  }
}

/// Estimated arrival for a vehicle approaching a selected stop.
@immutable
class CampusBusArrival {
  const CampusBusArrival({
    required this.busId,
    required this.line,
    required this.minutes,
    required this.stopsAway,
    required this.meters,
    required this.moving,
  });

  final int busId;
  final int line;
  final int minutes;
  final int stopsAway;
  final double meters;
  final bool moving;
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

double? _asDouble(Object? value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}
