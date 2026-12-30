/// Pure-Dart domain models for the HUNAU teaching evaluation system
/// (`jxpj.hunau.edu.cn`, MyCOS v4.8.0).
library;

import 'dart:convert';

/// Authenticated context returned by `Login/GetUserContextByToken`.
class TeachingEvalSession {
  const TeachingEvalSession({
    required this.token,
    required this.userCode,
    required this.userName,
    required this.universityCode,
    required this.currentSemester,
    this.degreeLevel = 0,
    this.departmentName = '',
    this.majorName = '',
  });

  final String token;
  final String userCode;
  final String userName;
  final String universityCode;
  final String currentSemester;
  final int degreeLevel;
  final String departmentName;
  final String majorName;

  TeachingEvalSession copyWith({String? token}) => TeachingEvalSession(
        token: token ?? this.token,
        userCode: userCode,
        userName: userName,
        universityCode: universityCode,
        currentSemester: currentSemester,
        degreeLevel: degreeLevel,
        departmentName: departmentName,
        majorName: majorName,
      );

  factory TeachingEvalSession.fromJson(
    Map<String, dynamic> value, {
    required String token,
  }) {
    return TeachingEvalSession(
      token: token,
      userCode: '${value['Code'] ?? ''}',
      userName: '${value['Name'] ?? ''}',
      universityCode: '${value['UniversityCode'] ?? ''}',
      currentSemester: '${value['CurrentSemester'] ?? ''}',
      degreeLevel: _asInt(value['DegreeLevel']),
      departmentName: '${value['DepartmentName'] ?? ''}',
      majorName: '${value['MajorName'] ?? ''}',
    );
  }
}

/// Maps numeric MyCOS `EvaType` IDs returned by task/item endpoints to the
/// string codes expected by questionnaire endpoints.
String normalizeTeachingEvalType(dynamic raw) {
  final s = '${raw ?? ''}'.trim();
  switch (s) {
    case '1':
      return 'Final';
    case '2':
      return 'Student';
    case '3':
      return 'CoWorker';
    case '4':
      return 'Expert';
    case '5':
      return 'Middle';
    case '6':
      return 'Supervisor';
    case '8':
      return 'StudentReporter';
    case '997':
      return 'Lesson';
    case '998':
      return 'EvalClass';
    case '999':
      return 'EvalSelf';
    case '1009':
      return 'Graduation_Thesis';
    case '1010':
      return 'Question_Paper';
    case '1011':
      return 'Teaching_Job';
    case '1012':
      return 'Public_Lectures';
    case '1013':
      return 'Parent_Reviews';
    case '1014':
      return 'Employment_Unit';
    case '1016':
      return 'Teaching_Materials';
    case '1017':
      return 'Professional_Evaluation';
    default:
      return s.isEmpty ? 'Final' : s;
  }
}

/// Summary task row from `Mycos.JP.MyTask.MyTask.GetMyTaskItemByAnswerStatus`.
class TeachingEvalTaskSummary {
  const TeachingEvalTaskSummary({
    required this.taskId,
    required this.questionnaireId,
    required this.questionnaireName,
    required this.evaType,
    required this.evaTypeName,
    required this.ownerCode,
    required this.ownerName,
    required this.answeredCount,
    required this.totalAnswerCount,
    this.startTime,
    this.endTime,
  });

  final int taskId;
  final int questionnaireId;
  final String questionnaireName;
  final String evaType;
  final String evaTypeName;
  final String ownerCode;
  final String ownerName;
  final int answeredCount;
  final int totalAnswerCount;
  final DateTime? startTime;
  final DateTime? endTime;

  bool get isCompleted =>
      totalAnswerCount > 0 && answeredCount >= totalAnswerCount;

