import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import '../models/jwxt_models.dart';

/// Pure-Dart parser for HUNAU Qiangzhi JWXT (`/jsxsd/*`) HTML and Ajax responses.
class JwxtHtmlParser {
  JwxtHtmlParser._();

  static final RegExp _dividerPattern = RegExp(r'-{5,}');

  /// Parses personal semester theoretical timetable (`/jsxsd/xskb/xskb_list.do`).
  static List<JwxtTimetableCellEntry> parsePersonalTimetable(String html) {
    final doc = html_parser.parse(html);
    final table = doc.querySelector('table#timetable');
    if (table == null) return const [];

    final rows = table.querySelectorAll('tr');
    if (rows.length < 2) return const [];

    final entries = <JwxtTimetableCellEntry>[];
    for (var r = 1; r < rows.length; r++) {
      final cells = rows[r].querySelectorAll('th, td');
      if (cells.length < 2) continue;
      final sectionLabel = _cleanText(cells[0].text);
      if (sectionLabel.isEmpty || sectionLabel.contains('备注')) continue;

      for (var day = 1; day <= 7 && day < cells.length; day++) {
        final contentDiv =
            cells[day].querySelector('div.kbcontent') ?? cells[day];
        final blocks = _splitBlocks(contentDiv.innerHtml);
        for (final blockHtml in blocks) {
          final blockDoc = html_parser.parseFragment(blockHtml);
          final lines = _extractLines(blockDoc);
          if (lines.isEmpty) continue;

          final fonts = blockDoc.querySelectorAll('font');
          var teacher = '';
          var weeksText = '';
          var classroom = '';
          for (final font in fonts) {
            final title = (font.attributes['title'] ?? '').trim();
            final text = _cleanText(font.text);
            if (text.isEmpty) continue;
            if (title.contains('教师')) {
              teacher = text;
            } else if (title.contains('周次')) {
              weeksText = text;
            } else if (title.contains('教室') || title.contains('地点')) {
              classroom = text;
            } else if (classroom.isEmpty) {
              classroom = text;
            }
          }

          entries.add(
            JwxtTimetableCellEntry(
              rowLabel: sectionLabel,
              dayOfWeek: day,
              sectionSlot: sectionLabel,
              courseName: lines.first,
              teacher: teacher,
              weeksText: weeksText,
              classroom: classroom,
              rawText: lines.join('\n'),
            ),
          );
        }
      }
    }

    // Parse "无课表课程" table (#dataTables) with dayOfWeek = 0.
    // Note: column 0 ("序号") is a <th>, followed by 8 <td> cells.
    final unscheduledTable = doc.querySelector('table#dataTables');
    if (unscheduledTable != null) {
      for (final row in unscheduledTable.querySelectorAll('tr')) {
        if (row.querySelectorAll('td').isEmpty) continue;
        final cols = row.querySelectorAll('th, td');
        if (cols.length < 9) continue;
        final courseName = _cleanText(cols[3].text);
        if (courseName.isEmpty) continue;
        final nature = _cleanText(cols[7].text);
        final attr = _cleanText(cols[8].text);
        final tagParts = [
          if (nature.isNotEmpty) nature,
          if (attr.isNotEmpty && attr != nature) attr,
        ];
        entries.add(
          JwxtTimetableCellEntry(
            rowLabel: '无课表课程',
            dayOfWeek: 0,
            sectionSlot: '无课表',
            courseCode: _cleanText(cols[2].text),
            courseName: courseName,
            teacher: _cleanText(cols[4].text),
            classesText: _cleanText(cols[1].text),
            weeksText: tagParts.join(' · '),
            rawText: cols.map((c) => _cleanText(c.text)).join(' | '),
          ),
        );
      }
    }

    return entries;
  }

