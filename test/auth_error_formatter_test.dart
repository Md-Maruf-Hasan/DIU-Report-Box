import 'package:diu_report_box/features/auth/presentation/auth_providers.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatAuthError', () {
    test('maps FirebaseAuthException codes to clear messages', () {
      expect(
        formatAuthError(FirebaseAuthException(code: 'configuration-not-found')),
        contains('Enable Email/Password sign-in'),
      );
      expect(
        formatAuthError(FirebaseAuthException(code: 'email-already-in-use')),
        'An account already exists for that email address.',
      );
      expect(
        formatAuthError(FirebaseAuthException(code: 'invalid-credential')),
        'Invalid email or password.',
      );
      expect(
        formatAuthError(
          FirebaseAuthException(
            code: 'invalid-email-domain',
            message: 'Only @diu.edu.bd emails are allowed.',
          ),
        ),
        'Only @diu.edu.bd emails are allowed.',
      );
    });

    test('strips Exception prefix for generic errors', () {
      expect(
        formatAuthError(Exception('Something went wrong')),
        'Something went wrong',
      );
    });
  });
}