  factory TeachingEvalTaskSummary.fromJson(Map<String, dynamic> json) {
    return TeachingEvalTaskSummary(
      taskId: _asInt(json['TaskId']),
      questionnaireId: _asInt(json['QuestionnaireId']),
      questionnaireName: '${json['QuestionnaireName'] ?? ''}',
      evaType: normalizeTeachingEvalType(json['EvaType']),
      evaTypeName: '${json['EvaTypeName'] ?? ''}',
      ownerCode: '${json['OwnerCode'] ?? ''}',
      ownerName: '${json['OwnerName'] ?? ''}',
      answeredCount: _asInt(json['AnsweredCount']),
      totalAnswerCount: _asInt(json['TotalAnswerCount']),
      startTime: _parseDate(json['StartTime']),
      endTime: _parseDate(json['EndTime']),
    );
  }
}

enum TeachingEvalWindowStatus { open, upcoming, closed }

/// A single course/teacher evaluation item from `GetMyTaskItemDetailAsync` or
/// `GetMyTaskItemDetailHadAnswerAsync`.
class TeachingEvalItem {
  const TeachingEvalItem({
    required this.detailId,
    required this.questionnaireId,
    required this.questionnaireName,
    required this.evaType,
    required this.semester,
    required this.courseCode,
    required this.courseName,
    required this.classCode,
    required this.className,
    required this.classNo,
    required this.teacherCode,
    required this.teacherName,
    required this.personCode,
    required this.status,
    required this.isAnswered,
    this.ownerCode = '',
    this.ownerName = '',
    this.startTime,
    this.endTime,
  });

  final int detailId;
  final int questionnaireId;
  final String questionnaireName;
  final String evaType;
  final String semester;
  final String courseCode;
  final String courseName;
  final String classCode;
  final String className;
  final String classNo;
  final String teacherCode;
  final String teacherName;
  final String personCode;
  final int status;
  final bool isAnswered;
  final String ownerCode;
  final String ownerName;
  final DateTime? startTime;
  final DateTime? endTime;

  TeachingEvalWindowStatus windowStatusAt(DateTime now) {
    if (startTime != null && now.isBefore(startTime!)) {
      return TeachingEvalWindowStatus.upcoming;
    }
    if (endTime != null && now.isAfter(endTime!)) {
      return TeachingEvalWindowStatus.closed;
    }
    return TeachingEvalWindowStatus.open;
  }

  bool canEvaluateAt(DateTime now) =>
      !isAnswered && windowStatusAt(now) == TeachingEvalWindowStatus.open;

  /// Stable identity even when `PublishItemDetailId` is `0` in list payloads.
  String get targetKey =>
      detailId > 0 ? 'id:$detailId' : '$courseCode|$teacherCode|$classCode';

  TeachingEvalItem copyWith({int? detailId, bool? isAnswered}) =>
      TeachingEvalItem(
        detailId: detailId ?? this.detailId,
        questionnaireId: questionnaireId,
        questionnaireName: questionnaireName,
        evaType: evaType,
        semester: semester,
        courseCode: courseCode,
        courseName: courseName,
        classCode: classCode,
        className: className,
        classNo: classNo,
        teacherCode: teacherCode,
        teacherName: teacherName,
        personCode: personCode,
        status: status,
        isAnswered: isAnswered ?? this.isAnswered,
        ownerCode: ownerCode,
        ownerName: ownerName,
        startTime: startTime,
        endTime: endTime,
      );

  factory TeachingEvalItem.fromJson(
    Map<String, dynamic> json, {
    required bool isAnswered,
  }) {
    final teacherName = '${json['EvaTeacherName'] ?? json['TeacherNames'] ?? ''}';
    return TeachingEvalItem(
      detailId: _asInt(json['PublishItemDetailId'] ?? json['DetailId']),
      questionnaireId: _asInt(json['QuestionnaireId']),
      questionnaireName: '${json['QuestionnaireName'] ?? ''}',
      evaType: normalizeTeachingEvalType(json['EvaType']),
      semester: '${json['Semester'] ?? ''}',
      courseCode: '${json['CourseCode'] ?? ''}',
      courseName: '${json['CourseName'] ?? ''}',
      classCode: '${json['ClassCode'] ?? ''}',
      className: '${json['ClassName'] ?? ''}',
      classNo: '${json['ClassNo'] ?? ''}',
      teacherCode: '${json['EvaTeacherCode'] ?? ''}',
      teacherName: teacherName.trim(),
      personCode: '${json['PersonCode'] ?? ''}',
      status: _asInt(json['Status']),
      isAnswered: isAnswered,
      ownerCode: '${json['OwnerCode'] ?? ''}',
      ownerName: '${json['OwnerName'] ?? ''}',
      startTime: _parseDate(json['StartTime']),
      endTime: _parseDate(json['EndTime']),
    );
  }
}