  /// Parses matrix timetables (`kbxx_xzb_ifr`, `kbxx_teacher_ifr`,
  /// `kbxx_classroom_ifr`, `kbxx_kc_ifr`).
  static List<JwxtTimetableCellEntry> parseMatrixTimetable(String html) {
    final doc = html_parser.parse(html);
    final table = doc.querySelector('table#timetable');
    if (table == null) return const [];

    final rows = table.querySelectorAll('tr');
    if (rows.length < 3) return const [];

    final sectionCells = rows[1].querySelectorAll('th, td');
    if (sectionCells.length < 8) return const [];

    // Column 0 is row label; trailing column may be "备注".
    final totalSlotCols = _countSlotColumns(sectionCells);
    if (totalSlotCols <= 0) return const [];
    final sectionsPerDay = (totalSlotCols / 7).floor().clamp(1, 20);

    final sectionSlots = <String>[
      for (var i = 1; i <= totalSlotCols; i++) _cleanText(sectionCells[i].text),
    ];

    final entries = <JwxtTimetableCellEntry>[];
    for (var r = 2; r < rows.length; r++) {
      final cells = rows[r].querySelectorAll('th, td');
      if (cells.length < 2) continue;
      final rowLabel = _cleanText(cells[0].text);
      if (rowLabel.isEmpty) continue;

      final limit = cells.length - 1 < totalSlotCols
          ? cells.length - 1
          : totalSlotCols;
      for (var idx = 0; idx < limit; idx++) {
        final cell = cells[idx + 1];
        final content = cell.querySelector('div.kbcontent1') ?? cell;
        final rawText = _cleanText(content.text);
        if (rawText.isEmpty) continue;

        final dayOfWeek = (idx ~/ sectionsPerDay) + 1;
        final sectionSlot = sectionSlots[idx];

        final blocks = _splitBlocks(content.innerHtml);
        for (final blockHtml in blocks) {
          final lines = _extractLines(html_parser.parseFragment(blockHtml));
          if (lines.isEmpty) continue;

          final parsed = _parseMatrixLines(lines);
          entries.add(
            JwxtTimetableCellEntry(
              rowLabel: rowLabel,
              dayOfWeek: dayOfWeek.clamp(1, 7),
              sectionSlot: sectionSlot,
              courseCode: parsed.courseCode,
              courseName: parsed.courseName,
              classesText: parsed.classesText,
              teacher: parsed.teacher,
              weeksText: parsed.weeksText,
              classroom: parsed.classroom,
              rawText: lines.join('\n'),
            ),
          );
        }
      }
    }

    // Parse "无课表课程" table (#dataTables) with dayOfWeek = 0.
    // Note: column 0 ("序号") is a <th>, followed by 8 <td> cells.
    final unscheduledTable = doc.querySelector('table#dataTables');
    if (unscheduledTable != null) {
      for (final row in unscheduledTable.querySelectorAll('tr')) {
        if (row.querySelectorAll('td').isEmpty) continue;
        final cols = row.querySelectorAll('th, td');
        if (cols.length < 9) continue;
        final courseName = _cleanText(cols[3].text);
        if (courseName.isEmpty) continue;
        final nature = _cleanText(cols[7].text);
        final attr = _cleanText(cols[8].text);
        final tagParts = [
          if (nature.isNotEmpty) nature,
          if (attr.isNotEmpty && attr != nature) attr,
        ];
        entries.add(
          JwxtTimetableCellEntry(
            rowLabel: '无课表课程',
            dayOfWeek: 0,
            sectionSlot: '无课表',
            courseCode: _cleanText(cols[2].text),
            courseName: courseName,
            teacher: _cleanText(cols[4].text),
            classesText: _cleanText(cols[1].text),
            weeksText: tagParts.join(' · '),
            rawText: cols.map((c) => _cleanText(c.text)).join(' | '),
          ),
        );
      }
    }

    return entries;
  }

