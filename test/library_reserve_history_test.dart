import 'dart:convert';
import 'dart:typed_data';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

class _MockLibraryHistoryAdapter implements HttpClientAdapter {
  _MockLibraryHistoryAdapter(this.pagesByIndexId);

  final Map<int, Map<String, dynamic>> pagesByIndexId;
  final List<int> requestedIndexIds = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.contains('/front/third/apps/seat/index')) {
      return ResponseBody.fromString('<html></html>', 200);
    }

    final indexId =
        int.tryParse(options.queryParameters['indexId']?.toString() ?? '0') ??
            0;
    requestedIndexIds.add(indexId);
    final payload = pagesByIndexId[indexId] ??
        {
          'success': true,
          'data': {'reserveList': <dynamic>[], 'exitNextPage': false},
        };

    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );
  }
}

void main() {
  group('LibraryReserveModel history fields', () {
    test('parses status 2 with signInTime, signBackTime, and learnDuration', () {
      final model = LibraryReserveModel.fromJson({
        'id': 197511091,
        'roomId': 14090,
        'deptId': 1001,
        'seatNum': '001',
        'firstLevelName': '图书馆',
        'secondLevelName': '5楼',
        'thirdLevelName': '读者休息交流室503',
        'startTime': 1793057400000,
        'endTime': 1793064600000,
        'signInTime': 1793057024000,
        'signBackTime': 1793057052000,
        'learnDuration': 3600000,
        'status': 2,
        'today': '2026-10-27',
        'type': -1,
      });

      expect(model.reserveStatus, ReserveStatus.signedOut);
      expect(model.reserveStatus.label, '已签退');
      expect(model.reserveStatus.canSignBack, isFalse);
      expect(model.signInTime, isNotNull);
      expect(model.signBackTime, isNotNull);
      expect(model.learnDurationMs, 3600000);
      expect(model.learnHours, closeTo(1.0, 0.0001));
      expect(model.hasLearned, isTrue);
    });

    test('parses status 7 with zero learnDuration', () {
      final model = LibraryReserveModel.fromJson({
        'id': 195455145,
        'roomId': 14088,
        'deptId': 1001,
        'seatNum': '012',
        'firstLevelName': '图书馆',
        'secondLevelName': '5楼',
        'thirdLevelName': '读者自习室505',
        'startTime': 1791964800000,
        'endTime': 1791972000000,
        'signInTime': null,
        'signBackTime': null,
        'learnDuration': 0,
        'status': 7,
        'today': '2026-10-14',
      });

      expect(model.reserveStatus, ReserveStatus.completed);
      expect(model.learnDurationMs, 0);
      expect(model.hasLearned, isFalse);
    });
  });

  group('LibraryGatewayImpl.fetchReserveHistory', () {
    test('paginates with cursor indexId and stops at since cutoff', () async {
      final t3 = DateTime(2026, 10, 20, 9, 0).millisecondsSinceEpoch;
      final t2 = DateTime(2026, 10, 10, 9, 0).millisecondsSinceEpoch;
      final t1 = DateTime(2026, 8, 15, 9, 0).millisecondsSinceEpoch;

      final adapter = _MockLibraryHistoryAdapter({
        0: {
          'success': true,
          'data': {
            'exitNextPage': true,
            'reserveList': [
              {
                'id': 300,
                'roomId': 1,
                'deptId': 1,
                'seatNum': '001',
                'firstLevelName': '图书馆',
                'secondLevelName': '5楼',
                'thirdLevelName': '自习室',
                'startTime': t3,
                'endTime': t3 + 7200000,
                'learnDuration': 5400000,
                'status': 2,
                'today': '2026-10-20',
              },
            ],
          },
        },
        300: {
          'success': true,
          'data': {
            'exitNextPage': true,
            'reserveList': [
              {
                'id': 200,
                'roomId': 1,
                'deptId': 1,
                'seatNum': '002',
                'firstLevelName': '图书馆',
                'secondLevelName': '5楼',
                'thirdLevelName': '自习室',
                'startTime': t2,
                'endTime': t2 + 7200000,
                'learnDuration': 0,
                'status': 7,
                'today': '2026-10-10',
              },
              {
                'id': 100,
                'roomId': 1,
                'deptId': 1,
                'seatNum': '003',
                'firstLevelName': '图书馆',
                'secondLevelName': '5楼',
                'thirdLevelName': '自习室',
                'startTime': t1,
                'endTime': t1 + 7200000,
                'learnDuration': 3600000,
                'status': 2,
                'today': '2026-08-15',
              },
            ],
          },
        },
      });

      final dio = Dio()..httpClientAdapter = adapter;
      final gateway = LibraryGatewayImpl(dio: dio);

      final records = await gateway.fetchReserveHistory(
        since: DateTime(2026, 9, 1),
      );

      expect(adapter.requestedIndexIds, [0, 300]);
      expect(records.map((r) => r.id).toList(), [300, 200]);
      expect(records.first.learnHours, closeTo(1.5, 0.001));
    });
  });
}