/// Range rule controlling when `EvaluateReason` must be provided.
class TeachingEvalReasonSetting {
  const TeachingEvalReasonSetting({
    required this.minScore,
    required this.minInclude,
    required this.maxScore,
    required this.maxInclude,
    required this.maxTxtNum,
    required this.isSetTxtNum,
  });

  final double minScore;
  final bool minInclude;
  final double maxScore;
  final bool maxInclude;
  final int maxTxtNum;
  final bool isSetTxtNum;

  bool requiresReason(double totalScore) {
    final aboveMin = minInclude ? totalScore >= minScore : totalScore > minScore;
    final belowMax = maxInclude ? totalScore <= maxScore : totalScore < maxScore;
    return aboveMin && belowMax;
  }

  static TeachingEvalReasonSetting? tryParse(dynamic raw) {
    if (raw == null) return null;
    Map<String, dynamic>? map;
    if (raw is Map<String, dynamic>) {
      map = raw;
    } else if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) map = decoded;
      } catch (_) {
        return null;
      }
    }
    if (map == null || map.isEmpty) return null;
    return TeachingEvalReasonSetting(
      minScore: _asDouble(map['MinScore']),
      minInclude: _asBool(map['MinInclude'], fallback: true),
      maxScore: _asDouble(map['MaxScore']),
      maxInclude: _asBool(map['MaxInclude'], fallback: true),
      maxTxtNum: _asInt(map['MaxTxtNum']),
      isSetTxtNum: _asBool(map['IsSetTxtNum']),
    );
  }
}

/// A teacher/target entry inside `GetFinalQuestionnaireHeaderAsync.CourseList`.
class TeachingEvalHeaderTarget {
  const TeachingEvalHeaderTarget({
    required this.detailId,
    required this.teacherCode,
    required this.classCode,
    required this.courseCode,
    required this.teacherName,
    required this.answerStatus,
  });

  final int detailId;
  final String teacherCode;
  final String classCode;
  final String courseCode;
  final String teacherName;
  final int answerStatus;
}

/// Header rules from `GetFinalQuestionnaireHeaderAsync`.
class TeachingEvalHeader {
  const TeachingEvalHeader({
    required this.questionnaireId,
    required this.name,
    required this.version,
    required this.maxScore,
    required this.isScore,
    required this.hasEnterConfirmText,
    required this.enterConfirmText,
    required this.enterConfirmDuration,
    required this.hasSubmitConfirmText,
    required this.submitConfirmText,
    required this.submitConfirmDuration,
    this.isAllowStudentModifyAnswer = false,
    this.reasonSetting,
    this.topDesc = '',
    this.finishDesc = '',
    this.targets = const [],
  });

  final int questionnaireId;
  final String name;
  final int version;
  final double maxScore;
  final bool isScore;
  final bool hasEnterConfirmText;
  final String enterConfirmText;
  final int enterConfirmDuration;
  final bool hasSubmitConfirmText;
  final String submitConfirmText;
  final int submitConfirmDuration;
  final bool isAllowStudentModifyAnswer;
  final TeachingEvalReasonSetting? reasonSetting;
  final String topDesc;
  final String finishDesc;
  final List<TeachingEvalHeaderTarget> targets;