  /// Parses schedule adjustment rows (`/jsxsd/xskb/loadTtkMxList`).
  static List<JwxtScheduleAdjustment> parseScheduleAdjustments(String html) {
    final doc = html_parser.parse(html);
    final table = doc.querySelector('table.layui-table') ?? doc.querySelector('table');
    if (table == null) return const [];

    final rows = table.querySelectorAll('tr');
    if (rows.length < 2) return const [];

    final results = <JwxtScheduleAdjustment>[];
    for (var i = 1; i < rows.length; i++) {
      final cols = rows[i].querySelectorAll('td, th');
      if (cols.length < 16) continue;
      final courseName = _cleanText(cols[2].text);
      if (courseName.isEmpty) continue;

      results.add(
        JwxtScheduleAdjustment(
          courseCode: _cleanText(cols[1].text),
          courseName: courseName,
          teacher: _cleanText(cols[3].text),
          classes: _cleanText(cols[4].text),
          department: _cleanText(cols[5].text),
          adjustmentType: _cleanText(cols[6].text),
          originalWeeks: _cleanText(cols[7].text),
          originalTime: _cleanText(cols[8].text),
          originalLocation: _cleanText(cols[9].text),
          adjustedWeeks: _cleanText(cols[10].text),
          newWeeks: _cleanText(cols[11].text),
          newTime: _cleanText(cols[12].text),
          newLocation: _cleanText(cols[13].text),
          method: _cleanText(cols[14].text),
          status: _cleanText(cols[15].text),
        ),
      );
    }
    return results;
  }

  /// Parses training plan execution rows (`/jsxsd/pyfa/pyfa_query`).
  static List<JwxtTrainingPlanCourse> parseTrainingPlanExecution(String html) {
    final doc = html_parser.parse(html);
    final table =
        doc.querySelector('table#dataList') ?? doc.querySelector('table.layui-table');
    if (table == null) return const [];

    final rows = table.querySelectorAll('tr');
    if (rows.length < 2) return const [];

    final results = <JwxtTrainingPlanCourse>[];
    for (var i = 1; i < rows.length; i++) {
      final cols = rows[i].querySelectorAll('td, th');
      if (cols.length < 12) continue;
      final courseName = _cleanText(cols[3].text);
      if (courseName.isEmpty) continue;

      results.add(
        JwxtTrainingPlanCourse(
          semester: _cleanText(cols[1].text),
          courseCode: _cleanText(cols[2].text),
          courseName: courseName,
          department: _cleanText(cols[4].text),
          credits: _cleanText(cols[5].text),
          totalHours: _cleanText(cols[6].text),
          assessmentMethod: _cleanText(cols[7].text),
          courseNature: _cleanText(cols[8].text),
          courseAttribute: _cleanText(cols[9].text),
          isExam: _cleanText(cols[10].text),
          examScore: _cleanText(cols[11].text),
        ),
      );
    }
    return results;
  }

  /// Parses training program overview (`/jsxsd/pyfa/topyfamx`).
  static JwxtTrainingProgram parseTrainingProgram(String html) {
    final doc = html_parser.parse(html);
    final sections = <String>[];
    final objectives = <String>[];
    final dataTable = doc.querySelector('table#dataList');
    if (dataTable != null) {
      for (final row in dataTable.querySelectorAll('tr')) {
        if (row.querySelector('table#mxh') != null ||
            row.parent?.parent?.attributes['id'] == 'mxh') {
          continue;
        }
        final text = _cleanText(row.text);
        if (text.isNotEmpty) {
          sections.add(text);
          if (!text.contains('课程设置总表')) {
            objectives.add(text);
          }
        }
      }
    }

    final curriculumRows = <List<String>>[];
    final groups = <JwxtTrainingProgramGroup>[];
    final mxhTable = doc.querySelector('table#mxh');
    if (mxhTable != null) {
      var currentTitle = '';
      var currentCourses = <JwxtTrainingProgramCourse>[];
      var summaryCredits = '';
      var summaryHours = '';

      void flushGroup() {
        if (currentTitle.isEmpty && currentCourses.isEmpty) return;
        groups.add(
          JwxtTrainingProgramGroup(
            title: currentTitle.isEmpty ? '课程设置' : currentTitle,
            courses: List<JwxtTrainingProgramCourse>.unmodifiable(currentCourses),
            summaryCredits: summaryCredits,
            summaryTotalHours: summaryHours,
          ),
        );
        currentTitle = '';
        currentCourses = <JwxtTrainingProgramCourse>[];
        summaryCredits = '';
        summaryHours = '';
      }

      for (final row in mxhTable.querySelectorAll('tr')) {
        final rawCells = row
            .querySelectorAll('th, td')
            .map((c) => _cleanText(c.text))
            .toList(growable: false);
        final nonEmpty =
            rawCells.where((t) => t.isNotEmpty).toList(growable: false);
        if (nonEmpty.isNotEmpty) {
          curriculumRows.add(nonEmpty);
        }
        if (rawCells.isEmpty) continue;

        final first = rawCells.first;
        if (first == '课程体系' || first == '讲课学时' || rawCells.length < 8) {
          continue;
        }
        if (first == '小计' || first == '合计') {
          summaryCredits = rawCells.length > 1 ? rawCells[1] : '';
          summaryHours = rawCells.length > 6 ? rawCells[6] : '';
          if (first == '小计') {
            flushGroup();
          }
          continue;
        }

        if (rawCells.length >= 13) {
          if (currentCourses.isNotEmpty) {
            flushGroup();
          }
          currentTitle = first;
          currentCourses.add(_parseProgramCourse(rawCells, offset: 1));
        } else if (rawCells.length == 12) {
          currentCourses.add(_parseProgramCourse(rawCells, offset: 0));
        }
      }
      flushGroup();
    }

    return JwxtTrainingProgram(
      sections: sections,
      curriculumRows: curriculumRows,
      objectives: objectives,
      groups: groups,
    );
  }

