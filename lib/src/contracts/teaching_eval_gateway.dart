import '../models/teaching_eval_models.dart';

/// Pure-Dart gateway contract for HUNAU's teaching evaluation system
/// (`jxpj.hunau.edu.cn`).
abstract interface class TeachingEvalGateway {
  /// Authenticates using the Chaoxing OAuth2 authorize URL and exchanges the
  /// redirect fragment `token` via `Login/GetUserContextByToken`.
  Future<TeachingEvalSession> authenticate({String? oauthAuthorizeUrl});

  /// Lists evaluation task summaries (e.g. `期末评价 0/18`).
  Future<List<TeachingEvalTaskSummary>> fetchTaskSummaries({
    String? semester,
    String status = 'UnFinished',
  });

  /// Fetches pending or completed course/teacher evaluation items for a task.
  Future<List<TeachingEvalItem>> fetchTaskItems({
    required TeachingEvalTaskSummary task,
    required bool answered,
    int pageSize = 100,
  });

  /// Loads questionnaire header rules, questions, and quick feedback tags.
  Future<TeachingEvalFormBundle> fetchFormBundle({
    required TeachingEvalTaskSummary task,
    required TeachingEvalItem item,
  });

  /// Loads the submitted answer record for read-only inspection.
  Future<TeachingEvalQuestionnaire> fetchSubmittedAnswer({
    required TeachingEvalItem item,
    int? taskId,
  });

  /// Submits answers to `Mycos.JP.Questionnaire.SaveAnswer`.
  Future<void> submitAnswer({
    required TeachingEvalItem item,
    required int version,
    required int totalAnsweredSeconds,
    required List<TeachingEvalSubjectAnswer> subjects,
    String? evaluateReason,
  });
}