  /// Resolves the real `PublishItemDetailId` (`DetailId`) for [item].
  ///
  /// `GetMyTaskItemDetailAsync` often returns `PublishItemDetailId: 0`; the
  /// authoritative `DetailId` lives in `Header.CourseList[*].TeacherList[*]`.
  int resolveDetailId(TeachingEvalItem item) {
    if (item.detailId > 0) return item.detailId;
    for (final t in targets) {
      if (t.detailId > 0 &&
          t.teacherCode == item.teacherCode &&
          t.classCode == item.classCode) {
        return t.detailId;
      }
    }
    for (final t in targets) {
      if (t.detailId > 0 && t.teacherCode == item.teacherCode) {
        return t.detailId;
      }
    }
    for (final t in targets) {
      if (t.detailId > 0 && t.courseCode == item.courseCode) {
        return t.detailId;
      }
    }
    for (final t in targets) {
      if (t.detailId > 0) return t.detailId;
    }
    return 0;
  }

  factory TeachingEvalHeader.fromJson(
    Map<String, dynamic> json, {
    bool isAllowStudentModifyAnswer = false,
  }) {
    final props = _asMap(json['Props']);
    final targets = <TeachingEvalHeaderTarget>[];
    final courseList = (json['CourseList'] as List?) ?? const [];
    for (final rawCourse in courseList) {
      if (rawCourse is! Map) continue;
      final courseCode = '${rawCourse['CourseCode'] ?? ''}';
      for (final listKey in const ['TeacherList', 'TeachingAssistantList']) {
        final people = (rawCourse[listKey] as List?) ?? const [];
        for (final p in people) {
          if (p is! Map) continue;
          final detailId = _asInt(p['DetailId']);
          if (detailId <= 0) continue;
          targets.add(
            TeachingEvalHeaderTarget(
              detailId: detailId,
              teacherCode: '${p['TeacherCode'] ?? p['AssistantCode'] ?? ''}',
              classCode: '${p['ClassCode'] ?? ''}',
              courseCode: courseCode,
              teacherName: '${p['TeacherName'] ?? p['AssistantName'] ?? ''}',
              answerStatus: _asInt(p['AnswerStatus']),
            ),
          );
        }
      }
    }
    return TeachingEvalHeader(
      questionnaireId: _asInt(json['Id']),
      name: '${json['Name'] ?? ''}',
      version: _asInt(json['Version'], fallback: 2),
      maxScore: _asDouble(json['MaxScore'], fallback: 100),
      isScore: _asInt(json['IsScore']) == 1,
      hasEnterConfirmText: _asBool(json['HasEnterConfirmText']),
      enterConfirmText: '${json['EnterConfirmText'] ?? ''}',
      enterConfirmDuration: _asInt(json['EnterConfirmDuration']),
      hasSubmitConfirmText: _asBool(json['HasSubmitConfirmText']),
      submitConfirmText: '${json['SubmitConfirmText'] ?? ''}',
      submitConfirmDuration: _asInt(json['SubmitConfirmDuration']),
      isAllowStudentModifyAnswer: isAllowStudentModifyAnswer,
      reasonSetting: TeachingEvalReasonSetting.tryParse(json['ReasonSetting']),
      topDesc: '${props['TopDesc'] ?? ''}',
      finishDesc: '${props['FinishDesc'] ?? ''}',
      targets: targets,
    );
  }
}

class TeachingEvalOption {
  const TeachingEvalOption({
    required this.id,
    required this.title,
    required this.bandScore,
    required this.sortNumber,
    this.isHide = false,
  });

  final int id;
  final String title;
  final double bandScore;
  final int sortNumber;
  final bool isHide;

  factory TeachingEvalOption.fromJson(Map<String, dynamic> json) {
    return TeachingEvalOption(
      id: _asInt(json['Id']),
      title: _stripHtml('${json['Title'] ?? ''}'),
      bandScore: _asDouble(json['BandScore']),
      sortNumber: _asInt(json['SortNumber']),
      isHide: _asBool(json['IsHide']),
    );
  }
}