  static JwxtTrainingProgramCourse _parseProgramCourse(
    List<String> cells, {
    required int offset,
  }) {
    String at(int i) => (offset + i) < cells.length ? cells[offset + i] : '';
    return JwxtTrainingProgramCourse(
      courseCode: at(0),
      courseName: at(1),
      completionStatus: at(2),
      courseNature: at(3),
      courseAttribute: at(4),
      credits: at(5),
      lectureHours: at(6),
      practiceHours: at(7),
      onlineHours: at(8),
      labHours: at(9),
      totalHours: at(10),
      semester: at(11),
    );
  }

  /// Parses `[{"dmmc": "...", "dm": "..."}]` Ajax option arrays.
  static List<JwxtOption> parseAjaxOptions(String jsonBody) {
    final decoded = jsonDecode(jsonBody);
    if (decoded is! List) return const [];
    final options = <JwxtOption>[];
    for (final item in decoded) {
      if (item is Map) {
        final value = '${item['dm'] ?? ''}'.trim();
        final label = '${item['dmmc'] ?? ''}'.trim();
        if (value.isNotEmpty || label.isNotEmpty) {
          options.add(JwxtOption(value: value, label: label));
        }
      }
    }
    return options;
  }

  /// Parses `{"mtdjs": 12, "success": true}` from `/jsxsd/kbxx/initJc`.
  static int parseSectionCount(String jsonBody) {
    final decoded = jsonDecode(jsonBody);
    if (decoded is Map && decoded['mtdjs'] is int) {
      return decoded['mtdjs'] as int;
    }
    return 0;
  }

  /// Parses dropdown options from `/jsxsd/kscj/cjcx_query` and optionally
  /// extracts the default semester from `/jsxsd/kscj/cjcx_frm`.
  static JwxtGradeQueryOptions parseGradeQueryOptions(
    String queryHtml, {
    String? frameHtml,
  }) {
    final doc = html_parser.parse(queryHtml);
    final semesters = _readSelect(doc, const ['kksj']);
    final courseNatures = _readSelect(doc, const ['kcxz']);
    final displayModes = _readSelect(doc, const ['xsfs']);

    var defaultSemester = '';
    if (frameHtml != null && frameHtml.isNotEmpty) {
      final frameDoc = html_parser.parse(frameHtml);
      for (final frame in frameDoc.querySelectorAll('frame, iframe')) {
        final src = frame.attributes['src'] ?? '';
        if (!src.contains('cjcx_list')) continue;
        final match = RegExp(r'[?&]kksj=([^&#\s]+)').firstMatch(src);
        if (match != null) {
          defaultSemester = Uri.decodeQueryComponent(match.group(1)!).trim();
          break;
        }
      }
    }
    if (defaultSemester.isEmpty &&
        semesters.selectedValue.isNotEmpty) {
      defaultSemester = semesters.selectedValue;
    }

    return JwxtGradeQueryOptions(
      semesters: semesters.options,
      defaultSemester: defaultSemester,
      courseNatures: courseNatures.options,
      displayModes: displayModes.options,
    );
  }

