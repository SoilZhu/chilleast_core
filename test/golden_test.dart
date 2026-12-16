/// Golden tests over the committed fixture corpus.
///
/// Each case pins a real (or faithfully reconstructed) upstream payload to the
/// exact parser output it must produce. This is the Dart half of the
/// cross-language contract; `chilleast-browser` validates the same
/// `schema.json` files with ajv on the TypeScript side.
///
/// Adding a fixture means: drop the raw file in `test/fixtures/<group>/`, add a
/// case here, and emit the expected shape from the parser itself.
library;

import 'dart:convert';
import 'dart:io';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:test/test.dart';

import 'support/schema_validator.dart';

/// Root of the committed corpus, resolved from the package root (`dart test`
/// runs with the package as cwd, so a relative path is enough).
final Directory _fixtureRoot = Directory('test/fixtures');

String _readText(String group, String name) =>
    File('${_fixtureRoot.path}/$group/$name').readAsStringSync();

List<int> _readBytes(String group, String name) =>
    File('${_fixtureRoot.path}/$group/$name').readAsBytesSync();

dynamic _readJson(String group, String name) =>
    jsonDecode(_readText(group, name));

void main() {
  group('fixtures on disk', () {
    test('every contracted group has at least one raw input', () {
      const expectedGroups = {
        'campus-card',
        'classrooms',
        'cloudisk-backup',
        'dormitory',
        'exams',
        'hot-water',
        'library',
        'repair-orders',
        'scores',
        'student-profile',
        'sunshine',
        'timetable',
        'timetable-rules',
        'xgxt-leave',
      };
      final present = _fixtureRoot
          .listSync()
          .whereType<Directory>()
          .map((d) => d.uri.pathSegments.where((s) => s.isNotEmpty).last)
          .toSet();
      expect(present, containsAll(expectedGroups));
    });
  });

  // ------------------------------------------------------------------
  // 教务：移动教务 JSON 课表
  // ------------------------------------------------------------------
  group('timetable / week-json.json', () {
    late Map<String, dynamic> json;

    setUpAll(() =>
        json = _readJson('timetable', 'week-json.json') as Map<String, dynamic>);

    test('extractFirstWeekMonday resolves week 12 back to 2026-09-07', () {
      // The payload's Monday is 2026-11-23 and it is week 12,
      // so week 1 Monday is 11 weeks earlier.
      expect(
        YdjwxtJsonParser.extractFirstWeekMonday(json),
        DateTime(2026, 9, 7),
      );
    });

    test('parseWeekJson decodes classTime into day and periods', () {
      final courses = YdjwxtJsonParser.parseWeekJson(json);

      // 6 rows, one has an empty courseName -> 5 survive.
      expect(courses, hasLength(5));

      final compiler = courses.firstWhere((c) => c.name == '编译原理');
      expect(compiler.teacher, '王建国');
      expect(compiler.classroom, '十教 305');
      expect(compiler.dayOfWeek, 1);
      expect(compiler.startPeriod, 3);
      expect(compiler.endPeriod, 4);
      expect(compiler.periods, '03-04');
      expect(compiler.weeks, '1-16(周)');
      expect(compiler.id, 'c-0001');
    });

    test('coursesNote extends a short range into a 4-period block', () {
      final lab = YdjwxtJsonParser.parseWeekJson(json)
          .firstWhere((c) => c.name == '大学物理实验');
      // classTime "50910" gives 09-10; coursesNote "4" stretches to 09-12.
      expect(lab.startPeriod, 9);
      expect(lab.endPeriod, 12);
    });

    test('weekNoteDetail is the fallback when classTime is missing', () {
      final policy = YdjwxtJsonParser.parseWeekJson(json)
          .firstWhere((c) => c.name == '形势与政策');
      expect(policy.startPeriod, 5);
      expect(policy.endPeriod, 6);
    });

    test('weekDay "0" normalizes to Sunday (7)', () {
      final pe = YdjwxtJsonParser.parseWeekJson(json)
          .firstWhere((c) => c.name == '体育（羽毛球）');
      expect(pe.dayOfWeek, 7);
    });

    test('mergeWeeks deduplicates identical courses across weeks', () {
      final week = YdjwxtJsonParser.parseWeekJson(json);
      final merged = YdjwxtJsonParser.mergeWeeks([week, week]);
      expect(merged, hasLength(week.length));
    });
  });

  // ------------------------------------------------------------------
  // 教务：旧版 HTML 课表
  // ------------------------------------------------------------------
  group('timetable / legacy-timetable.html', () {
    late List<CourseModel> courses;

    setUpAll(() {
      courses = TimetableHtmlParser.parseTimetable(
        _readText('timetable', 'legacy-timetable.html'),
      );
    });

    test('parses every populated cell', () {
      // 6 distinct cells carry a course; one of them holds two blocks.
      expect(courses, hasLength(7));
    });

    test('dayOfWeek follows the td index, not the course name', () {
      // Monday is the SECOND td of a row (the first is the period label).
      final compiler = courses.firstWhere((c) => c.name == '编译原理');
      expect(compiler.dayOfWeek, 1);
      expect(compiler.startPeriod, 1);
      expect(compiler.endPeriod, 2);

      expect(courses.firstWhere((c) => c.name == '操作系统').dayOfWeek, 3);

      final network = courses.firstWhere((c) => c.name == '计算机网络');
      expect(network.dayOfWeek, 4);
      expect(network.startPeriod, 3);
      expect(network.endPeriod, 4);
    });

    test('teacher comes from the 教师 font, classroom from 教室', () {
      final compiler = courses.firstWhere((c) => c.name == '编译原理');
      expect(compiler.teacher, '王建国');
      expect(compiler.classroom, '十教 305');
    });

    test('a week range with a gap keeps every segment', () {
      // The page writes `1-12(周),14-16(周)`. Dropping the second segment would
      // silently delete the second half of the term from the timetable.
      expect(
        courses.firstWhere((c) => c.name == '操作系统').weeks,
        '1-12,14-16(周)',
      );
    });

    test('two blocks in one cell both survive with distinct ids', () {
      final lab = courses.where((c) => c.startPeriod == 9).toList();
      expect(lab, hasLength(2));
      expect(lab.map((c) => c.name).toSet(), {'大学物理实验', '电子技术实验'});
      expect(lab.map((c) => c.teacher).toSet(), {'陈志强', '胡军'});
      expect(lab.first.id, isNot(lab.last.id));
      expect(lab.first.id, endsWith('_block1'));
      expect(lab.last.id, endsWith('_block2'));
    });
  });

  // ------------------------------------------------------------------
  // 成绩
  // ------------------------------------------------------------------
  group('scores', () {
    test('parseSemesterList flags exactly one active semester', () {
      final json =
          _readJson('scores', 'semester-list.json') as Map<String, dynamic>;
      final semesters =
          ScoreParser.parseSemesterList(json['data'] as List<dynamic>);
      expect(semesters, hasLength(3));
      expect(semesters.where((s) => s.isActive), hasLength(1));
      expect(semesters.first.id, '2026-2027-1');
      expect(semesters.first.isActive, isTrue);
    });

    test('parseScoreList keeps non-numeric grades as strings', () {
      final json = _readJson('scores', 'term-gpa.json') as Map<String, dynamic>;
      final scores = ScoreParser.parseScoreList(json['data'] as List<dynamic>);
      expect(scores, hasLength(3));

      final compiler = scores.first;
      expect(compiler.courseName, '编译原理');
      expect(compiler.score, '92');
      expect(compiler.credit, '3.5');
      expect(compiler.courseCode, 'B0301001');
      expect(compiler.examType, '正常考试');

      // "优秀" / "缓考" must survive verbatim, not be parsed as numbers.
      expect(scores.map((s) => s.score), containsAll(<String>['优秀', '缓考']));
    });

    test('token-expired.json is recognized as an auth error', () {
      final json =
          _readJson('scores', 'token-expired.json') as Map<String, dynamic>;
      expect(
        ScoreParser.isAuthError(
          json['code']?.toString(),
          json['Msg']?.toString(),
        ),
        isTrue,
      );
    });

    test('a healthy payload is not an auth error', () {
      final json =
          _readJson('scores', 'semester-list.json') as Map<String, dynamic>;
      expect(
        ScoreParser.isAuthError(
          json['code']?.toString(),
          json['Msg']?.toString(),
        ),
        isFalse,
      );
    });
  });

  // ------------------------------------------------------------------
  // 移动教务个人信息
  // ------------------------------------------------------------------
  group('student-profile / my.json', () {
    test('parseProfileData extracts only the 9 public fields and strips sensitive fields', () {
      final json = _readJson('student-profile', 'my.json') as Map<String, dynamic>;
      final profile = StudentProfileParser.parseProfileData(json['data']);

      expect(profile.studentId, '202400000001');
      expect(profile.name, '张三');
      expect(profile.gender, '男');
      expect(profile.dateBirth, '2006-01-01');
      expect(profile.className, '计算机科学与技术2401班');
      expect(profile.majorName, '计算机科学与技术');
      expect(profile.academy, '信息与智能科学技术学院');
      expect(profile.trainingLevel, '本科');
      expect(profile.inGrade, '2024');

      final serialized = profile.toJson();
      expect(
        serialized,
        equals(_readJson('student-profile', 'expected-student-profile.json')),
      );
      expect(serialized.keys.toSet(), {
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
    });
  });

  // ------------------------------------------------------------------
  // 空教室
  // ------------------------------------------------------------------
  group('classrooms', () {
    test('parseBuildings and parseNodes parse YDJWXT filter payloads', () {
      final buildings = ClassroomParser.parseBuildings({
        'code': '1',
        'Msg': 'success',
        'data': [
          {'buildingName': '第一教学楼', 'buildingId': '06'},
          {'buildingName': '第十教学楼', 'buildingId': '10'},
        ],
      });
      expect(buildings, hasLength(2));
      expect(buildings.first.buildingName, '第一教学楼');
      expect(buildings.first.buildingId, '06');

      final nodes = ClassroomParser.parseNodes({
        'code': '1',
        'Msg': 'success',
        'data': [
          {'nodeName': '01', 'nodeId': '01'},
          {'nodeName': '02', 'nodeId': '02'},
        ],
      });
      expect(nodes.map((n) => n.nodeId), ['01', '02']);
    });

    test('parseClassroomsJson tolerates numeric and empty ZWS', () {
      final json =
          _readJson('classrooms', 'refresh-json.json') as Map<String, dynamic>;
      final rooms = ClassroomParser.parseClassroomsJson(json);

      expect(rooms, hasLength(3));
      expect(rooms[0].jsmc, '十教305');
      expect(rooms[0].zws, '60');
      // ZWS arrived as a JSON number here and is stringified verbatim.
      expect(rooms[1].zws, '48');
      expect(rooms[2].jsmc, '九教201');
    });

    test('an empty data array yields no rooms', () {
      final json =
          _readJson('classrooms', 'empty-result.json') as Map<String, dynamic>;
      expect(ClassroomParser.parseClassroomsJson(json), isEmpty);
    });
  });

  // ------------------------------------------------------------------
  // 阳光服务（GBK）
  // ------------------------------------------------------------------
  group('sunshine / GBK decoding', () {
    test('form-gbk.html decodes to a usable identity', () {
      final text =
          SunshineParser.decodeGbkBytes(_readBytes('sunshine', 'form-gbk.html'));
      expect(text, contains('阳光服务中心'));

      final identity = SunshineIdentity.fromHtml(text);
      expect(identity, isNotNull);
      expect(identity!.cardCode, '202400000001');
      expect(identity.name, '测试学生');
      expect(identity.phone, '13800000000');
    });

    test('form-lying-utf8.html still decodes as GBK', () {
      // The page declares utf-8 but the bytes are GBK. This is the exact quirk
      // the gateway exists to survive, so the fixture must stay undecodable as
      // UTF-8 -- if this stops throwing, the fixture has drifted.
      final bytes = _readBytes('sunshine', 'form-lying-utf8.html');
      expect(() => utf8.decode(bytes), throwsFormatException);

      final text = SunshineParser.decodeGbkBytes(bytes);
      expect(text, contains('阳光服务中心'));
      expect(SunshineIdentity.fromHtml(text)?.name, '测试学生');
    });

    test('statistics payload parses counts', () {
      final text = SunshineParser.decodeGbkBytes(
        _readBytes('sunshine', 'statistics-gbk.json'),
      );
      final stats =
          SunshineStatistics.fromJson(jsonDecode(text) as Map<String, dynamic>);
      expect(stats.total, '128');
      expect(stats.processing, '17');
      expect(stats.completed, '111');
    });

    test('letters payload maps rows and status labels', () {
      final text = SunshineParser.decodeGbkBytes(
        _readBytes('sunshine', 'letters-gbk.json'),
      );
      final rows =
          (jsonDecode(text) as Map<String, dynamic>)['rows'] as List<dynamic>;
      final letters = rows
          .whereType<Map>()
          .map((r) => SunshineLetter.fromJson(r.cast<String, dynamic>()))
          .toList();

      expect(letters, hasLength(2));
      expect(letters.first.title, '图书馆三楼空调无法制冷');
      expect(letters.first.department, '后勤保障处');
      expect(letters.first.statusLabel, '办理中');
      // AddTime is truncated to the date part.
      expect(letters.first.date, '2026-11-28');
      expect(letters[1].statusLabel, '已办结');
    });

    test('ticket detail reduces a compound surname to the surname only', () {
      final text = SunshineParser.decodeGbkBytes(
        _readBytes('sunshine', 'ticket-detail-gbk.json'),
      );
      final row =
          ((jsonDecode(text) as Map<String, dynamic>)['rows'] as List<dynamic>)
              .first as Map<String, dynamic>;
      final detail = SunshineTicketDetail.fromJson(row);

      expect(detail.rawSubmitter, '欧阳修');
      expect(detail.submitter, '欧阳');
      expect(detail.isCompleted, isTrue);
      expect(detail.content, contains('空调'));
      expect(detail.remark, contains('检修'));
    });

    test('departments payload parses into code/name pairs', () {
      final text = SunshineParser.decodeGbkBytes(
        _readBytes('sunshine', 'departments-gbk.json'),
      );
      final rows =
          (jsonDecode(text) as Map<String, dynamic>)['rows'] as List<dynamic>;
      final departments = rows
          .whereType<Map>()
          .map((r) => SunshineDepartment.fromJson(r.cast<String, dynamic>()))
          .toList();
      expect(departments, hasLength(3));
      expect(departments[1].code, 'D02');
      expect(departments[1].name, '教务处');
    });

    test('submit answers are bare tokens, not JSON', () {
      expect(
        SunshineParser.decodeGbkBytes(_readBytes('sunshine', 'submit-ok.txt')),
        '1',
      );
      expect(
        SunshineParser.decodeGbkBytes(
          _readBytes('sunshine', 'submit-duplicate.txt'),
        ),
        '2',
      );
      expect(
        SunshineParser.decodeGbkBytes(_readBytes('sunshine', 'submit-error.txt')),
        'errer',
      );
    });

    test('encodeGbkForm percent-encodes Chinese and drops emoji', () {
      final encoded = SunshineParser.encodeGbkForm({'title': '空调😀'});
      expect(encoded, startsWith('title='));
      expect(encoded, contains('%'));
      // '空' in GBK is 0xBF 0xD5
      expect(encoded, contains('%BF%D5'));
      expect(encoded, isNot(contains('😀')));
    });
  });

  // ------------------------------------------------------------------
  // 学工请假
  // ------------------------------------------------------------------
  group('xgxt-leave', () {
    test('types and regions parse into the expected tree', () {
      final types = _readJson('xgxt-leave', 'types.json') as List<dynamic>;
      expect(types, hasLength(3));
      expect((types.first as Map)['text'], '事假');

      final regions = _readJson('xgxt-leave', 'regions.json') as List<dynamic>;
      expect(regions, hasLength(2));
      final hunan = regions.first as Map;
      expect(hunan['text'], '湖南省');
      expect(hunan['children'] as List, hasLength(1));
    });

    test('list rows expose status labels and delete eligibility', () {
      final json =
          _readJson('xgxt-leave', 'apply-stu-list.json') as Map<String, dynamic>;
      final rows = (json['aaData'] as List<dynamic>)
          .whereType<Map>()
          .map((r) => LeaveRecord.fromJson(r.cast<String, dynamic>()))
          .toList();

      expect(rows, hasLength(3));

      // 待审核 -> deletable.
      expect(rows[0].statusLabel, '待审核');
      expect(rows[0].canDelete, isTrue);
      expect(rows[0].durationLabel, '2天4小时');
      expect(rows[0].hasFile, isTrue);
      expect(rows[0].typeName, '事假');

      // 已审核 + result -> composed label, not deletable.
      expect(rows[1].statusLabel, '已审核·同意');
      expect(rows[1].canDelete, isFalse);
      expect(rows[1].durationLabel, '1天');

      // 审核中; TS/HOUR arrive as strings here.
      expect(rows[2].statusLabel, '审核中');
      expect(rows[2].days, 0);
      expect(rows[2].hours, 10);
      expect(rows[2].durationLabel, '10小时');
    });

    test('calculate payload exposes day and hour', () {
      final json =
          _readJson('xgxt-leave', 'calculate.json') as Map<String, dynamic>;
      expect(json['day'], 2);
      expect(json['hour'], 4);
    });
  });

  // ------------------------------------------------------------------
  // 云盘双轨仲裁
  // ------------------------------------------------------------------
  group('cloudisk-backup / dual-track arbitration', () {
    List<CloudiskEntry> entriesOf(String name) {
      final json = _readJson('cloudisk-backup', name) as Map<String, dynamic>;
      return (json['list'] as List<dynamic>)
          .whereType<Map>()
          .map((e) => CloudiskEntry.fromRaw(e.cast<String, dynamic>()))
          .toList();
    }

    List<CloudiskEntry> ofTrack(List<CloudiskEntry> entries,
        CloudiskBackupTrack track) {
      return entries
          .where((e) => CloudiskBackupRules.parseFileName(e.name)?.track == track)
          .toList();
    }

    test('file names decode into slot, stamp and track', () {
      final modern = CloudiskBackupRules.parseFileName(
        'chilleast-modern-20261128-213000.json',
      );
      expect(modern, isNotNull);
      expect(modern!.track, CloudiskBackupTrack.modern);
      // The modern track reuses slot "b" so the phone app's lexicographic
      // "pick newest" keeps working.
      expect(modern.slot, 'b');
      expect(modern.stamp, '20261128-213000');

      final legacy = CloudiskBackupRules.parseFileName(
        'chilleast-backup-a-20261120-090000.json',
      );
      expect(legacy!.track, CloudiskBackupTrack.legacy);
      expect(legacy.slot, 'a');
    });

    test('unrelated cloud files are ignored', () {
      expect(CloudiskBackupRules.parseFileName('pubspec.yaml'), isNull);
      expect(CloudiskBackupRules.parseFileName('chilleast-backup-b.json'), isNull);
      expect(
        CloudiskBackupRules.parseFileName('chilleast-modern-2026.json'),
        isNull,
      );
    });

    test('modern-only listing arbitrates to modern', () {
      final entries = entriesOf('listing-modern-only.json');
      final decision = CloudiskBackupRules.decide(
        CloudiskBackupRules.pickLatest(entries, CloudiskBackupTrack.modern),
        CloudiskBackupRules.pickLatest(entries, CloudiskBackupTrack.legacy),
      );

      expect(decision, isNotNull);
      expect(decision!.branch, CloudiskBackupBranch.modern);
      expect(decision.modernStamp, '20261126-213000');
      expect(decision.legacy, isNull);
    });

    test('legacy-only listing arbitrates to legacy-only', () {
      final entries = entriesOf('listing-legacy-only.json');
      final decision = CloudiskBackupRules.decide(
        CloudiskBackupRules.pickLatest(entries, CloudiskBackupTrack.modern),
        CloudiskBackupRules.pickLatest(entries, CloudiskBackupTrack.legacy),
      );

      expect(decision!.branch, CloudiskBackupBranch.legacyOnly);
      // -b- outranks -a- within the legacy track, and the newer stamp wins.
      expect(decision.legacyStamp, '20261127-090000');
      expect(decision.modern, isNull);
    });

    test('both tracks present arbitrates to merged', () {
      final entries = entriesOf('listing-both-tracks.json');
      final decision = CloudiskBackupRules.decide(
        CloudiskBackupRules.pickLatest(entries, CloudiskBackupTrack.modern),
        CloudiskBackupRules.pickLatest(entries, CloudiskBackupTrack.legacy),
      );

      expect(decision!.branch, CloudiskBackupBranch.merged);
      expect(decision.modernStamp, '20261126-213000');
      expect(decision.legacyStamp, '20261127-090000');
    });

    test('an empty directory produces no decision at all', () {
      expect(CloudiskBackupRules.pickLatest(const [], CloudiskBackupTrack.modern),
          isNull);
      expect(CloudiskBackupRules.decide(null, null), isNull);
      expect(
        CloudiskBackupRules.countByTrack(const []),
        (modern: 0, legacy: 0),
      );
    });

    test('merge folds a legacy document into the modern envelope', () {
      final modern = _readJson('cloudisk-backup', 'modern-document.json')
          as Map<String, dynamic>;
      final legacy = _readJson('cloudisk-backup', 'legacy-document.json')
          as Map<String, dynamic>;

      final merged = CloudiskBackupRules.merge(modern, legacy);

      // Envelope is forced to modern regardless of input.
      expect(merged['format'], CloudiskBackupFormat.modern);

      // Both documents carry different `settings.theme`; the modern one wins.
      final settings = merged['settings'] as Map<String, dynamic>;
      expect(settings['theme'], 'dark');
      // A legacy-only base setting overrides the modern absence.
      expect(settings['courseReminderMinutes'], 15);

      // settings.appearance comes from legacy (merge step 2).
      final appearance = settings['appearance'] as Map<String, dynamic>;
      expect(appearance['homeItems'], ['scores']);

      final localData = merged['localData'] as Map<String, dynamic>;
      // localData.timetableRules is overwritten by legacy (merge step 3).
      final rules = localData['timetableRules'] as List<dynamic>;
      expect(rules, hasLength(1));
      expect((rules.first as Map)['id'], 'rule-2');

      // manualExamList is renamed to examList (merge step 4).
      expect(localData.containsKey('manualExamList'), isFalse);
      expect((localData['examList'] as List), hasLength(1));

      // Sibling modern keys untouched.
      expect((localData['courses'] as List), hasLength(1));
    });

    test('retention keeps 3 newest and marks the older two stale', () {
      final entries = entriesOf('listing-retention.json');
      final modern = ofTrack(entries, CloudiskBackupTrack.modern);

      expect(CloudiskBackupRules.countByTrack(entries).modern, 5);

      final newest = CloudiskBackupRules.pickLatest(
        entries,
        CloudiskBackupTrack.modern,
      )!;
      expect(newest.name, 'chilleast-modern-20261126-213000.json');

      final stale = CloudiskBackupRules.pickStale(
        modern,
        keepResid: newest.id,
        track: CloudiskBackupTrack.modern,
      );

      // 5 files, keep 3 -> 2 staled.
      expect(stale, hasLength(2));
      // The keeper is never deleted.
      expect(stale.any((e) => e.id == newest.id), isFalse);
      // Only strictly older files go.
      for (final entry in stale) {
        final stamp = CloudiskBackupRules.parseFileName(entry.name)!.stamp;
        expect(stamp.compareTo('20261126-213000') < 0, isTrue);
      }
    });

    test('buildStamp renders Beijing time even from a UTC instant', () {
      // 2026-11-28T13:30Z == 21:30 in Beijing (+8).
      expect(
        CloudiskBackupRules.buildStamp(DateTime.utc(2026, 11, 28, 13, 30)),
        '20261128-213000',
      );
    });

    test('buildFileName pins the legacy slot to b', () {
      final at = DateTime.utc(2026, 11, 28, 13, 30);
      expect(
        CloudiskBackupRules.buildFileName(CloudiskBackupTrack.legacy, at),
        'chilleast-backup-b-20261128-213000.json',
      );
      expect(
        CloudiskBackupRules.buildFileName(CloudiskBackupTrack.modern, at),
        'chilleast-modern-20261128-213000.json',
      );
    });

    test('buildUniqueFileName bumps the timestamp on a collision', () {
      final at = DateTime.utc(2026, 11, 28, 13, 30);
      final unique = CloudiskBackupRules.buildUniqueFileName(
        CloudiskBackupTrack.legacy,
        at,
        {'chilleast-backup-b-20261128-213000.json'},
      );
      expect(unique, 'chilleast-backup-b-20261128-213001.json');
    });
  });

  // ------------------------------------------------------------------
  // 跨语言契约：每个 expected 样本都必须符合自己的 schema
  //
  // Dart 侧校验「Parser 输出 == expected.json」并且「expected.json 符合
  // schema.json」；TS 侧（chilleast-browser 的 vitest）用 ajv 校验同一批
  // schema。两边各自跑，契约漂移时总有一侧会红。
  // ------------------------------------------------------------------
  group('schema contracts', () {
    /// (schema file, expected sample file, optional sub-key extractor)
    final cases = <String, ({String schema, String sample, String? pick})>{
      'cloudisk-backup/listing': (
        schema: 'cloudisk-backup/schema-listing.json',
        sample: 'cloudisk-backup/expected-listing.json',
        pick: null,
      ),
      'cloudisk-backup/document': (
        schema: 'cloudisk-backup/schema-document.json',
        sample: 'cloudisk-backup/expected-document.json',
        pick: null,
      ),
      'timetable-rules/rules': (
        schema: 'timetable-rules/schema-rules.json',
        sample: 'timetable-rules/expected-rules.json',
        pick: null,
      ),
      'timetable/week': (
        schema: 'timetable/schema-week.json',
        sample: 'timetable/expected-week.json',
        pick: null,
      ),
      'timetable/html-courses': (
        schema: 'timetable/schema-html-courses.json',
        sample: 'timetable/expected-html-courses.json',
        pick: null,
      ),
      'scores/semesters': (
        schema: 'scores/schema-semesters.json',
        sample: 'scores/expected-semesters.json',
        pick: null,
      ),
      'scores/scores': (
        schema: 'scores/schema-scores.json',
        sample: 'scores/expected-scores.json',
        pick: null,
      ),
      'student-profile/my': (
        schema: 'student-profile/schema-student-profile.json',
        sample: 'student-profile/expected-student-profile.json',
        pick: null,
      ),
      'classrooms/rooms': (
        schema: 'classrooms/schema-rooms.json',
        sample: 'classrooms/expected-rooms.json',
        pick: null,
      ),
      'sunshine/letters': (
        schema: 'sunshine/schema-letters.json',
        sample: 'sunshine/expected-letters.json',
        pick: null,
      ),
      'sunshine/ticket-detail': (
        schema: 'sunshine/schema-ticket-detail.json',
        sample: 'sunshine/expected-ticket-detail.json',
        pick: null,
      ),
      'xgxt-leave/records': (
        schema: 'xgxt-leave/schema-records.json',
        sample: 'xgxt-leave/expected-records.json',
        pick: null,
      ),
      'campus-card/payment-code': (
        schema: 'campus-card/schema-payment-code.json',
        sample: 'campus-card/expected-payment-code.json',
        pick: null,
      ),
      'campus-card/home-scan': (
        schema: 'campus-card/schema-home-scan.json',
        sample: 'campus-card/expected-home-scan.json',
        pick: null,
      ),
      'library/seat-match': (
        schema: 'library/schema-seat-match.json',
        sample: 'library/expected-seat-match.json',
        pick: null,
      ),
      'library/book-search': (
        schema: 'library/schema-book-search.json',
        sample: 'library/expected-book-search.json',
        pick: null,
      ),
      'library/book-detail': (
        schema: 'library/schema-book-detail.json',
        sample: 'library/expected-book-detail.json',
        pick: null,
      ),
      'repair-orders/order-list': (
        schema: 'repair-orders/schema-order-list.json',
        sample: 'repair-orders/expected-order-list.json',
        pick: null,
      ),
      'dormitory/info': (
        schema: 'dormitory/schema-dormitory.json',
        sample: 'dormitory/expected-dormitory.json',
        pick: null,
      ),
      'exams/detail': (
        schema: 'exams/schema-exam-detail.json',
        sample: 'exams/expected-exam-detail.json',
        pick: null,
      ),
    };

    for (final entry in cases.entries) {
      test('${entry.key} sample satisfies its schema', () {
        final schema = File('${_fixtureRoot.path}/${entry.value.schema}')
            .readAsStringSync();
        final sample = jsonDecode(
          File('${_fixtureRoot.path}/${entry.value.sample}')
              .readAsStringSync(),
        );
        expectValidAgainst(schema, sample);
      });
    }

    test('the validator actually rejects a broken document', () {
      // Guards the guard: a validator that accepts everything would make every
      // case above meaningless.
      final schema = File(
        '${_fixtureRoot.path}/classrooms/schema-rooms.json',
      ).readAsStringSync();

      expect(
        () => expectValidAgainst(schema, [
          {'JSMC': '十教305', 'ZWS': 60},
        ]),
        throwsA(isA<SchemaViolation>()),
      );
    });
  });

  // ------------------------------------------------------------------
  // 课表调整规则
  // ------------------------------------------------------------------
  group('timetable-rules', () {
    test('readTimetableRules finds rules under localData', () {
      final doc = _readJson('timetable-rules', 'rules-document.json')
          as Map<String, dynamic>;

      final raw = CloudiskBackupRules.readTimetableRules(doc);
      expect(raw, hasLength(3));

      final rules = raw
          .whereType<Map>()
          .map((r) => TimetableRule.fromJson(r.cast<String, dynamic>()))
          .toList();
      expect(rules, hasLength(3));
      expect(
        rules.map((r) => r.type).toSet(),
        containsAll(TimetableRule.supportedTypes),
      );
      // Disabled rules are preserved, not filtered on read.
      expect(rules.firstWhere((r) => r.type == 'suspension').enabled, isFalse);
      expect(
        rules.firstWhere((r) => r.type == 'customCourse').data['name'],
        '学术写作',
      );
    });

    test('readTimetableRules returns [] when the key is absent', () {
      expect(CloudiskBackupRules.readTimetableRules({'localData': {}}), isEmpty);
      expect(CloudiskBackupRules.readTimetableRules({}), isEmpty);
    });

    test('withTimetableRules replaces only the rules array', () {
      final doc = _readJson('timetable-rules', 'rules-document.json')
          as Map<String, dynamic>;

      final replacement = <dynamic>[
        {
          'id': 'only',
          'type': 'reschedule',
          'description': '唯一一条',
          'createdAt': '2026-12-01T00:00:00',
          'data': {'week': 1},
        },
      ];

      final updated =
          CloudiskBackupRules.withTimetableRules(doc, replacement);

      expect(CloudiskBackupRules.readTimetableRules(updated), hasLength(1));

      // Siblings survive: this is the constraint that keeps user settings from
      // being wiped by a rules save.
      expect(updated['format'], doc['format']);
      expect(updated['exportedAt'], doc['exportedAt']);
      expect(
        (updated['settings'] as Map)['theme'],
        (doc['settings'] as Map)['theme'],
      );
      expect((updated['localData'] as Map)['lastTab'], 'timetable');

      // The input document itself is not mutated.
      expect(CloudiskBackupRules.readTimetableRules(doc), hasLength(3));
    });

    test('malformed entries throw on parse, so callers can drop them', () {
      final doc =
          _readJson('timetable-rules', 'rules-with-invalid-entries.json')
              as Map<String, dynamic>;
      final raw = CloudiskBackupRules.readTimetableRules(doc);
      expect(raw, hasLength(3));

      final parsed = <TimetableRule>[];
      for (final item in raw) {
        try {
          parsed.add(TimetableRule.fromJson(item as Map<String, dynamic>));
        } on Object {
          continue; // gateway counts the drop
        }
      }
      expect(parsed, hasLength(1));
      expect(parsed.single.id, 'ok-1');
    });

    test('an unsupported type is rejected at parse time', () {
      expect(
        () => TimetableRule.fromJson({
          'id': 'x',
          'type': 'notARealType',
          'description': 'never valid',
          'createdAt': '2026-12-01T00:00:00',
          'data': <String, dynamic>{},
        }),
        throwsFormatException,
      );
    });

    test('emptyDocument is a safe fallback with no cloud backup', () {
      final doc = CloudiskBackupRules.emptyDocument();
      expect(CloudiskBackupRules.readTimetableRules(doc), isEmpty);
      expect(doc['version'], CloudiskBackupFormat.version);
    });
  });

  group('campus-card / payment code', () {
    test('parses qr, paycode and the info line', () {
      final result = CampusCardParser.parsePaymentCodeHtml(
        _readText('campus-card', 'virtualcard.html'),
      );
      expect(result.qrBase64, isNotNull);
      expect(result.qrBase64, startsWith('iVBORw0KGgo'));
      expect(result.paycode, '516A9A03C507045708BC602DD1946590');
      expect(result.infoText, '测试学生：202400000001 余额：0.10元');
    });

    test('parseInfoText splits name / idserial / balance', () {
      final result = CampusCardParser.parsePaymentCodeHtml(
        _readText('campus-card', 'virtualcard.html'),
      );
      final info = CampusCardParser.parseInfoText(
        result.infoText!,
        openid: 'openid-under-test',
      );
      expect(info, isNotNull);
      expect(info!.name, '测试学生');
      expect(info.idserial, '202400000001');
      expect(info.balance, '0.10');
      expect(info.openid, 'openid-under-test');
    });

    test('a home page without username/idserial inputs scans to null', () {
      // `finserv-home.html` is a redirect landing page. Returning null (rather
      // than a half-filled CampusCardInfo) is what tells the gateway to fall
      // back to the payment-code page.
      final home = _readText('campus-card', 'finserv-home.html');
      expect(CampusCardParser.deepScanInfo(home), isNull);
      expect(
        CampusCardParser.isErrorOrExpiredHtml(home, requiredMarker: '我的余额'),
        isFalse,
      );
    });
  });

  // ------------------------------------------------------------------
  // 移动教务个人信息
  // ------------------------------------------------------------------
  group('student-profile / my.json', () {
    test('parseProfileData extracts only the 9 public fields and strips sensitive fields', () {
      final json = _readJson('student-profile', 'my.json') as Map<String, dynamic>;
      final profile = StudentProfileParser.parseProfileData(json['data']);

      expect(profile.studentId, '202400000001');
      expect(profile.name, '张三');
      expect(profile.gender, '男');
      expect(profile.dateBirth, '2006-01-01');
      expect(profile.className, '计算机科学与技术2401班');
      expect(profile.majorName, '计算机科学与技术');
      expect(profile.academy, '信息与智能科学技术学院');
      expect(profile.trainingLevel, '本科');
      expect(profile.inGrade, '2024');

      final serialized = profile.toJson();
      expect(
        serialized,
        equals(_readJson('student-profile', 'expected-student-profile.json')),
      );
      expect(serialized.keys.toSet(), {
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
    });
  });

  group('library / seat reservation', () {
    test('matched seat keeps its room path and time window', () {
      final raw = _readJson('library', 'seat-info.json') as Map<String, dynamic>;
      final reserve = (raw['data'] as Map)['matchReserve'] as Map;
      final seat = LibraryMatchedSeatModel.fromJson(
        reserve.cast<String, dynamic>(),
      );
      expect(seat.roomId, 14100);
      expect(seat.seatNum, '115');
      expect(seat.fullRoomName, '图书馆 · 3楼 · 社会科学图书阅览四区301');
      // `formattedTimeRange` renders in the machine's local zone, so assert the
      // duration (zone-independent) and the raw instants instead.
      expect(seat.endTime.difference(seat.startTime).inMinutes, 30);
      expect(
        seat.startTime.toUtc().toIso8601String(),
        DateTime.fromMillisecondsSinceEpoch(1791450000000, isUtc: true)
            .toIso8601String(),
      );
      expect(seat.duration, '0.5');
    });

    test('used seats come out empty when nobody else holds the room', () {
      final raw = _readJson('library', 'seat-info.json') as Map<String, dynamic>;
      expect(
        LibraryParser.parseUsedSeats(raw['data'] as Map<String, dynamic>),
        isEmpty,
      );
    });

    test('normalizeSeatNum strips leading zeros but keeps non-numeric ids', () {
      expect(LibraryParser.normalizeSeatNum('015'), '15');
      expect(LibraryParser.normalizeSeatNum('A-12'), 'A-12');
    });
  });

  group('library / opac search', () {
    late final String html = _readText('library', 'search-list.html');

    test('reports the server-side totals, not the page length', () {
      final doc = html_parser.parse(html);
      final total = LibraryBookParser.parseTotalCount(doc);
      expect(total, 1186);
      // 20 items per page, rounded up.
      expect(LibraryBookParser.parseTotalPages(doc, total), 60);
    });

    test('every result carries a detailParam and a title', () {
      final books = LibraryBookParser.parseBooksFromHtml(html);
      expect(books, hasLength(20));
      expect(books.first.detailParam, '{"marc_no":"zyk0161024"}');
      expect(books.first.title, contains('美语阅读一日一篇'));
      expect(books.every((b) => b.detailParam.isNotEmpty), isTrue);
      expect(books.every((b) => b.title.isNotEmpty), isTrue);
    });

    test('the free-text 「信息」 line supplies author / isbn / callNumber', () {
      final books = LibraryBookParser.parseBooksFromHtml(html);
      final first = books.first;
      expect(first.author, '何庆权编著');
      expect(first.callNumber, 'H319.4/839');
      expect(first.isbn, '7-88004-367-5');
      expect(first.publisher, contains('出版社'));
      expect(first.rawInfo, isNotEmpty);
    });
  });

  group('library / opac detail', () {
    late final LibraryBookDetail detail = LibraryBookParser
        .parseBookDetailFromHtml(_readText('library', 'book-detail.html'));

    test('catalog fields are split out of 题名/责任者 and ISBN号/定价', () {
      expect(detail.title, '东方红-18型背负式机动弥雾喷粉机的使用和修理');
      expect(detail.author, '青克金编著');
      expect(detail.callNumber, '65.574/2');
      expect(detail.publishInfo, '北京 农业出版社 1984.7');
      expect(detail.physicalDesc, '304页');
      // A placeholder ISBN ('7-') must not survive as a real one.
      expect(detail.isbn, isEmpty);
    });

    test('every holding row becomes a copy with its own barcode', () {
      expect(detail.holdings, hasLength(5));
      expect(detail.totalCount, 5);
      expect(detail.availableCount, 5);
      expect(detail.holdings.first.barcode, '00092928');
      expect(detail.holdings.first.status, '在库');
      expect(
        detail.holdings.first.location,
        '科图法样本图书、工具书阅览室',
      );
      expect(detail.holdings.map((h) => h.barcode).toSet(), hasLength(5));
    });
  });

  group('repair-orders', () {
    late final List<RepairOrder> orders = RepairParser.parseOrderList(
      (_readJson('repair-orders', 'order-list.json')
          as Map<String, dynamic>)['result'],
    );

    test('each row becomes an order with a normalized catalog name', () {
      expect(orders, hasLength(2));
      expect(orders.first.code, 'IN260908000041');
      // Raw catalog is 「业务系统故障」; the mapper normalizes by type id.
      expect(orders.first.catalog, '业务系统报修');
      expect(orders.first.catalogId, 'ffa62964-9539-11ec-a409-0f7763ad71f7');
      expect(orders.last.catalog, '校园网络报修');
    });

    test('epoch-millisecond timestamps are read as instants', () {
      final created = orders.first.createdAt;
      expect(created, isNotNull);
      expect(created!.toUtc().toIso8601String(), '2026-09-08T03:48:17.264Z');
      expect(orders.first.closedAt, isNotNull);
      expect(orders.first.closedAt!.isAfter(created), isTrue);
    });

    test('flow_status is split into a label and an id', () {
      expect(orders.first.status, '已完成');
      expect(orders.first.statusId, 'CLOSED');
      expect(orders.first.currentNode, '结束');
    });

    test('a payload without a data list yields no orders instead of throwing',
        () {
      expect(RepairParser.parseOrderList(<String, dynamic>{}), isEmpty);
      expect(RepairParser.parseOrderList(null), isEmpty);
    });
  });

  group('dormitory', () {
    late final String html = _readText('dormitory', 'dorm-page.html');

    test('a valid wyDorm page is recognized', () {
      expect(DormitoryParser.isBedHtmlValid(200, html), isTrue);
      expect(DormitoryParser.isBedHtmlValid(500, html), isFalse);
      expect(DormitoryParser.isBedHtmlValid(200, '<html>oops</html>'), isFalse);
    });

    test('commented-out createRow lines are ignored', () {
      // The fixture keeps a live `// view.createRow("ssl", ..., "未安排床位")`
      // line above the real one; picking it up would report an unassigned bed.
      final info = DormitoryParser.parseHtml(html);
      expect(info.isAssigned, isTrue);
      expect(info.building, '金岸1栋');
      expect(info.fields, hasLength(5));
      expect(info.fields.first.value, '金岸1栋');
    });

    test('bed / room / term are assembled from the row codes', () {
      final info = DormitoryParser.parseHtml(html);
      expect(info.room, '629');
      expect(info.bed, '4');
      expect(info.floor, '第6层');
      expect(info.unit, isNull); // empty `dy` collapses to null
      expect(info.academicYear, '2026');
      expect(info.termCode, '1');
      expect(info.termName, '秋季学期');
      expect(info.fullAddress, '金岸1栋 629室 4号床');
    });
  });

  group('exams', () {
    late final String html = _readText('exams', 'exam-list.html');

    test('an exam result page yields no list entries', () {
      // This capture is the 「交卷成功」 result page, not the task list. Yielding
      // nothing here is the signal that the list endpoint needs a refetch.
      expect(ExamParser.parseExamListHtml(html), isEmpty);
    });

    test('the detail panel still exposes the exam window', () {
      final detail = ExamParser.parseExamDetailHtml(html);
      expect(detail, isNotNull);
      expect(detail!.rawTimeStrs, ['2026-09-10 19:00', '2026-09-10 19:30']);
      expect(detail.allTimes, hasLength(2));
      expect(detail.endTime!.difference(detail.startTime).inMinutes, 30);
      expect(detail.studentName, '张三');
      expect(detail.studentId, '202440800000');
    });

    test('buildTaskExamUrl pins the host and forces ut=s', () {
      expect(
        ExamParser.buildTaskExamUrl('/exam-ans/mooc2/exam?examId=42#top'),
        'https://mooc1-api.chaoxing.com/exam-ans/mooc2/exam?examId=42&ut=s#top',
      );
    });
  });

  // ------------------------------------------------------------------
  // 校园生活：宿舍热水
  // ------------------------------------------------------------------
  group('hot-water', () {
    test('open-valve-ok.json matches expected-valve-ok.json and schema', () {
      final parsed = HotWaterParser.parseOpenValveResponse(
        _readJson('hot-water', 'open-valve-ok.json'),
      );
      final encoded = parsed.toJson();
      expect(encoded, _readJson('hot-water', 'expected-valve-ok.json'));
      validateAgainstSchema(
        encoded,
        _readJson('hot-water', 'schema-valve-ok.json') as Map<String, dynamic>,
      );
    });

    test('open-valve-busy.json maps cmdrecno 9 to HotWaterValveError.busy', () {
      expect(
        () => HotWaterParser.parseOpenValveResponse(
          _readJson('hot-water', 'open-valve-busy.json'),
        ),
        throwsA(
          isA<HotWaterValveException>()
              .having((e) => e.type, 'type', HotWaterValveError.busy)
              .having((e) => e.cmdrecno, 'cmdrecno', '9'),
        ),
      );
    });

    test('open-valve-offline.json maps cmdrecno -1 to HotWaterValveError.offline',
        () {
      expect(
        () => HotWaterParser.parseOpenValveResponse(
          _readJson('hot-water', 'open-valve-offline.json'),
        ),
        throwsA(
          isA<HotWaterValveException>()
              .having((e) => e.type, 'type', HotWaterValveError.offline)
              .having((e) => e.cmdrecno, 'cmdrecno', '-1'),
        ),
      );
    });

    test('records.json matches expected-records.json and schema', () {
      final parsed = HotWaterParser.parseRecordsResponse(
        _readJson('hot-water', 'records.json'),
      );
      final encoded = parsed.map((r) => r.toJson()).toList();
      expect(encoded, _readJson('hot-water', 'expected-records.json'));
      validateAgainstSchema(
        encoded,
        _readJson('hot-water', 'schema-records.json') as Map<String, dynamic>,
      );
    });
  });
}