class TeachingEvalQuestion {
  const TeachingEvalQuestion({
    required this.id,
    required this.sortNumber,
    required this.title,
    required this.subjectType,
    required this.score,
    required this.isAllowNull,
    required this.minTextNumber,
    required this.hasPositiveTag,
    required this.hasNegativeTag,
    required this.options,
    this.subTypeName = '',
    this.selectedAnswers = const [],
  });

  final int id;
  final int sortNumber;
  final String title;
  /// `1` = single-choice scale question, `4` = open text suggestion.
  final int subjectType;
  final double score;
  final bool isAllowNull;
  final int minTextNumber;
  final bool hasPositiveTag;
  final bool hasNegativeTag;
  final List<TeachingEvalOption> options;
  final String subTypeName;
  final List<TeachingEvalSubmittedItemAnswer> selectedAnswers;

  bool get isSingleChoice => subjectType == 1;
  bool get isOpenText => subjectType == 4;
  bool get isSupported => isSingleChoice || isOpenText;

  factory TeachingEvalQuestion.fromJson(Map<String, dynamic> json) {
    final props = _asMap(json['Props']);
    final customAttr = _asMap(props['CustomAttr']);
    final dataOptions = _asMap(customAttr['DataOptions']);
    final itemsMap = _asMap(props['Items']);
    final rawOptions = (itemsMap['Options'] as List?) ?? const [];
    final rawAnswers = (json['ItemAnswers'] as List?) ?? const [];

    return TeachingEvalQuestion(
      id: _asInt(json['Id']),
      sortNumber: _asInt(json['SortNumber']),
      title: _stripHtml('${json['Title'] ?? ''}'),
      subjectType: _asInt(json['SubjectType']),
      score: _asDouble(json['Score']),
      isAllowNull: _asBool(customAttr['IsAllowNull']),
      minTextNumber: _asInt(dataOptions['MinTextNumber'], fallback: 1),
      hasPositiveTag: _asBool(dataOptions['HasPositiveTag']),
      hasNegativeTag: _asBool(dataOptions['HasNegativeTag']),
      options: rawOptions
          .whereType<Map<String, dynamic>>()
          .map(TeachingEvalOption.fromJson)
          .where((o) => !o.isHide)
          .toList()
        ..sort((a, b) => a.sortNumber.compareTo(b.sortNumber)),
      subTypeName: '${json['SubTypeName'] ?? ''}',
      selectedAnswers: rawAnswers
          .whereType<Map<String, dynamic>>()
          .map(TeachingEvalSubmittedItemAnswer.fromJson)
          .toList(),
    );
  }
}

class TeachingEvalSubmittedItemAnswer {
  const TeachingEvalSubmittedItemAnswer({
    required this.optionId,
    required this.itemScore,
    this.itemValue = '',
  });

  final int optionId;
  final double itemScore;
  final String itemValue;

  factory TeachingEvalSubmittedItemAnswer.fromJson(Map<String, dynamic> json) {
    return TeachingEvalSubmittedItemAnswer(
      optionId: _asInt(json['OptionId']),
      itemScore: _asDouble(json['ItemScore']),
      itemValue: '${json['ItemValue'] ?? ''}',
    );
  }
}

class TeachingEvalQuestionnaire {
  const TeachingEvalQuestionnaire({
    required this.id,
    required this.name,
    required this.version,
    required this.isScore,
    required this.questions,
    this.evaluateReason = '',
    this.resultId = 0,
  });

  final int id;
  final String name;
  final int version;
  final bool isScore;
  final List<TeachingEvalQuestion> questions;
  final String evaluateReason;
  final int resultId;

  bool get hasUnsupportedQuestions =>
      questions.any((q) => !q.isSupported);