  /// Parses personal course grades from `/jsxsd/kscj/cjcx_list`.
  static JwxtGradeResult parseGrades(String html) {
    final doc = html_parser.parse(html);
    final table = doc.querySelector('table#dataList') ??
        doc.querySelector('table.layui-table');

    final bodyText = _cleanText(doc.body?.text ?? '');
    var conditionText = '';
    final condMatch = RegExp(r'查询条件[：:]\s*(\S+)').firstMatch(bodyText);
    if (condMatch != null) {
      conditionText = condMatch.group(1)!.trim();
    }

    JwxtGradeSummary? summary;
    final countMatch = RegExp(r'所修门数[：:]\s*([^\s]+)').firstMatch(bodyText);
    final creditMatch = RegExp(r'所修总学分[：:]\s*([^\s]+)').firstMatch(bodyText);
    final gpaMatch = RegExp(r'平均学分绩点[：:]\s*([^\s]+)').firstMatch(bodyText);
    final avgMatch = RegExp(r'平均成绩[：:]\s*([^\s]+)').firstMatch(bodyText);
    if (countMatch != null ||
        creditMatch != null ||
        gpaMatch != null ||
        avgMatch != null) {
      summary = JwxtGradeSummary(
        courseCount: countMatch?.group(1) ?? '',
        totalCredits: creditMatch?.group(1) ?? '',
        averageGpa: gpaMatch?.group(1) ?? '',
        averageScore: avgMatch?.group(1) ?? '',
      );
    }

    if (table == null) {
      return JwxtGradeResult(
        conditionText: conditionText,
        summary: summary,
      );
    }

    final rows = table.querySelectorAll('tr');
    if (rows.length < 2) {
      return JwxtGradeResult(
        conditionText: conditionText,
        summary: summary,
      );
    }

    final items = <JwxtGradeItem>[];
    for (var i = 1; i < rows.length; i++) {
      final cols = rows[i].querySelectorAll('td, th');
      if (cols.length < 16) continue;
      final courseName = _cleanText(cols[3].text);
      if (courseName.isEmpty) continue;

      items.add(
        JwxtGradeItem(
          index: _cleanText(cols[0].text),
          semester: _cleanText(cols[1].text),
          courseCode: _cleanText(cols[2].text),
          courseName: courseName,
          score: _cleanText(cols[4].text),
          dailyScore: _cleanText(cols[5].text),
          finalScore: _cleanText(cols[6].text),
          scoreFlag: _cleanText(cols[7].text),
          credits: _cleanText(cols[8].text),
          totalHours: _cleanText(cols[9].text),
          gpa: _cleanText(cols[10].text),
          makeupSemester: _cleanText(cols[11].text),
          assessmentMethod: _cleanText(cols[12].text),
          examNature: _cleanText(cols[13].text),
          courseAttribute: _cleanText(cols[14].text),
          courseNature: _cleanText(cols[15].text),
        ),
      );
    }

    return JwxtGradeResult(
      conditionText: conditionText,
      summary: summary,
      items: items,
    );
  }

  /// Parses `<select>` dropdown options from JWXT query HTML pages.
  static JwxtQueryOptions parseQueryOptions(String html) {
    final doc = html_parser.parse(html);
    final semesterRes = _readSelect(
      doc,
      const ['xnxqh', 'xnxq01id', 'xnxqid'],
    );
    return JwxtQueryOptions(
      semesters: semesterRes.options,
      defaultSemester: semesterRes.selectedValue,
      sectionModes: _readSelect(doc, const ['kbjcmsid']).options,
      departments: _readSelect(doc, const ['skyx']).options,
      grades: _readSelect(doc, const ['sknj']).options,
      teacherTitles: _readSelect(doc, const ['jszc']).options,
      campuses: _readSelect(doc, const ['xqid']).options,
      offeringDepartments: _readSelect(doc, const ['kkyx']).options,
      courseAttributes: _readSelect(doc, const ['zzdKcSX']).options,
      weeks: _readSelect(doc, const ['zc1', 'zc']).options,
      weekdays: _readSelect(doc, const ['skxq1']).options,
    );
  }

