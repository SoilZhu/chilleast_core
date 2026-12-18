/// Models and client-side validators for HUNAU ehall campus email application.
class EmailApplyPurpose {
  const EmailApplyPurpose({
    required this.id,
    required this.name,
    required this.displayName,
  });

  final String id;
  final String name;
  final String displayName;

  factory EmailApplyPurpose.fromJson(Map<String, dynamic> json) {
    return EmailApplyPurpose(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      displayName: (json['display_name'] ?? json['name'] ?? '').toString(),
    );
  }
}

class EmailApplyUserInfo {
  const EmailApplyUserInfo({
    required this.userId,
    required this.name,
    required this.studentId,
    required this.departmentId,
    required this.departmentName,
    required this.mobilePhone,
    this.isStudent = true,
  });

  final String userId;
  final String name;
  final String studentId;
  final String departmentId;
  final String departmentName;
  final String mobilePhone;
  final bool isStudent;

  String get emailDomain => isStudent ? '@stu.hunau.edu.cn' : '@hunau.edu.cn';
}

class EmailApplyFormState {
  const EmailApplyFormState({
    required this.hasPermission,
    required this.formId,
    required this.nodeId,
    required this.actionId,
    required this.recordId,
    required this.recordType,
    required this.userInfo,
    required this.purposes,
    this.rawDefaults = const {},
    this.accountRuleHint = defaultAccountRuleHint,
    this.passwordRuleHint = defaultPasswordRuleHint,
  });

  static const String defaultAccountRuleHint =
      '①邮箱账号只能由字母、数字、点(.)、减号(-)、下划线(_)组成，账号长度为2-32个字符；\n'
      '②点(.)、减号(-)、下划线(_)不能放在开头或结尾；\n'
      '③点(.)、减号(-)、下划线(_)不能连续出现。';

  static const String defaultPasswordRuleHint =
      '①邮箱密码必须同时包含大写字母、小写字母、数字，密码长度6-32位；\n'
      '②不得包含3个以上连续相同的字符，不得包含账户名与空格，不得为常见密码或包含常见密码（如123456，888888，666666等）';

  final bool hasPermission;
  final String formId;
  final String nodeId;
  final String actionId;
  final String recordId;
  final String recordType;
  final EmailApplyUserInfo userInfo;
  final List<EmailApplyPurpose> purposes;
  final Map<String, dynamic> rawDefaults;
  final String accountRuleHint;
  final String passwordRuleHint;
}

class EmailApplySubmitResult {
  const EmailApplySubmitResult({
    required this.success,
    required this.message,
    this.isAlreadyApplied = false,
    this.fieldErrors = const [],
  });

  final bool success;
  final String message;
  final bool isAlreadyApplied;
  final List<String> fieldErrors;
}

/// Validates the email username prefix (without `@domain`).
///
/// Returns an error message string if invalid, or `null` when valid.
String? validateEmailAccountPrefix(String raw) {
  final value = raw.trim();
  if (value.length < 2 || value.length > 32) {
    return '邮箱账号长度须为 2-32 个字符';
  }
  if (!RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(value)) {
    return '仅支持字母、数字、点(.)、减号(-)和下划线(_)';
  }
  if (RegExp(r'^[._-]|[._-]$').hasMatch(value)) {
    return '点(.)、减号(-)和下划线(_)不能放在开头或结尾';
  }
  if (RegExp(r'[._-]{2,}').hasMatch(value)) {
    return '点(.)、减号(-)和下划线(_)不能连续出现';
  }
  return null;
}

/// Validates the initial campus email password against HUNAU ehall rules.
///
/// Returns an error message string if invalid, or `null` when valid.
String? validateEmailPassword(String value, {String accountPrefix = ''}) {
  if (value.length < 6 || value.length > 32) {
    return '密码长度须为 6-32 位';
  }
  if (value.contains(' ')) {
    return '密码不能包含空格';
  }
  final hasUpper = RegExp(r'[A-Z]').hasMatch(value);
  final hasLower = RegExp(r'[a-z]').hasMatch(value);
  final hasDigit = RegExp(r'[0-9]').hasMatch(value);
  if (!hasUpper || !hasLower || !hasDigit) {
    return '密码须同时包含大写字母、小写字母和数字';
  }
  if (RegExp(r'(.)\1\1').hasMatch(value)) {
    return '不能包含 3 个及以上连续相同的字符';
  }
  final account = accountPrefix.trim().toLowerCase();
  if (account.isNotEmpty && value.toLowerCase().contains(account)) {
    return '密码不能包含邮箱账号名';
  }
  const commonPatterns = ['123456', '654321', '888888', '666666', '000000', 'password', 'qwerty'];
  final lower = value.toLowerCase();
  for (final pattern in commonPatterns) {
    if (lower.contains(pattern)) {
      return '密码不能包含常见弱口令（如 $pattern）';
    }
  }
  return null;
}
