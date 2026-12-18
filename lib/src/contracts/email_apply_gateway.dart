import '../models/email_apply_models.dart';

/// Pure-Dart gateway contract for HUNAU ehall campus email application.
abstract interface class EmailApplyGateway {
  /// Ensures an authenticated ehall session and loads the email application
  /// form metadata, auto-filled user info, and purpose lookup options.
  Future<EmailApplyFormState> loadFormState({bool forceRefresh = false});

  /// Submits a campus email application via `/v2/workorder/action/executeWithValidate`.
  Future<EmailApplySubmitResult> submitApplication({
    required EmailApplyFormState formState,
    required String accountPrefix,
    required String password,
    String purposeName = 'personal',
  });
}
