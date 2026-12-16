import 'dart:convert';
import 'dart:typed_data';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

class _FakeYdjwxtTokenDelegate implements YdjwxtTokenDelegate {
  final List<bool> forceRefreshCalls = [];

  @override
  Future<String> getToken({bool forceRefresh = false}) async {
    forceRefreshCalls.add(forceRefresh);
    return forceRefresh ? 'token-2' : 'token-1';
  }
}

ResponseBody _jsonBody(Object payload, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(payload),
    statusCode,
    headers: {
      'content-type': ['application/json; charset=utf-8'],
    },
  );
}

const Map<String, dynamic> _sampleUpstreamResponse = {
  'Msg': 'success',
  'code': '1',
  'data': [
    {
      'ksh': '24430000000001',
      'sfzjh': '430100200601010000',
      'gender': '男',
      'dh': '13800000000',
      'className': '计算机科学与技术2401班',
      'idno': '430100200601010000',
      'mz': '汉族',
      'studentID': '202400000001',
      'inGrade': '2024',
      'school': '湖南农业大学',
      'name': '张三',
      'zzmm': '共青团员',
      'majorName': '计算机科学与技术',
      'dateBirth': '2006-01-01',
      'sfzczxkt': '1',
      'academy': '信息与智能科学技术学院',
      'trainingLevel': '本科',
    },
  ],
};

void main() {
  group('StudentProfileGatewayImpl', () {
    test('posts to /njwhd/student/my with token headers and strips sensitive fields',
        () async {
      RequestOptions? captured;
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        captured = options;
        return _jsonBody(_sampleUpstreamResponse);
      });

      final tokenDelegate = _FakeYdjwxtTokenDelegate();
      final gateway = StudentProfileGatewayImpl(
        dio: dio,
        tokenDelegate: tokenDelegate,
      );

      final profile = await gateway.fetchStudentProfile();

      expect(captured, isNotNull);
      expect(captured!.method, 'POST');
      expect(
        captured!.uri.toString(),
        'https://ydjwxt.hunau.edu.cn/njwhd/student/my',
      );
      expect(captured!.headers['token'], 'token-1');
      expect(captured!.headers['Origin'], 'https://ydjwxt.hunau.edu.cn');
      expect(
        captured!.headers['Referer'],
        'https://ydjwxt.hunau.edu.cn/hnnydx/',
      );
      expect(tokenDelegate.forceRefreshCalls, [false]);

      expect(profile.studentId, '202400000001');
      expect(profile.name, '张三');
      expect(profile.gender, '男');
      expect(profile.dateBirth, '2006-01-01');
      expect(profile.className, '计算机科学与技术2401班');
      expect(profile.majorName, '计算机科学与技术');
      expect(profile.academy, '信息与智能科学技术学院');
      expect(profile.trainingLevel, '本科');
      expect(profile.inGrade, '2024');

      final json = profile.toJson();
      expect(json.keys.toSet(), {
        'studentId',
        'name',
        'gender',
        'dateBirth',
        'className',
        'majorName',
        'academy',
        'trainingLevel',
        'inGrade',
      });
      for (final sensitive in [
        'ksh',
        'sfzjh',
        'dh',
        'idno',
        'mz',
        'zzmm',
        'sfzczxkt',
        'school',
      ]) {
        expect(json.containsKey(sensitive), isFalse);
      }
    });

    test('retries once with forceRefresh when upstream returns auth error code',
        () async {
      var callCount = 0;
      final tokensSeen = <String?>[];
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        callCount++;
        tokensSeen.add(options.headers['token']?.toString());
        if (callCount == 1) {
          return _jsonBody({'code': '0', 'Msg': 'token失效'});
        }
        return _jsonBody(_sampleUpstreamResponse);
      });

      final tokenDelegate = _FakeYdjwxtTokenDelegate();
      final gateway = StudentProfileGatewayImpl(
        dio: dio,
        tokenDelegate: tokenDelegate,
      );

      final profile = await gateway.fetchStudentProfile();
      expect(profile.studentId, '202400000001');
      expect(callCount, 2);
      expect(tokensSeen, ['token-1', 'token-2']);
      expect(tokenDelegate.forceRefreshCalls, [false, true]);
    });

    test('retries once on HTTP 401 and succeeds', () async {
      var callCount = 0;
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        callCount++;
        if (callCount == 1) {
          return _jsonBody({'error': 'unauthorized'}, statusCode: 401);
        }
        return _jsonBody(_sampleUpstreamResponse);
      });

      final tokenDelegate = _FakeYdjwxtTokenDelegate();
      final gateway = StudentProfileGatewayImpl(
        dio: dio,
        tokenDelegate: tokenDelegate,
      );

      final profile = await gateway.fetchStudentProfile();
      expect(profile.name, '张三');
      expect(callCount, 2);
      expect(tokenDelegate.forceRefreshCalls, [false, true]);
    });

    test('throws CampusException on non-auth business error', () async {
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((_) async {
        return _jsonBody({'code': '500', 'Msg': '服务异常'});
      });

      final gateway = StudentProfileGatewayImpl(
        dio: dio,
        tokenDelegate: _FakeYdjwxtTokenDelegate(),
      );

      await expectLater(
        gateway.fetchStudentProfile(),
        throwsA(isA<CampusException>()),
      );
    });

    test('throws UpstreamChangedException when data array is empty', () async {
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((_) async {
        return _jsonBody({'code': '1', 'Msg': 'success', 'data': []});
      });

      final gateway = StudentProfileGatewayImpl(
        dio: dio,
        tokenDelegate: _FakeYdjwxtTokenDelegate(),
      );

      await expectLater(
        gateway.fetchStudentProfile(),
        throwsA(isA<UpstreamChangedException>()),
      );
    });
  });

  group('StudentProfile model', () {
    test('round-trips via toJson / fromJson with value equality', () {
      const profile = StudentProfile(
        studentId: '202400000001',
        name: '张三',
        gender: '男',
        dateBirth: '2006-01-01',
        className: '计算机科学与技术2401班',
        majorName: '计算机科学与技术',
        academy: '信息与智能科学技术学院',
        trainingLevel: '本科',
        inGrade: '2024',
      );
      expect(StudentProfile.fromJson(profile.toJson()), profile);
      expect(StudentProfile.fromJson(profile.toJson()).hashCode, profile.hashCode);
    });
  });
}