  static ({List<JwxtOption> options, String selectedValue}) _readSelect(
    Document doc,
    List<String> idsOrNames,
  ) {
    Element? select;
    for (final key in idsOrNames) {
      select = doc.querySelector('select#$key') ??
          doc.querySelector('select[name="$key"]');
      if (select != null) break;
    }
    if (select == null) {
      return (options: const <JwxtOption>[], selectedValue: '');
    }

    final options = <JwxtOption>[];
    var selectedValue = '';
    for (final opt in select.querySelectorAll('option')) {
      final value = (opt.attributes['value'] ?? '').trim();
      final label = _cleanText(opt.text);
      if (opt.attributes.containsKey('selected') && value.isNotEmpty) {
        selectedValue = value;
      }
      options.add(JwxtOption(value: value, label: label));
    }
    if (selectedValue.isEmpty && options.isNotEmpty) {
      for (final opt in options) {
        if (opt.value.isNotEmpty) {
          selectedValue = opt.value;
          break;
        }
      }
    }
    return (options: options, selectedValue: selectedValue);
  }

  static int _countSlotColumns(List<Element> sectionCells) {
    var count = 0;
    for (var i = 1; i < sectionCells.length; i++) {
      final text = _cleanText(sectionCells[i].text);
      if (text == '备注') break;
      count++;
    }
    return count;
  }

  static List<String> _splitBlocks(String innerHtml) {
    if (innerHtml.trim().isEmpty) return const [];
    return innerHtml
        .split(_dividerPattern)
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
  }

  static List<String> _extractLines(DocumentFragment fragment) {
    final withNewlines = fragment.outerHtml.replaceAll(
      RegExp(r'<br\s*/?>', caseSensitive: false),
      '\n',
    );
    final text = html_parser.parseFragment(withNewlines).text ?? '';
    return text
        .split('\n')
        .map(_cleanText)
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
  }

  static ({
    String courseCode,
    String courseName,
    String classesText,
    String teacher,
    String weeksText,
    String classroom,
  }) _parseMatrixLines(List<String> lines) {
    if (lines.length == 1) {
      return (
        courseCode: '',
        courseName: lines.first,
        classesText: '',
        teacher: '',
        weeksText: '',
        classroom: '',
      );
    }

    var idx = 0;
    var courseCode = '';
    if (RegExp(r'^[A-Za-z0-9_-]{6,}$').hasMatch(lines[0]) && lines.length > 1) {
      courseCode = lines[0];
      idx = 1;
    }
    final courseName = idx < lines.length ? lines[idx++] : '';
    var classesText = '';
    var teacher = '';
    var weeksText = '';
    var classroom = '';

    for (var i = idx; i < lines.length; i++) {
      final line = lines[i];
      if (line.contains('周)') || line.contains('周）') || line.startsWith('(')) {
        final parenIdx = line.indexOf('(');
        if (parenIdx > 0) {
          teacher = line.substring(0, parenIdx).trim();
          weeksText = line.substring(parenIdx).trim();
        } else {
          weeksText = line;
        }
      } else if (classesText.isEmpty &&
          (line.contains('班') || line.contains('级'))) {
        classesText = line;
      } else if (classroom.isEmpty && weeksText.isNotEmpty) {
        classroom = line;
      } else if (teacher.isEmpty) {
        teacher = line;
      } else if (classroom.isEmpty) {
        classroom = line;
      }
    }

    return (
      courseCode: courseCode,
      courseName: courseName,
      classesText: classesText,
      teacher: teacher,
      weeksText: weeksText,
      classroom: classroom,
    );
  }

  static String _cleanText(String raw) =>
      raw.replaceAll('\u00a0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}
