import 'dart:math' as math;

import '../models/campus_bus_models.dart';

class _LineHistory {
  _LineHistory({
    required this.line,
    required this.timeMs,
    required this.pos,
    required this.anchorMs,
  });

  int line;
  double timeMs;
  double pos;
  double anchorMs;
  _ReverseProbe? reverse;
}

class _ReverseProbe {
  _ReverseProbe({required this.sinceMs});

  final double sinceMs;
  int count = 0;
  double meters = 0;
}

class _ProjectedPoint {
  const _ProjectedPoint({
    required this.gap,
    required this.pos,
    required this.unitEast,
    required this.unitNorth,
  });

  final double gap;
  final double pos;
  final double unitEast;
  final double unitNorth;
}

class _LastVehicleRecord {
  const _LastVehicleRecord({required this.bus, required this.time});

  final CampusBusVehicle bus;
  final double time;
}

/// Stateful pure-Dart tracker that projects campus shuttle GPS telemetry onto
/// the inner/outer loop routes, infers travel direction with hysteresis, and
/// filters parked/offline vehicles.
class CampusBusTracker {
  CampusBusTracker({
    this.parkingLimitSeconds = 60,
    this.offlineLimitSeconds = 30,
  }) {
    routes = [
      _buildRoute(0, '内环 · 顺时针', loopPoints),
      _buildRoute(
        1,
        '外环 · 逆时针',
        [loopPoints.first, ...loopPoints.sublist(1).reversed],
      ),
    ];
  }

  /// Default campus reference point (Library / 图书馆) when GPS is unavailable.
  static const CampusBusPoint defaultOrigin =
      CampusBusPoint(28.181948, 113.084995);

  /// Geographic center of the HUNAU campus shuttle loop.
  static const CampusBusPoint mapCenter = CampusBusPoint(28.181255, 113.08241);

  /// 28-vertex clockwise campus loop polyline.
  static const List<CampusBusPoint> loopPoints = [
    CampusBusPoint(28.183275, 113.080035),
    CampusBusPoint(28.183578, 113.080375),
    CampusBusPoint(28.184162, 113.081375),
    CampusBusPoint(28.184297, 113.081905),
    CampusBusPoint(28.18447, 113.08288),
    CampusBusPoint(28.18452, 113.08403),
    CampusBusPoint(28.18454, 113.08487),
    CampusBusPoint(28.18388, 113.084915),
    CampusBusPoint(28.18346, 113.084938),
    CampusBusPoint(28.181948, 113.084995),
    CampusBusPoint(28.18054, 113.085045),
    CampusBusPoint(28.179698, 113.08512),
    CampusBusPoint(28.179715, 113.085957),
    CampusBusPoint(28.178885, 113.085955),
    CampusBusPoint(28.17797, 113.08603),
    CampusBusPoint(28.17798, 113.08382),
    CampusBusPoint(28.17799, 113.08209),
    CampusBusPoint(28.17801, 113.07987),
    CampusBusPoint(28.17873, 113.079325),
    CampusBusPoint(28.17916, 113.07909),
    CampusBusPoint(28.17946, 113.07897),
    CampusBusPoint(28.18017, 113.07883),
    CampusBusPoint(28.18073, 113.07879),
    CampusBusPoint(28.18129, 113.078855),
    CampusBusPoint(28.18175, 113.07902),
    CampusBusPoint(28.18203, 113.07911),
    CampusBusPoint(28.18255, 113.07939),
    CampusBusPoint(28.18305, 113.079785),
  ];

  /// Index-to-name mapping for the 12 stops in [loopPoints].
  static const Map<int, String> stopNamesByIndex = {
    0: '红旗市场',
    2: '丰泽公寓',
    4: '丰泽公寓南门',
    5: '修业广场',
    6: '金岸公寓',
    9: '图书馆',
    10: '东田径场',
    11: '芷兰二食堂',
    15: '二教南',
    16: '七教南',
    17: '西南角',
    21: '十三教',
  };

  final double parkingLimitSeconds;
  final double offlineLimitSeconds;

  late final List<CampusBusRoute> routes;

  final Map<int, _LineHistory> _historyPoints = {};
  final Map<int, double> _parkedSince = {};
  final Map<int, _LastVehicleRecord> _lastVehicles = {};
  final Map<int, double> _offlineSince = {};

  static (double east, double north) _vector(
    CampusBusPoint from,
    CampusBusPoint to,
  ) =>
      ((to.lng - from.lng) * 98000, (to.lat - from.lat) * 111195);

  static double _hypot(double x, double y) => math.sqrt(x * x + y * y);

  /// Approximate planar distance in meters between two campus points.
  static double distanceMeters(CampusBusPoint from, CampusBusPoint to) {
    final (east, north) = _vector(from, to);
    return _hypot(east, north);
  }

