/// Emits `expected-*.json` samples from the real parsers.
///
/// Run with `dart test test/emit_expected_test.dart --run-skipped` after changing
/// a parser or a fixture, then re-run `scripts/derive_schema.py`. The golden test
/// is what guards the contract; this file only exists to keep the samples from
/// drifting away from what the parsers actually produce.
library;

import 'dart:convert';
import 'dart:io';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:test/test.dart';

final Directory _root = Directory('test/fixtures');

String _text(String g, String n) => File('${_root.path}/$g/$n').readAsStringSync();
List<int> _bytes(String g, String n) => File('${_root.path}/$g/$n').readAsBytesSync();
dynamic _json(String g, String n) => jsonDecode(_text(g, n));

void _write(String group, String name, Object payload) {
  final file = File('${_root.path}/$group/$name');
  file.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(payload)}\n',
  );
  // ignore: avoid_print
  print('emitted ${file.path}');
}

void main() {
  test('emit expected samples', () {
    // ---- timetable: mobile JSON ----
    final week = _json('timetable', 'week-json.json') as Map<String, dynamic>;
    _write('timetable', 'expected-week.json', {
      // Force UTC so the sample is a canonical RFC 3339 instant regardless
      // of the machine's local zone.
      'firstWeekMonday': YdjwxtJsonParser.extractFirstWeekMonday(week)
          ?.toUtc()
          .toIso8601String(),
      'courses': YdjwxtJsonParser.parseWeekJson(week).map((c) => c.toJson()).toList(),
    });

    // ---- timetable: legacy HTML ----
    final htmlCourses = TimetableHtmlParser.parseTimetable(
      _text('timetable', 'legacy-timetable.html'),
    );
    _write(
      'timetable',
      'expected-html-courses.json',
      htmlCourses.map((c) => c.toJson()).toList(),
    );

    // ---- scores ----
    final semJson = _json('scores', 'semester-list.json') as Map<String, dynamic>;
    _write(
      'scores',
      'expected-semesters.json',
      ScoreParser.parseSemesterList(semJson['data'] as List<dynamic>)
          .map((s) => {'id': s.id, 'name': s.name, 'isActive': s.isActive})
          .toList(),
    );

    final gpa = _json('scores', 'term-gpa.json') as Map<String, dynamic>;
    _write(
      'scores',
      'expected-scores.json',
      ScoreParser.parseScoreList(gpa['data'] as List<dynamic>)
          .map((s) => {
                'courseName': s.courseName,
                'score': s.score,
                'credit': s.credit,
                'examType': s.examType,
                'curriculumAttributes': s.curriculumAttributes,
                'courseNature': s.courseNature,
                'courseCode': s.courseCode,
                'id': s.id,
              })
          .toList(),
    );

    // ---- classrooms ----
    final rooms = ClassroomParser.parseClassroomsJson(
      _json('classrooms', 'refresh-json.json') as Map<String, dynamic>,
    );
    _write('classrooms', 'expected-rooms.json', rooms.map((r) => r.toJson()).toList());

    // ---- student profile ----
    final profileJson =
        _json('student-profile', 'my.json') as Map<String, dynamic>;
    _write(
      'student-profile',
      'expected-student-profile.json',
      StudentProfileParser.parseProfileData(profileJson['data']).toJson(),
    );

    // ---- sunshine ----
    final lettersText =
        SunshineParser.decodeGbkBytes(_bytes('sunshine', 'letters-gbk.json'));
    final lettersRows =
        (jsonDecode(lettersText) as Map<String, dynamic>)['rows'] as List<dynamic>;
    _write(
      'sunshine',
      'expected-letters.json',
      lettersRows
          .whereType<Map>()
          .map((r) => SunshineLetter.fromJson(r.cast<String, dynamic>()).toJson())
          .toList(),
    );

    final detailText =
        SunshineParser.decodeGbkBytes(_bytes('sunshine', 'ticket-detail-gbk.json'));
    final detailRow =
        ((jsonDecode(detailText) as Map<String, dynamic>)['rows'] as List<dynamic>)
            .first as Map<String, dynamic>;
    _write(
      'sunshine',
      'expected-ticket-detail.json',
      SunshineTicketDetail.fromJson(detailRow).toJson(),
    );

    // ---- xgxt leave ----
    final leaveJson =
        _json('xgxt-leave', 'apply-stu-list.json') as Map<String, dynamic>;
    _write(
      'xgxt-leave',
      'expected-records.json',
      (leaveJson['aaData'] as List<dynamic>)
          .whereType<Map>()
          .map((r) => LeaveRecord.fromJson(r.cast<String, dynamic>()))
          .map((r) => {
                'id': r.id,
                'typeName': r.typeName,
                'startTime': r.startTime,
                'endTime': r.endTime,
                'days': r.days,
                'hours': r.hours,
                'reason': r.reason,
                'auditStatus': r.auditStatus,
                'auditStatusName': r.auditStatusName,
                'auditResultName': r.auditResultName,
                'hasFile': r.hasFile,
                'statusLabel': r.statusLabel,
                'canDelete': r.canDelete,
              })
          .toList(),
    );

    // ---- cloudisk listings / documents ----
    List<Map<String, dynamic>> listing(String name) {
      final json = _json('cloudisk-backup', name) as Map<String, dynamic>;
      return (json['list'] as List<dynamic>)
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    }

    _write('cloudisk-backup', 'expected-listing.json', {
      'entries': listing('listing-both-tracks.json'),
      'arbitration': CloudiskBackupRules.decide(
        CloudiskBackupRules.pickLatest(
          listing('listing-both-tracks.json')
              .map(CloudiskEntry.fromRaw)
              .toList(),
          CloudiskBackupTrack.modern,
        ),
        CloudiskBackupRules.pickLatest(
          listing('listing-both-tracks.json')
              .map(CloudiskEntry.fromRaw)
              .toList(),
          CloudiskBackupTrack.legacy,
        ),
      )?.toJson(),
      'counts': () {
        final c = CloudiskBackupRules.countByTrack(
          listing('listing-both-tracks.json').map(CloudiskEntry.fromRaw).toList(),
        );
        return {'modern': c.modern, 'legacy': c.legacy};
      }(),
    });

    _write(
      'cloudisk-backup',
      'expected-document.json',
      _json('cloudisk-backup', 'modern-document.json') as Object,
    );

    // ---- timetable rules ----
    final rulesDoc =
        _json('timetable-rules', 'rules-document.json') as Map<String, dynamic>;
    _write('timetable-rules', 'expected-rules.json', {
      'rules': CloudiskBackupRules.readTimetableRules(rulesDoc),
    });

    // ---- campus card ----
    // `finserv-home.html` is a redirect landing page and carries no
    // `id="username"` / `id="idserial"` inputs, so `deepScanInfo` is expected to
    // return null there. That null is part of the contract and is asserted.
    final cardHtml = _text('campus-card', 'virtualcard.html');
    final cardCode = CampusCardParser.parsePaymentCodeHtml(cardHtml);
    final cardInfo = cardCode.infoText == null
        ? null
        : CampusCardParser.parseInfoText(cardCode.infoText!);
    _write('campus-card', 'expected-payment-code.json', {
      'qrBase64': cardCode.qrBase64,
      'paycode': cardCode.paycode,
      'infoText': cardCode.infoText,
      'info': cardInfo?.toJson(),
    });

    final homeHtml = _text('campus-card', 'finserv-home.html');
    _write('campus-card', 'expected-home-scan.json', {
      'deepScanInfo': CampusCardParser.deepScanInfo(homeHtml)?.toJson(),
      'isErrorOrExpiredHtml': CampusCardParser.isErrorOrExpiredHtml(
        homeHtml,
        requiredMarker: '我的余额',
      ),
    });

    // ---- library: seat reservation ----
    final seatInfo = _json('library', 'seat-info.json') as Map<String, dynamic>;
    final seatMatch = (seatInfo['data'] as Map)['matchReserve'] as Map;
    _write('library', 'expected-seat-match.json', {
      'matchedSeat': LibraryMatchedSeatModel.fromJson(
        seatMatch.cast<String, dynamic>(),
      ).toJson(),
      'usedSeats': LibraryParser.parseUsedSeats(
        seatInfo['data'] as Map<String, dynamic>,
      ).toList(),
    });

    // ---- library: opac search ----
    final searchDoc = html_parser.parse(_text('library', 'search-list.html'));
    final books = LibraryBookParser.parseBooksFromDocument(searchDoc);
    final totalCount = LibraryBookParser.parseTotalCount(searchDoc);
    _write('library', 'expected-book-search.json', {
      'totalCount': totalCount,
      'totalPages': LibraryBookParser.parseTotalPages(searchDoc, totalCount),
      'books': books
          .map((b) => {
                'detailParam': b.detailParam,
                'mainKey': b.mainKey,
                'title': b.title,
                'author': b.author,
                'callNumber': b.callNumber,
                'isbn': b.isbn,
                'publisher': b.publisher,
                'publishYear': b.publishYear,
                'rawInfo': b.rawInfo,
              })
          .toList(),
    });

    // ---- library: opac detail ----
    final detail = LibraryBookParser.parseBookDetailFromHtml(
      _text('library', 'book-detail.html'),
    );
    _write('library', 'expected-book-detail.json', {
      'title': detail.title,
      'author': detail.author,
      'callNumber': detail.callNumber,
      'subject': detail.subject,
      'isbn': detail.isbn,
      'price': detail.price,
      'publishInfo': detail.publishInfo,
      'physicalDesc': detail.physicalDesc,
      'series': detail.series,
      'summary': detail.summary,
      'additionalInfo': detail.additionalInfo,
      'catalogItems': detail.catalogItems
          .map((e) => {'key': e.key, 'value': e.value})
          .toList(),
      'holdings': detail.holdings
          .map((h) => {
                'barcode': h.barcode,
                'volume': h.volume,
                'accessionNo': h.accessionNo,
                'copyType': h.copyType,
                'status': h.status,
                'price': h.price,
                'holdingUnit': h.holdingUnit,
                'location': h.location,
                'notes': h.notes,
              })
          .toList(),
      'availableCount': detail.availableCount,
      'totalCount': detail.totalCount,
    });

    // ---- repair orders ----
    final repairJson =
        _json('repair-orders', 'order-list.json') as Map<String, dynamic>;
    final orders = RepairParser.parseOrderList(repairJson['result']);
    _write('repair-orders', 'expected-order-list.json', {
      'orders': orders
          .map((o) => {
                'id': o.id,
                'code': o.code,
                'title': o.title,
                'description': o.description,
                'catalog': o.catalog,
                'catalogId': o.catalogId,
                'status': o.status,
                'statusId': o.statusId,
                'createdAt': o.createdAt?.toUtc().toIso8601String(),
                'closedAt': o.closedAt?.toUtc().toIso8601String(),
                'department': o.department,
                'applicant': o.applicant,
                'applicantDepartment': o.applicantDepartment,
                'phone': o.phone,
                'handler': o.handler,
                'handlerDepartment': o.handlerDepartment,
                'handleResult': o.handleResult,
                'userResponse': o.userResponse,
                'score': o.score,
                'supplement': o.supplement,
                'priority': o.priority,
                'currentNode': o.currentNode,
              })
          .toList(),
    });

    // ---- dormitory ----
    final dormHtml = _text('dormitory', 'dorm-page.html');
    _write('dormitory', 'expected-dormitory.json', {
      'isBedHtmlValid': DormitoryParser.isBedHtmlValid(200, dormHtml),
      'info': DormitoryParser.parseHtml(dormHtml).toJson(),
    });

    // ---- exams ----
    // `exam-list.html` is actually a Chaoxing *exam result* page (交卷成功), so
    // the list parser is expected to yield nothing while the detail parser must
    // still recover the time window. Keeping this sample locks both behaviours.
    final examHtml = _text('exams', 'exam-list.html');
    final examDetail = ExamParser.parseExamDetailHtml(examHtml);
    _write('exams', 'expected-exam-detail.json', {
      'listItems': ExamParser.parseExamListHtml(examHtml),
      'detail': examDetail == null
          ? null
          : {
              'startTime': examDetail.startTime.toUtc().toIso8601String(),
              'endTime': examDetail.endTime?.toUtc().toIso8601String(),
              'allTimes': examDetail.allTimes
                  .map((t) => t.toUtc().toIso8601String())
                  .toList(),
              'rawTimeStrs': examDetail.rawTimeStrs,
              'studentName': examDetail.studentName,
              'studentId': examDetail.studentId,
            },
    });

    // ---- hot-water ----
    final valveOk = HotWaterParser.parseOpenValveResponse(
      _json('hot-water', 'open-valve-ok.json'),
    );
    _write('hot-water', 'expected-valve-ok.json', valveOk.toJson());

    final waterRecords = HotWaterParser.parseRecordsResponse(
      _json('hot-water', 'records.json'),
    );
    _write(
      'hot-water',
      'expected-records.json',
      waterRecords.map((r) => r.toJson()).toList(),
    );
  });
}
