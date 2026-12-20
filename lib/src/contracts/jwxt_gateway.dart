import '../models/jwxt_models.dart';

/// Pure-Dart gateway interface for HUNAU Qiangzhi PC Academic System (`jwxt.hunau.edu.cn`).
abstract interface class JwxtGateway {
  /// Fetches dropdown options for personal timetable (`/jsxsd/xskb/xskb_list.do`).
  Future<JwxtQueryOptions> fetchPersonalTimetableOptions();

  /// Fetches dropdown options for matrix timetable query pages.
  Future<JwxtQueryOptions> fetchMatrixFilterOptions(JwxtMatrixQueryType type);

  /// Fetches dropdown options for schedule adjustments (`/jsxsd/xskb/xskb_ttkmx.do`).
  Future<JwxtQueryOptions> fetchAdjustmentOptions();

  /// Fetches personal semester theoretical timetable (`/jsxsd/xskb/xskb_list.do`).
  Future<List<JwxtTimetableCellEntry>> fetchPersonalTimetable({
    String? semester,
    String? week,
    String? kbjcmsId,
  });

  /// Fetches class timetable matrix (`/jsxsd/kbcx/kbxx_xzb_ifr`).
  Future<List<JwxtTimetableCellEntry>> fetchClassTimetable(
    JwxtClassTimetableFilter filter,
  );

  /// Fetches teacher timetable matrix (`/jsxsd/kbcx/kbxx_teacher_ifr`).
  Future<List<JwxtTimetableCellEntry>> fetchTeacherTimetable(
    JwxtTeacherTimetableFilter filter,
  );

  /// Fetches classroom timetable matrix (`/jsxsd/kbcx/kbxx_classroom_ifr`).
  Future<List<JwxtTimetableCellEntry>> fetchClassroomTimetable(
    JwxtClassroomTimetableFilter filter,
  );

  /// Fetches course timetable matrix (`/jsxsd/kbcx/kbxx_kc_ifr`).
  Future<List<JwxtTimetableCellEntry>> fetchCourseTimetable(
    JwxtCourseTimetableFilter filter,
  );

  /// Fetches majors for [departmentId] and optional [grade] (`/jsxsd/kbcx/getZyByAjax`).
  Future<List<JwxtOption>> fetchMajors({
    required String departmentId,
    String grade = '',
  });

  /// Fetches teaching buildings for [campusId] (`/jsxsd/kbcx/getJxlByAjax`).
  Future<List<JwxtOption>> fetchBuildings({required String campusId});

  /// Fetches daily section count (`/jsxsd/kbxx/initJc`).
  Future<int> fetchSectionCount({
    required String semester,
    String kbjcmsId = defaultJwxtKbjcmsId,
  });

  /// Fetches schedule adjustment records (`/jsxsd/xskb/loadTtkMxList`).
  Future<List<JwxtScheduleAdjustment>> fetchScheduleAdjustments({
    required String semester,
  });

  /// Fetches training program details (`/jsxsd/pyfa/topyfamx`).
  Future<JwxtTrainingProgram> fetchTrainingProgram();

  /// Fetches training plan execution courses (`/jsxsd/pyfa/pyfa_query`).
  ///
  /// Pass `''` for all courses (default), `'yxwx'` for required-not-taken, or
  /// `'yxwjg'` for taken-but-failed.
  Future<List<JwxtTrainingPlanCourse>> fetchTrainingPlanExecution({
    String select = '',
  });

  /// Fetches dropdown options and default semester for grade query
  /// (`/jsxsd/kscj/cjcx_query` and `/jsxsd/kscj/cjcx_frm`).
  Future<JwxtGradeQueryOptions> fetchGradeQueryOptions();

  /// Fetches personal course grades (`/jsxsd/kscj/cjcx_list`).
  Future<JwxtGradeResult> fetchGrades(JwxtGradeFilter filter);
}
