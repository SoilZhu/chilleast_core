import 'dart:convert';
import 'dart:math';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

void main() {
  group('TeachingEvalCrypto', () {
    test('encryptRequestPayload appends suffix and round-trips AES-128-ECB', () {
      final payload = {
        'SystemParams': {'ClientType': 1, 'ApiName': 'Login/GetPublicKey'},
        'RequestParams': <String, dynamic>{},
      };
      final cipher = TeachingEvalCrypto.encryptRequestPayload(payload);
      final decrypted = TeachingEvalCrypto.decryptRaw(cipher);
      expect(decrypted.endsWith('d^PrEK&c'), isTrue);
      final jsonPart =
          decrypted.substring(0, decrypted.length - 'd^PrEK&c'.length);
      expect(jsonDecode(jsonPart), equals(payload));
    });

    test('encryptAuthKey matches ohdave reversed little-endian RSA format', () {
      // Synthetic 1024-bit RSA test modulus (odd, 256 hex chars).
      final modulusHex =
          'b4c3d2e1f0a9b8c7d6e5f4a3b2c1d0e9f8a7b6c5d4e3f2a1b0c9d8e7f6a5b4c3'
          'a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1d2e3f4a5b6c7d8e9f0a1b3'
          '123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0'
          'fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543211';
      final keyHex = TeachingEvalCrypto.encryptAuthKey(
        '100001&202400000001',
        publicKeyHex: '010001',
        modulusHex: modulusHex,
        random: Random(42),
      );
      expect(keyHex.length, equals(256));
      expect(RegExp(r'^[0-9a-f]+$').hasMatch(keyHex), isTrue);
      // Deterministic under seeded RNG.
      final keyHex2 = TeachingEvalCrypto.encryptAuthKey(
        '100001&202400000001',
        publicKeyHex: '010001',
        modulusHex: modulusHex,
        random: Random(42),
      );
      expect(keyHex2, equals(keyHex));
    });
  });

  group('TeachingEval models', () {
    test('ReasonSetting triggers inside inclusive range', () {
      final setting = TeachingEvalReasonSetting.tryParse(
        '{"MinScore":70.0,"MinInclude":true,"MaxScore":96.0,"MaxInclude":true,"MaxTxtNum":15,"IsSetTxtNum":false}',
      )!;
      expect(setting.requiresReason(69.5), isFalse);
      expect(setting.requiresReason(70.0), isTrue);
      expect(setting.requiresReason(85.0), isTrue);
      expect(setting.requiresReason(96.0), isTrue);
      expect(setting.requiresReason(96.5), isFalse);
    });

    test('TeachingEvalItem computes time window status', () {
      final item = TeachingEvalItem.fromJson(
        {
          'PublishItemDetailId': 1,
          'QuestionnaireId': 16,
          'QuestionnaireName': '测试问卷',
          'EvaType': 'Final',
          'Semester': '2026-2027-1',
          'CourseCode': 'C001',
          'CourseName': '测试课程',
          'ClassCode': 'CL1',
          'ClassName': '测试班',
          'ClassNo': '01',
          'EvaTeacherName': '测试教师',
          'PersonCode': '000000000001',
          'Status': 0,
          'StartTime': '2026-12-28 08:00:00',
          'EndTime': '2027-01-17 23:59:59',
        },
        isAnswered: false,
      );
      expect(
        item.windowStatusAt(DateTime(2026, 12, 20)),
        TeachingEvalWindowStatus.upcoming,
      );
      expect(
        item.windowStatusAt(DateTime(2026, 12, 31)),
        TeachingEvalWindowStatus.open,
      );
      expect(
        item.windowStatusAt(DateTime(2027, 2, 1)),
        TeachingEvalWindowStatus.closed,
      );
    });

    test('TeachingEvalQuestionnaire parses choice and open text questions', () {
      final q = TeachingEvalQuestionnaire.fromJson({
        'Id': 16,
        'Name': '测试评价表',
        'Version': 2,
        'IsScore': 1,
        'QTResultValue': '{"EvaluateReason":"教学认真"}',
        'Items': [
          {
            'Id': 101,
            'SortNumber': 1,
            'Title': '<p>老师认真负责</p>',
            'SubjectType': 1,
            'Score': 5.0,
            'Props': jsonEncode({
              'CustomAttr': {
                'IsAllowNull': false,
                'DataOptions': {'MinTextNumber': 1},
              },
              'Items': {
                'Options': [
                  {'Id': 1, 'Title': '非常同意', 'BandScore': 5.0, 'SortNumber': 1},
                  {'Id': 2, 'Title': '同意', 'BandScore': 4.0, 'SortNumber': 2},
                ],
              },
            }),
          },
          {
            'Id': 102,
            'SortNumber': 2,
            'Title': '<p>建议</p>',
            'SubjectType': 4,
            'Score': 0.0,
            'Props': jsonEncode({
              'CustomAttr': {
                'IsAllowNull': false,
                'DataOptions': {
                  'MinTextNumber': 1,
                  'HasPositiveTag': true,
                  'HasNegativeTag': true,
                },
              },
              'Items': {
                'Options': [
                  {'Id': 1, 'Title': '选项一', 'BandScore': 0.0, 'SortNumber': 1},
                ],
              },
            }),
          },
        ],
      });
      expect(q.hasUnsupportedQuestions, isFalse);
      expect(q.evaluateReason, '教学认真');
      expect(q.questions.first.title, '老师认真负责');
      expect(q.questions.first.isSingleChoice, isTrue);
      expect(q.questions.last.isOpenText, isTrue);
      expect(q.questions.last.hasPositiveTag, isTrue);
    });

    test('normalizes numeric EvaType and resolves DetailId from header', () {
      expect(normalizeTeachingEvalType(1), 'Final');
      expect(normalizeTeachingEvalType('5'), 'Middle');
      expect(normalizeTeachingEvalType('Final'), 'Final');

      final task = TeachingEvalTaskSummary.fromJson({
        'TaskId': 4,
        'QuestionnaireId': 16,
        'QuestionnaireName': '期末评价',
        'EvaType': 1,
        'EvaTypeName': '期末评价',
        'OwnerCode': '2412001',
        'OwnerName': '教务处',
        'AnsweredCount': 0,
        'TotalAnswerCount': 12,
      });
      expect(task.evaType, 'Final');

      final item = TeachingEvalItem.fromJson(
        {
          'PublishItemDetailId': 0,
          'QuestionnaireId': 16,
          'EvaType': 1,
          'CourseCode': 'C001',
          'ClassCode': 'CL1',
          'EvaTeacherCode': 'T001',
          'PersonCode': '000000000001',
        },
        isAnswered: false,
      );
      expect(item.evaType, 'Final');
      expect(item.targetKey, 'C001|T001|CL1');

      final header = TeachingEvalHeader.fromJson({
        'Id': 16,
        'Name': '期末评价',
        'CourseList': [
          {
            'CourseCode': 'C001',
            'TeacherList': [
              {
                'TeacherCode': 'T001',
                'ClassCode': 'CL1',
                'TeacherName': '测试老师',
                'DetailId': 1060973,
                'AnswerStatus': 0,
              },
            ],
          },
        ],
      });
      expect(header.resolveDetailId(item), 1060973);
    });
  });

  group('TeachingEvalGatewayImpl', () {
    test('exchanges onlyKey and rotates rolling token', () async {
      final dio = Dio();
      final seenRequests = <Map<String, dynamic>>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final decoded = TeachingEvalCrypto.decryptRaw(options.data as String);
            final jsonText =
                decoded.substring(0, decoded.length - 'd^PrEK&c'.length);
            seenRequests.add(jsonDecode(jsonText) as Map<String, dynamic>);

            if (options.path.contains('GetUserContextByToken')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: jsonEncode({
                    'Status': 200,
                    'Success': true,
                    'Token': 'token-v1',
                    'Value': {
                      'Code': '000000000001',
                      'Name': '测试同学',
                      'UniversityCode': '10537',
                      'CurrentSemester': '2026-2027-1',
                      'DegreeLevel': 0,
                    },
                  }),
                ),
              );
            }

            if (options.path.contains('GetMyTaskItemByAnswerStatus')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: jsonEncode({
                    'Token': 'token-v2',
                    'Value': {
                      'TotalCount': 1,
                      'Items': [
                        {
                          'TaskId': 4,
                          'QuestionnaireId': 16,
                          'QuestionnaireName': '期末评价',
                          'EvaType': 'Final',
                          'EvaTypeName': '期末评价',
                          'OwnerCode': '0000',
                          'OwnerName': '教务处',
                          'AnsweredCount': 0,
                          'TotalAnswerCount': 2,
                        },
                      ],
                    },
                  }),
                ),
              );
            }

            return handler.reject(DioException(requestOptions: options));
          },
        ),
      );

      final gateway = TeachingEvalGatewayImpl(dio: dio);
      final session = await gateway.authenticateWithOnlyKey('fake-only-key');
      expect(session.token, 'token-v1');

      final tasks = await gateway.fetchTaskSummaries();
      expect(tasks, hasLength(1));
      expect(tasks.first.taskId, 4);
      expect(seenRequests.last['SystemParams']['Token'], 'token-v1');
      expect(gateway.currentSession?.token, 'token-v2');
    });
  });
}
