import 'package:chilleast_core/chilleast_core.dart';
import 'package:test/test.dart';

void main() {
  group('EmailApply validators', () {
    test('accepts valid email account prefixes', () {
      expect(validateEmailAccountPrefix('ab'), isNull);
      expect(validateEmailAccountPrefix('student_2025.test-1'), isNull);
    });

    test('rejects invalid email account prefixes', () {
      expect(validateEmailAccountPrefix('a'), isNotNull);
      expect(validateEmailAccountPrefix('.abc'), isNotNull);
      expect(validateEmailAccountPrefix('abc_'), isNotNull);
      expect(validateEmailAccountPrefix('ab..cd'), isNotNull);
      expect(validateEmailAccountPrefix('ab@cd'), isNotNull);
    });

    test('accepts valid initial password', () {
      expect(
        validateEmailPassword('Abc9!def', accountPrefix: 'student01'),
        isNull,
      );
    });

    test('rejects weak or malformed passwords', () {
      expect(validateEmailPassword('Ab1'), isNotNull);
      expect(validateEmailPassword('abcdef12'), isNotNull);
      expect(validateEmailPassword('ABCDEF12'), isNotNull);
      expect(validateEmailPassword('Abcdefgh'), isNotNull);
      expect(validateEmailPassword('AAAbbb12'), isNotNull);
      expect(validateEmailPassword('Abc 1234'), isNotNull);
      expect(
        validateEmailPassword('AbcStudent01', accountPrefix: 'student01'),
        isNotNull,
      );
      expect(validateEmailPassword('Abc123456'), isNotNull);
    });
  });

  group('EmailApplyGatewayImpl.parseSubmitResult', () {
    test('returns success when state is true', () {
      final result = EmailApplyGatewayImpl.parseSubmitResult({'state': true});
      expect(result.success, isTrue);
      expect(result.isAlreadyApplied, isFalse);
    });

    test('detects duplicate enterprise email error', () {
      final result = EmailApplyGatewayImpl.parseSubmitResult({
        'state': false,
        'validate': {
          'form': [
            {
              'display_name': '每个账号只能申请一个邮箱',
              'message': '您名下已有一个企业邮箱，无法再次申请！',
            },
          ],
          'fields': [],
        },
      });
      expect(result.success, isFalse);
      expect(result.isAlreadyApplied, isTrue);
      expect(result.message, contains('已有一个企业邮箱'));
    });

    test('collects field validation messages', () {
      final result = EmailApplyGatewayImpl.parseSubmitResult({
        'state': false,
        'validate': {
          'form': [],
          'fields': [
            {'message': '邮箱账号已被占用'},
          ],
        },
      });
      expect(result.success, isFalse);
      expect(result.isAlreadyApplied, isFalse);
      expect(result.fieldErrors, ['邮箱账号已被占用']);
    });
  });
}
