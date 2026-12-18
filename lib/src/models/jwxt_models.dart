import 'package:meta/meta.dart';

/// Default section-mode ID observed in HUNAU Qiangzhi JWXT.
const String defaultJwxtKbjcmsId = '1B04E60AADF84BBFAFD6E86FCB406E51';

/// Matrix timetable query category on JWXT.
enum JwxtMatrixQueryType {
  classTimetable('/kbcx/kbxx_xzb'),
  teacherTimetable('/kbcx/kbxx_teacher'),
  classroomTimetable('/kbcx/kbxx_classroom'),
  courseTimetable('/kbcx/kbxx_kc');

  const JwxtMatrixQueryType(this.pagePath);

  final String pagePath;
}

/// Dropdown options parsed from a JWXT query page (`<select>` elements).
@immutable
class JwxtQueryOptions {
  const JwxtQueryOptions({
    this.semesters = const [],
    this.defaultSemester = '',
    this.sectionModes = const [],
    this.departments = const [],
    this.grades = const [],
    this.teacherTitles = const [],
    this.campuses = const [],
    this.offeringDepartments = const [],
    this.courseAttributes = const [],
    this.weeks = const [],
    this.weekdays = const [],
  });

  final List<JwxtOption> semesters;
  final String defaultSemester;
  final List<JwxtOption> sectionModes;
  final List<JwxtOption> departments;
  final List<JwxtOption> grades;
  final List<JwxtOption> teacherTitles;
  final List<JwxtOption> campuses;
  final List<JwxtOption> offeringDepartments;
  final List<JwxtOption> courseAttributes;
  final List<JwxtOption> weeks;
  final List<JwxtOption> weekdays;
}

/// Generic code/label option returned by JWXT `<select>` or Ajax endpoints.
@immutable
class JwxtOption {
  const JwxtOption({
    required this.value,
    required this.label,
  });

  final String value;
  final String label;
}

/// Filter parameters for class timetable query (`/jsxsd/kbcx/kbxx_xzb_ifr`).
@immutable
class JwxtClassTimetableFilter {
  const JwxtClassTimetableFilter({
    required this.semester,
    this.kbjcmsId = defaultJwxtKbjcmsId,
    this.departmentId = '',
    this.grade = '',
    this.majorId = '',
    this.classId = '',
    this.className = '',
    this.weekStart = '',
    this.weekEnd = '',
    this.weekdayStart = '',
    this.weekdayEnd = '',
    this.sectionStart = '',
    this.sectionEnd = '',
  });

  final String semester;
  final String kbjcmsId;
  final String departmentId;
  final String grade;
  final String majorId;
  final String classId;
  final String className;
  final String weekStart;
  final String weekEnd;
  final String weekdayStart;
  final String weekdayEnd;
  final String sectionStart;
  final String sectionEnd;

  Map<String, String> toFormFields() => <String, String>{
        'xnxqh': semester,
        'kbjcmsid': kbjcmsId,
        'skyx': departmentId,
        'sknj': grade,
        'skzy': majorId,
        'skbjid': classId,
        'skbj': className,
        'zc1': weekStart,
        'zc2': weekEnd,
        'skxq1': weekdayStart,
        'skxq2': weekdayEnd,
        'jc1': sectionStart,
        'jc2': sectionEnd,
      };
}

/// Filter parameters for teacher timetable query (`/jsxsd/kbcx/kbxx_teacher_ifr`).
@immutable
class JwxtTeacherTimetableFilter {
  const JwxtTeacherTimetableFilter({
    required this.semester,
    this.kbjcmsId = defaultJwxtKbjcmsId,
    this.departmentId = '',
    this.titleCode = '',
    this.teacherId = '',
    this.teacherName = '',
    this.weekStart = '',
    this.weekEnd = '',
    this.weekdayStart = '',
    this.weekdayEnd = '',
    this.sectionStart = '',
    this.sectionEnd = '',
  });

