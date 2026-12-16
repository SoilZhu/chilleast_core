import 'dart:convert';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);
}

void main() {
  group('CampusBusGatewayImpl', () {
    test('parses live busGps response', () async {
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) async {
          expect(
            options.path,
            'https://bus.jingzhixx.com/index.php/api/device/busGps',
          );
          return ResponseBody.fromString(
            jsonEncode({
              'data': {
                'server_time': 1000,
                'service_time': {'start': '07:00', 'end': '21:30'},
                'offline_buses': [3],
                'gps_data': [
                  {
                    'bus_id': 10,
                    'lat': 28.18453,
                    'lng': 113.08455,
                    'direct': 90,
                    'speed': 16,
                    'status': 1,
                    'age': 0,
                    'updated_at': 1000,
                  },
                ],
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });

      final gateway = CampusBusGatewayImpl(dio: dio);
      final snapshot = await gateway.fetchLiveGps();

      expect(snapshot.serverTime, 1000);
      expect(snapshot.serviceHoursText, '07:00 – 21:30');
      expect(snapshot.offlineBusIds, {3});
      expect(snapshot.rawPoints, hasLength(1));
      expect(snapshot.rawPoints.first.busId, 10);
    });

    test('throws NetworkFailureException on Dio error', () async {
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) async {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionTimeout,
          );
        });

      final gateway = CampusBusGatewayImpl(dio: dio);
      await expectLater(
        gateway.fetchLiveGps(),
        throwsA(isA<NetworkFailureException>()),
      );
    });
  });

  group('CampusBusTracker', () {
    test('infers inner/outer lines and estimates arrivals', () {
      final tracker = CampusBusTracker();
      final snapshot = CampusBusSnapshot.fromJson({
        'data': {
          'server_time': 1000,
          'gps_data': [
            {
              'bus_id': 10,
              'lat': 28.18453,
              'lng': 113.08455,
              'direct': 90,
              'speed': 16,
              'status': 1,
              'age': 0,
              'updated_at': 1000,
            },
            {
              'bus_id': 8,
              'lat': 28.181948,
              'lng': 113.084995,
              'direct': 0,
              'speed': 16,
              'status': 1,
              'age': 0,
              'updated_at': 1000,
            },
          ],
        },
      });

      final vehicles = tracker.process(snapshot);
      expect(vehicles, hasLength(2));

      final bus10 = vehicles.firstWhere((v) => v.id == 10);
      final bus8 = vehicles.firstWhere((v) => v.id == 8);
      expect(bus10.line, 0);
      expect(bus8.line, 1);

      final zhilan = tracker.routes[0].stops.firstWhere(
        (s) => s.name == '芷兰二食堂',
      );
      final innerArrivals = tracker.estimateArrivals(
        vehicles: vehicles,
        targetStop: zhilan,
        line: 0,
      );
      expect(innerArrivals, hasLength(1));
      expect(innerArrivals.first.busId, 10);
      expect(innerArrivals.first.minutes, greaterThan(0));
    });

    test('keeps parked vehicle for 1 minute then hides it', () {
      final tracker = CampusBusTracker();

      List<CampusBusVehicle> step(double time, int status) => tracker.process(
            CampusBusSnapshot.fromJson({
              'data': {
                'server_time': time,
                'gps_data': [
                  {
                    'bus_id': 8,
                    'lat': 28.181948,
                    'lng': 113.084995,
                    'direct': 180,
                    'speed': status == 1 ? 14 : 0,
                    'status': status,
                    'age': 0,
                    'updated_at': time,
                  },
                ],
              },
            }),
          );

      expect(step(1000, 1).single.moving, isTrue);
      expect(step(1005, 2).single.moving, isFalse);
      final parked55 = step(1060, 2);
      expect(parked55, hasLength(1));
      expect(parked55.single.moving, isFalse);
      expect(parked55.single.line, 0);

      expect(step(1066, 2), isEmpty);
    });

    test('excludes initially parked vehicle immediately until it moves', () {
      final tracker = CampusBusTracker();

      List<CampusBusVehicle> step(double time, int status) => tracker.process(
            CampusBusSnapshot.fromJson({
              'data': {
                'server_time': time,
                'gps_data': [
                  {
                    'bus_id': 8,
                    'lat': 28.181948,
                    'lng': 113.084995,
                    'direct': 180,
                    'speed': status == 1 ? 14 : 0,
                    'status': status,
                    'age': 0,
                    'updated_at': time,
                  },
                ],
              },
            }),
          );

      // Entering when vehicle is already parked excludes it immediately.
      expect(step(1000, 2), isEmpty);
      expect(step(1005, 2), isEmpty);

      // Once it starts moving, it appears and then keeps the 1-minute grace period when parked.
      expect(step(1010, 1).single.moving, isTrue);
      expect(step(1015, 2).single.moving, isFalse);
      expect(step(1076, 2), isEmpty);
    });

    test('marks offline vehicle gray for 30s then hides it', () {
      final tracker = CampusBusTracker();
      final moving = tracker.process(
        CampusBusSnapshot.fromJson({
          'data': {
            'server_time': 1000,
            'gps_data': [
              {
                'bus_id': 5,
                'lat': 28.17799,
                'lng': 113.08209,
                'direct': 270,
                'speed': 14,
                'status': 1,
                'age': 0,
                'updated_at': 1000,
              },
            ],
          },
        }),
      );
      expect(moving.single.offline, isFalse);

      final missing10 = tracker.process(
        const CampusBusSnapshot(
          rawPoints: [],
          offlineBusIds: {},
          serverTime: 1010,
        ),
      );
      expect(missing10, hasLength(1));
      expect(missing10.single.offline, isTrue);

      final missing35 = tracker.process(
        const CampusBusSnapshot(
          rawPoints: [],
          offlineBusIds: {},
          serverTime: 1035,
        ),
      );
      expect(missing35, isEmpty);
    });
  });
}