  static CampusBusRoute _buildRoute(
    int line,
    String label,
    List<CampusBusPoint> points,
  ) {
    final pointNames = <CampusBusPoint, String>{
      for (final entry in stopNamesByIndex.entries)
        loopPoints[entry.key]: entry.value,
    };

    final segments = <CampusBusSegment>[];
    final stops = <CampusBusStop>[];
    var length = 0.0;

    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      final name = pointNames[point];
      if (name != null) {
        stops.add(CampusBusStop(name: name, point: point, pos: length));
      }
      final next = i + 1 < points.length ? points[i + 1] : points.first;
      final size = distanceMeters(point, next);
      final (east, north) = _vector(point, next);
      segments.add(
        CampusBusSegment(
          point: point,
          size: size,
          start: length,
          unitEast: east / size,
          unitNorth: north / size,
        ),
      );
      length += size;
    }

    return CampusBusRoute(
      line: line,
      label: label,
      segments: List<CampusBusSegment>.unmodifiable(segments),
      stops: List<CampusBusStop>.unmodifiable(stops),
      length: length,
    );
  }

  _ProjectedPoint _project(CampusBusPoint point, CampusBusRoute path) {
    var bestGap = double.infinity;
    var bestPos = 0.0;
    var bestUnitEast = 1.0;
    var bestUnitNorth = 0.0;

    for (final seg in path.segments) {
      final (east, north) = _vector(seg.point, point);
      final along = math.max(
        0.0,
        math.min(seg.size, east * seg.unitEast + north * seg.unitNorth),
      );
      final gap = _hypot(
        east - along * seg.unitEast,
        north - along * seg.unitNorth,
      );
      if (gap < bestGap) {
        bestGap = gap;
        bestPos = seg.start + along;
        bestUnitEast = seg.unitEast;
        bestUnitNorth = seg.unitNorth;
      }
    }

    return _ProjectedPoint(
      gap: bestGap,
      pos: bestPos,
      unitEast: bestUnitEast,
      unitNorth: bestUnitNorth,
    );
  }

  int _stableLine(
    int id,
    CampusBusRawPoint item,
    _ProjectedPoint ring,
    bool moving,
    double fallbackTimeMs,
  ) {
    final time =
        item.updatedAt != null ? item.updatedAt! * 1000 : fallbackTimeMs;
    var record = _historyPoints[id];
    if (record == null || time - record.timeMs > 90000) {
      record = _LineHistory(
        line: -1,
        timeMs: time - 1,
        pos: ring.pos,
        anchorMs: time,
      );
      _historyPoints[id] = record;
    }

    if (time <= record.timeMs) return record.line;
    final elapsed = time - record.timeMs;
    record.timeMs = time;
    final length = routes[0].length;
    final step = (ring.pos - record.pos + 1.5 * length) % length - length / 2;

    if (!moving ||
        elapsed > 15000 ||
        step.abs() > math.min(110.0, 15.0 + (time - record.anchorMs) * 0.014)) {
      record.reverse = null;
    } else if (step.abs() >= 5) {
      final observed = step < 0 ? 1 : 0;
      if (record.line < 0 || observed == record.line) {
        record.line = observed;
        record.reverse = null;
      } else {
        final reverse = record.reverse ??= _ReverseProbe(
          sinceMs: math.max(record.anchorMs, time - 3000),
        );
        reverse.count++;
        reverse.meters += step.abs();
        if (reverse.count >= 2 &&
            time - reverse.sinceMs >= 6000 &&
            reverse.meters >= 10) {
          record.line = observed;
          record.reverse = null;
        }
      }
    } else {
      if (time - record.anchorMs > 12000) record.reverse = null;
      if (record.line < 0 &&
          item.direct != null &&
          (item.speed ?? 0) >= 4) {
        final heading = item.direct! * math.pi / 180;
        final alignment =
            math.sin(heading) * ring.unitEast + math.cos(heading) * ring.unitNorth;
        if (alignment.abs() > 0.65) {
          record.line = alignment < 0 ? 1 : 0;
        }
      }
      return record.line;
    }

    record.pos = ring.pos;
    record.anchorMs = time;
    return record.line;
  }

  CampusBusVehicle? _locate(
    CampusBusRawPoint item,
    double fallbackTimeMs,
  ) {
    final point = CampusBusPoint(item.lat, item.lng);
    final ring = _project(point, routes[0]);
    if (ring.gap > 65) return null;

    final moving = item.status == 1;
    final line = _stableLine(item.busId, item, ring, moving, fallbackTimeMs);
    final pos = _project(point, routes[line < 0 ? 0 : line]).pos;

    var nearestStop = routes[0].stops.first;
    var nearestDist = double.infinity;
    for (final stop in routes[0].stops) {
      final d = distanceMeters(stop.point, point);
      if (d < nearestDist) {
        nearestDist = d;
        nearestStop = stop;
      }
    }

    return CampusBusVehicle(
      id: item.busId,
      point: point,
      line: line,
      pos: pos,
      moving: moving,
      offline: false,
      nearText: nearestDist < 250 ? '${nearestStop.name}附近' : '距站较远',
    );
  }

  /// Processes a raw [snapshot] and returns the currently visible vehicles.
  List<CampusBusVehicle> process(
    CampusBusSnapshot snapshot, {
    DateTime? nowOverride,
  }) {
    final nowMs = (nowOverride ?? DateTime.now()).millisecondsSinceEpoch;
    final now = snapshot.serverTime ?? nowMs / 1000.0;
    final visible = <CampusBusVehicle>[];
    final online = <int>{};

    for (final item in snapshot.rawPoints) {
      final id = item.busId;
      if (id < 0) continue;
      final validCoords = item.lat.isFinite && item.lng.isFinite;
      if (snapshot.offlineBusIds.contains(id) ||
          (item.status != 1 && item.status != 2) ||
          item.stale ||
          !(item.age < offlineLimitSeconds) ||
          !validCoords) {
        if (_lastVehicles.containsKey(id) && item.age >= offlineLimitSeconds) {
          _offlineSince[id] = now - offlineLimitSeconds;
        }
        continue;
      }

      online.add(id);
      _offlineSince.remove(id);
      if (item.status == 1) {
        _parkedSince.remove(id);
      } else {
        if (!_lastVehicles.containsKey(id)) {
          _parkedSince.remove(id);
          continue;
        }
        _parkedSince.putIfAbsent(id, () => now);
      }

      final bus = _locate(item, now * 1000);
      final parkedDuration = now - (_parkedSince[id] ?? now);
      if (bus != null && (item.status == 1 || parkedDuration < parkingLimitSeconds)) {
        visible.add(bus);
        _lastVehicles[id] = _LastVehicleRecord(bus: bus, time: now);
      } else {
        _lastVehicles.remove(id);
      }
    }

    final toRemove = <int>[];
    for (final entry in _lastVehicles.entries) {
      final id = entry.key;
      if (online.contains(id)) continue;
      final last = entry.value;
      _offlineSince.putIfAbsent(id, () => math.min(now, last.time + 3));
      final offlineElapsed = now - _offlineSince[id]!;
      final parkedElapsed =
          _parkedSince.containsKey(id) ? now - _parkedSince[id]! : 0.0;
      if (offlineElapsed >= offlineLimitSeconds ||
          parkedElapsed >= parkingLimitSeconds) {
        toRemove.add(id);
      } else {
        visible.add(last.bus.copyWith(offline: true, moving: false));
      }
    }
    for (final id in toRemove) {
      _lastVehicles.remove(id);
      _offlineSince.remove(id);
      _parkedSince.remove(id);
    }

    return List<CampusBusVehicle>.unmodifiable(visible);
  }

  /// Estimates arrival times for vehicles on [line] approaching [targetStop].
  List<CampusBusArrival> estimateArrivals({
    required List<CampusBusVehicle> vehicles,
    required CampusBusStop targetStop,
    required int line,
  }) {
    final route = routes[line];
    final stopOnRoute = route.stops.firstWhere(
      (s) => s.point == targetStop.point,
      orElse: () => route.stops.first,
    );

    double remaining(double pos) {
      var meters = stopOnRoute.pos - pos;
      if (meters.abs() < 25 ||
          (route.isLoop && meters.abs() > route.length - 25)) {
        return 0;
      }
      if (route.isLoop && meters < 0) meters += route.length;
      return meters;
    }

    final candidates = <(CampusBusVehicle bus, double meters)>[];
    for (final bus in vehicles) {
      if (bus.line != line || bus.offline) continue;
      final meters = remaining(bus.pos);
      if (meters >= 0) {
        candidates.add((bus, meters));
      }
    }
    candidates.sort((a, b) => a.$2.compareTo(b.$2));

    return candidates.map((entry) {
      final bus = entry.$1;
      final meters = entry.$2;
      final stopsAway = route.stops.where((stop) {
        final delta = remaining(stop.pos);
        return delta >= 0 && delta < meters;
      }).length;
      final minutes = (meters / 250 + math.max(0, stopsAway - 1) * 0.25).ceil();
      return CampusBusArrival(
        busId: bus.id,
        line: line,
        minutes: minutes,
        stopsAway: stopsAway,
        meters: meters,
        moving: bus.moving,
      );
    }).toList(growable: false);
  }

  /// Finds the nearest stop on the campus loop to [origin].
  CampusBusStop nearestStop(CampusBusPoint origin, {int line = 0}) {
    final stops = routes[line].stops;
    var best = stops.first;
    var bestDist = double.infinity;
    for (final stop in stops) {
      final d = distanceMeters(origin, stop.point);
      if (d < bestDist) {
        bestDist = d;
        best = stop;
      }
    }
    return best;
  }

  /// Returns the geographic point at [meters] along [line].
  CampusBusPoint pointAlongRoute(int line, double meters) {
    final route = routes[line];
    final pos = (meters % route.length + route.length) % route.length;
    final seg = route.segments.firstWhere(
      (s) => s.start + s.size > pos,
      orElse: () => route.segments.first,
    );
    final step = pos - seg.start;
    return CampusBusPoint(
      seg.point.lat + seg.unitNorth * step / 111195,
      seg.point.lng + seg.unitEast * step / 98000,
    );
  }

  /// Clears all cached direction/parking/offline state.
  void reset() {
    _historyPoints.clear();
    _parkedSince.clear();
    _lastVehicles.clear();
    _offlineSince.clear();
  }
}