  final String semester;
  final String kbjcmsId;
  final String departmentId;
  final String titleCode;
  final String teacherId;
  final String teacherName;
  final String weekStart;
  final String weekEnd;
  final String weekdayStart;
  final String weekdayEnd;
  final String sectionStart;
  final String sectionEnd;

  Map<String, String> toFormFields() => <String, String>{
        'xnxqh': semester,
        'kbjcmsid': kbjcmsId,
        'skyx': departmentId,
        'jszc': titleCode,
        'skjsid': teacherId,
        'skjs': teacherName,
        'zc1': weekStart,
        'zc2': weekEnd,
        'skxq1': weekdayStart,
        'skxq2': weekdayEnd,
        'jc1': sectionStart,
        'jc2': sectionEnd,
      };
}

/// Filter parameters for classroom timetable query (`/jsxsd/kbcx/kbxx_classroom_ifr`).
@immutable
class JwxtClassroomTimetableFilter {
  const JwxtClassroomTimetableFilter({
    required this.semester,
    this.kbjcmsId = defaultJwxtKbjcmsId,
    this.departmentId = '',
    this.campusId = '',
    this.buildingId = '',
    this.roomId = '',
    this.roomName = '',
    this.weekStart = '',
    this.weekEnd = '',
    this.weekdayStart = '',
    this.weekdayEnd = '',
    this.sectionStart = '',
    this.sectionEnd = '',
  });

  final String semester;
  final String kbjcmsId;
  final String departmentId;
  final String campusId;
  final String buildingId;
  final String roomId;
  final String roomName;
  final String weekStart;
  final String weekEnd;
  final String weekdayStart;
  final String weekdayEnd;
  final String sectionStart;
  final String sectionEnd;

  Map<String, String> toFormFields() => <String, String>{
        'xnxqh': semester,
        'kbjcmsid': kbjcmsId,
        'skyx': departmentId,
        'xqid': campusId,
        'jzwid': buildingId,
        'skjsid': roomId,
        'skjs': roomName,
        'zc1': weekStart,
        'zc2': weekEnd,
        'skxq1': weekdayStart,
        'skxq2': weekdayEnd,
        'jc1': sectionStart,
        'jc2': sectionEnd,
      };
}

/// Filter parameters for course timetable query (`/jsxsd/kbcx/kbxx_kc_ifr`).
@immutable
class JwxtCourseTimetableFilter {
  const JwxtCourseTimetableFilter({
    required this.semester,
    this.kbjcmsId = defaultJwxtKbjcmsId,
    this.departmentId = '',
    this.offeringDepartmentId = '',
    this.courseAttribute = '',
    this.courseId = '',
    this.courseName = '',
    this.weekStart = '',
    this.weekEnd = '',
    this.weekdayStart = '',
    this.weekdayEnd = '',
    this.sectionStart = '',
    this.sectionEnd = '',
  });

  final String semester;
  final String kbjcmsId;
  final String departmentId;
  final String offeringDepartmentId;
  final String courseAttribute;
  final String courseId;
  final String courseName;
  final String weekStart;
  final String weekEnd;
  final String weekdayStart;
  final String weekdayEnd;
  final String sectionStart;
  final String sectionEnd;

  Map<String, String> toFormFields() => <String, String>{
        'xnxqh': semester,
        'kbjcmsid': kbjcmsId,
        'skyx': departmentId,
        'kkyx': offeringDepartmentId,
        'zzdKcSX': courseAttribute,
        'kcid': courseId,
        'kcmc': courseName,
        'zc1': weekStart,
        'zc2': weekEnd,
        'skxq1': weekdayStart,
        'skxq2': weekdayEnd,
        'jc1': sectionStart,
        'jc2': sectionEnd,
      };
}