  factory TeachingEvalQuestionnaire.fromJson(Map<String, dynamic> json) {
    final rawItems = (json['Items'] as List?) ?? const [];
    final qtResult = _asMap(json['QTResultValue']);
    return TeachingEvalQuestionnaire(
      id: _asInt(json['Id']),
      name: '${json['Name'] ?? ''}',
      version: _asInt(json['Version'], fallback: 2),
      isScore: _asInt(json['IsScore']) == 1,
      questions: rawItems
          .whereType<Map<String, dynamic>>()
          .map(TeachingEvalQuestion.fromJson)
          .toList()
        ..sort((a, b) => a.sortNumber.compareTo(b.sortNumber)),
      evaluateReason: '${qtResult['EvaluateReason'] ?? ''}',
      resultId: _asInt(json['ResultId']),
    );
  }
}

class TeachingEvalTagGroup {
  const TeachingEvalTagGroup({
    required this.subTypeName,
    required this.subTypeSort,
    required this.positiveTags,
    required this.negativeTags,
  });

  final String subTypeName;
  final int subTypeSort;
  final List<String> positiveTags;
  final List<String> negativeTags;

  factory TeachingEvalTagGroup.fromJson(Map<String, dynamic> json) {
    final data = _asMap(json['Data']);
    List<String> extract(String key) {
      final list = (data[key] as List?) ?? const [];
      return list
          .whereType<Map<String, dynamic>>()
          .map((e) => '${e['TextTagName'] ?? ''}'.trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }

    return TeachingEvalTagGroup(
      subTypeName: '${json['SubTypeName'] ?? ''}',
      subTypeSort: _asInt(json['SubTypeSort']),
      positiveTags: extract('PositiveTagList'),
      negativeTags: extract('NegativeTagList'),
    );
  }
}

/// Complete payload needed to render and submit the native evaluation form.
class TeachingEvalFormBundle {
  const TeachingEvalFormBundle({
    required this.header,
    required this.questionnaire,
    required this.tagGroups,
    this.resolvedDetailId = 0,
  });

  final TeachingEvalHeader header;
  final TeachingEvalQuestionnaire questionnaire;
  final List<TeachingEvalTagGroup> tagGroups;
  final int resolvedDetailId;
}

/// Subject answer item submitted to `Mycos.JP.Questionnaire.SaveAnswer`.
class TeachingEvalSubjectAnswer {
  const TeachingEvalSubjectAnswer({
    required this.subjectId,
    required this.optionId,
    this.itemValue,
  });

  final int subjectId;
  final int optionId;
  final String? itemValue;

  Map<String, dynamic> toJson() => {
        'SubjectId': subjectId,
        'SubjectItems': [
          {
            'OptionId': optionId,
            if (itemValue != null) 'ItemValue': itemValue,
          },
        ],
      };
}

class TeachingEvalPublicKey {
  const TeachingEvalPublicKey({
    required this.publicKeyHex,
    required this.modulusHex,
  });

  final String publicKeyHex;
  final String modulusHex;

  factory TeachingEvalPublicKey.fromJson(Map<String, dynamic> json) {
    return TeachingEvalPublicKey(
      publicKeyHex: '${json['PublicKey'] ?? ''}',
      modulusHex: '${json['PublicValue'] ?? ''}',
    );
  }
}

int _asInt(dynamic v, {int fallback = 0}) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.trim()) ?? fallback;
  return fallback;
}

double _asDouble(dynamic v, {double fallback = 0.0}) {
  if (v is double) return v;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim()) ?? fallback;
  return fallback;
}

bool _asBool(dynamic v, {bool fallback = false}) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final s = v.trim().toLowerCase();
    if (s == 'true' || s == '1') return true;
    if (s == 'false' || s == '0') return false;
  }
  return fallback;
}

Map<String, dynamic> _asMap(dynamic v) {
  if (v is Map<String, dynamic>) return v;
  if (v is Map) return v.map((k, val) => MapEntry('$k', val));
  if (v is String && v.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(v);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      return const {};
    }
  }
  return const {};
}

DateTime? _parseDate(dynamic v) {
  if (v == null) return null;
  final s = '$v'.trim();
  if (s.isEmpty) return null;
  return DateTime.tryParse(s.replaceFirst(' ', 'T'));
}

String _stripHtml(String input) {
  return input
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .trim();
}
