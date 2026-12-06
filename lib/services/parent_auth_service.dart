import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../app/firestore_paths.dart';
import '../models/user_model.dart';
import 'auth_service.dart';
import 'parent_credential_service.dart';

/// Parent sign-in with Parent ID + password. No sign-up and no reset flow:
/// a forgotten password means asking the institution (staff can see and
/// change it).
class ParentAuthService {
  Future<void> signIn({
    required String parentId,
    required String password,
  }) async {
    final id = parentId.trim();
    if (id.isEmpty || password.isEmpty) {
      throw const AppAuthException('required_field');
    }

    UserCredential cred;
    try {
      cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: ParentCredentialService.emailFor(id),
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case 'wrong-password':
        case 'invalid-credential':
        case 'invalid-login-credentials':
        case 'user-not-found':
        case 'invalid-email':
          throw const AppAuthException('err_parent_wrong');
        default:
          throw AuthService.mapError(e);
      }
    } catch (e) {
      throw AuthService.mapError(e);
    }

    // The Auth account can exist a moment before its profile (sync in
    // progress). Never let such a parent into the app half-set-up.
    try {
      final uid = cred.user!.uid;
      final snap = await FirestorePaths.user(uid)
          .get(const GetOptions(source: Source.server));
      final data = snap.data();
      final ready = snap.exists &&
          data?['role'] == UserRole.parent &&
          (data?['isActive'] as bool? ?? true);
      if (!ready) {
        await FirebaseAuth.instance.signOut();
        throw const AppAuthException('err_parent_not_ready');
      }
    } on AppAuthException {
      rethrow;
    } catch (e) {
      await FirebaseAuth.instance.signOut();
      throw AuthService.mapError(e);
    }
  }
}