/// A parsed course entry inside a JWXT timetable table cell.
@immutable
class JwxtTimetableCellEntry {
  const JwxtTimetableCellEntry({
    required this.rowLabel,
    required this.dayOfWeek,
    required this.sectionSlot,
    required this.courseName,
    this.courseCode = '',
    this.teacher = '',
    this.classesText = '',
    this.weeksText = '',
    this.classroom = '',
    this.rawText = '',
  });

  final String rowLabel;
  final int dayOfWeek;
  final String sectionSlot;
  final String courseName;
  final String courseCode;
  final String teacher;
  final String classesText;
  final String weeksText;
  final String classroom;
  final String rawText;
}

/// A schedule adjustment record from `/jsxsd/xskb/loadTtkMxList`.
@immutable
class JwxtScheduleAdjustment {
  const JwxtScheduleAdjustment({
    required this.courseCode,
    required this.courseName,
    required this.teacher,
    required this.classes,
    required this.department,
    required this.adjustmentType,
    required this.originalWeeks,
    required this.originalTime,
    required this.originalLocation,
    required this.adjustedWeeks,
    required this.newWeeks,
    required this.newTime,
    required this.newLocation,
    required this.method,
    required this.status,
  });

  final String courseCode;
  final String courseName;
  final String teacher;
  final String classes;
  final String department;
  final String adjustmentType;
  final String originalWeeks;
  final String originalTime;
  final String originalLocation;
  final String adjustedWeeks;
  final String newWeeks;
  final String newTime;
  final String newLocation;
  final String method;
  final String status;
}

/// A course row from `/jsxsd/pyfa/pyfa_query`.
@immutable
class JwxtTrainingPlanCourse {
  const JwxtTrainingPlanCourse({
    required this.semester,
    required this.courseCode,
    required this.courseName,
    required this.department,
    required this.credits,
    required this.totalHours,
    required this.assessmentMethod,
    required this.courseNature,
    required this.courseAttribute,
    required this.isExam,
    required this.examScore,
  });

  final String semester;
  final String courseCode;
  final String courseName;
  final String department;
  final String credits;
  final String totalHours;
  final String assessmentMethod;
  final String courseNature;
  final String courseAttribute;
  final String isExam;
  final String examScore;
}

/// A course row inside a training program curriculum group (`/jsxsd/pyfa/topyfamx`).
@immutable
class JwxtTrainingProgramCourse {
  const JwxtTrainingProgramCourse({
    required this.courseCode,
    required this.courseName,
    this.completionStatus = '',
    this.courseNature = '',
    this.courseAttribute = '',
    this.credits = '',
    this.lectureHours = '',
    this.practiceHours = '',
    this.onlineHours = '',
    this.labHours = '',
    this.totalHours = '',
    this.semester = '',
  });

  final String courseCode;
  final String courseName;
  final String completionStatus;
  final String courseNature;
  final String courseAttribute;
  final String credits;
  final String lectureHours;
  final String practiceHours;
  final String onlineHours;
  final String labHours;
  final String totalHours;
  final String semester;
}

/// A curriculum group (e.g. `必修 (应修 148 / 已修 98.25)`) in `/jsxsd/pyfa/topyfamx`.
@immutable
class JwxtTrainingProgramGroup {
  const JwxtTrainingProgramGroup({
    required this.title,
    required this.courses,
    this.summaryCredits = '',
    this.summaryTotalHours = '',
  });

  final String title;
  final List<JwxtTrainingProgramCourse> courses;
  final String summaryCredits;
  final String summaryTotalHours;
}

/// Parsed training program overview from `/jsxsd/pyfa/topyfamx`.
@immutable
class JwxtTrainingProgram {
  const JwxtTrainingProgram({
    required this.sections,
    required this.curriculumRows,
    this.objectives = const [],
    this.groups = const [],
  });

  final List<String> sections;
  final List<List<String>> curriculumRows;
  final List<String> objectives;
  final List<JwxtTrainingProgramGroup> groups;
}
