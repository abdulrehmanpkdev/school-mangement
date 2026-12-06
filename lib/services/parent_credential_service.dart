import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../app/firestore_paths.dart';
import '../app/server_config.dart';
import '../models/parent_credential_model.dart';
import '../models/user_model.dart';
import '../utils/password_generator.dart';
import 'auth_service.dart';

/// Outcome of one "sync pending parent logins" run.
class ParentSyncResult {
  final int activated;
  final int failed;
  final int waiting; // siblings waiting for their main login
  final bool offline;
  final bool unsupported; // second Firebase app not available (Windows)

  const ParentSyncResult({
    this.activated = 0,
    this.failed = 0,
    this.waiting = 0,
    this.offline = false,
    this.unsupported = false,
  });

  static const ParentSyncResult none = ParentSyncResult();
  static const ParentSyncResult offlineResult = ParentSyncResult(offline: true);

  bool get isEmpty =>
      activated == 0 && failed == 0 && waiting == 0 && !offline && !unsupported;
}

/// Parent logins that live inside Firebase Auth, created from the app.
///
///  * Module 3 part: generate ID + password and add the 'pending' credential
///    to the batch that creates the student (works offline).
///  * Module 4A part: [syncPending] creates the real Firebase accounts when
///    online, plus change password / change ID / sibling sharing.
///
/// A parent account is a normal email/password user whose email is
/// {parentId}@parents.example. A SECOND Firebase app instance is used for
/// every Auth operation so the owner/teacher stays signed in.
/// Passwords are never printed or logged.
class ParentCredentialService {
  static const String emailDomain = 'parents.example';
  static const String _secondaryAppName = 'parentCreator';
  static const Duration _writeTimeout = Duration(seconds: 20);

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  static CollectionReference<Map<String, dynamic>> _creds(String schoolId) =>
      FirestorePaths.parentCredentials(schoolId);

  // ---------------------------------------------------------------------
  // Generation (Module 3, offline)
  // ---------------------------------------------------------------------

  /// {prefix}{6 random digits}, e.g. ALF482139.
  static String generateParentId(String prefix) {
    final r = Random.secure();
    final digits = List.generate(6, (_) => r.nextInt(10)).join();
    return '${prefix.toUpperCase()}$digits';
  }

  static String generatePassword() => PasswordGenerator.generate(8);

  static String emailFor(String parentId) =>
      '${parentId.trim().toLowerCase()}@$emailDomain';

  /// Adds the pending credential document to [batch]. The returned model
  /// contains the password: never log or print it.
  static ParentCredentialModel createForStudent(
    WriteBatch batch, {
    required String schoolId,
    required String prefix,
    required String studentId,
    required String studentName,
    required String classId,
    required String rollNumber,
    required String updatedBy,
  }) {
    final credential = ParentCredentialModel(
      studentId: studentId,
      studentName: studentName,
      classId: classId,
      rollNumber: rollNumber,
      parentLoginId: generateParentId(prefix),
      password: generatePassword(),
      status: ParentCredentialStatus.pending,
      updatedBy: updatedBy,
    );
    batch.set(_creds(schoolId).doc(studentId), credential.toFirestore());
    return credential;
  }

  /// The text staff copy / send to the parent (Urdu + English).
  static String buildShareMessage({
    required ParentCredentialModel credential,
    required String institution,
  }) {
    return 'parent_login_message'.tr(namedArgs: {
      'student': credential.studentName,
      'institution': institution,
      'id': credential.parentLoginId,
      'password': credential.password,
      'link': kAppDownloadLink,
    });
  }

  // ---------------------------------------------------------------------
  // Streams
  // ---------------------------------------------------------------------
  Stream<ParentCredentialModel?> watchForStudent(
      String schoolId, String studentId) {
    return _creds(schoolId)
        .doc(studentId)
        .snapshots()
        .map((s) => s.exists ? ParentCredentialModel.fromFirestore(s) : null);
  }

  /// One class at a time (limit 200), sorted by roll number here.
  Stream<List<ParentCredentialModel>> watchForClass(
      String schoolId, String classId) {
    return _creds(schoolId)
        .where('classId', isEqualTo: classId)
        .limit(200)
        .snapshots()
        .map((snap) {
      final list = snap.docs.map(ParentCredentialModel.fromFirestore).toList();
      list.sort((a, b) {
        final x = int.tryParse(a.rollNumber);
        final y = int.tryParse(b.rollNumber);
        if (x != null && y != null) return x.compareTo(y);
        return a.rollNumber.compareTo(b.rollNumber);
      });
      return list;
    });
  }

  // ---------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------
  static Future<bool> _isOnline() async {
    final result = await Connectivity().checkConnectivity();
    return !result.contains(ConnectivityResult.none);
  }

  static Future<FirebaseAuth> _secondaryAuth() async {
    FirebaseApp app;
    try {
      app = Firebase.app(_secondaryAppName);
    } catch (_) {
      app = await Firebase.initializeApp(
        name: _secondaryAppName,
        options: Firebase.app().options,
      );
    }
    return FirebaseAuth.instanceFor(app: app);
  }

  static bool _isWrongCredential(FirebaseAuthException e) =>
      e.code == 'wrong-password' ||
      e.code == 'invalid-credential' ||
      e.code == 'invalid-login-credentials' ||
      e.code == 'user-not-found';

  static Future<T> _write<T>(Future<T> future) async {
    try {
      return await future.timeout(_writeTimeout);
    } on TimeoutException {
      // Online but the server did not answer: treat like no connection.
      throw const AppAuthException('err_network');
    }
  }

  static bool get _windows => !kIsWeb && Platform.isWindows;

  // ---------------------------------------------------------------------
  // Sync: create the real Firebase accounts for 'pending' credentials
  // ---------------------------------------------------------------------
  Future<ParentSyncResult> syncPending(
    String schoolId, {
    required String updatedBy,
  }) async {
    if (!await _isOnline()) return ParentSyncResult.offlineResult;

    List<ParentCredentialModel> pending;
    try {
      final snap = await _creds(schoolId)
          .where('status', isEqualTo: ParentCredentialStatus.pending)
          .limit(40)
          .get();
      pending = snap.docs.map(ParentCredentialModel.fromFirestore).toList();
    } catch (e) {
      throw AuthService.mapError(e);
    }
    if (pending.isEmpty) return ParentSyncResult.none;

    // Independent logins first, siblings (who need them) second.
    pending.sort((a, b) {
      int rank(ParentCredentialModel c) =>
          (c.shareWithStudentId == null || c.shareWithStudentId!.isEmpty) ? 0 : 1;
      return rank(a).compareTo(rank(b));
    });

    var ok = 0, failed = 0, waiting = 0;
    var offline = false;
    var unsupported = false;
    FirebaseAuth? auth;

    try {
      for (final c in pending) {
        try {
          final share = c.shareWithStudentId;
          if (share != null && share.isNotEmpty) {
            final done = await _attachSibling(schoolId, c, updatedBy);
            done ? ok++ : waiting++;
          } else {
            auth ??= await _secondaryAuth();
            await _createAccount(schoolId, auth, c, updatedBy);
            ok++;
          }
        } on AppAuthException catch (e) {
          if (e.messageKey == 'err_network') {
            offline = true;
            break;
          }
          failed++;
          await _markError(schoolId, c.studentId, e.messageKey);
        } on FirebaseAuthException catch (e) {
          if (e.code == 'network-request-failed') {
            offline = true;
            break;
          }
          failed++;
          await _markError(schoolId, c.studentId,
              AuthService.mapError(e).messageKey);
        } catch (_) {
          if (_windows) {
            // The second Firebase app is not available on this desktop build.
            unsupported = true;
            break;
          }
          failed++;
          await _markError(schoolId, c.studentId, 'err_parent_create_failed');
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    } finally {
      try {
        await auth?.signOut();
      } catch (_) {}
    }

    return ParentSyncResult(
      activated: ok,
      failed: failed,
      waiting: waiting,
      offline: offline,
      unsupported: unsupported,
    );
  }

  Future<void> _createAccount(
    String schoolId,
    FirebaseAuth auth,
    ParentCredentialModel original,
    String updatedBy,
  ) async {
    var c = original;
    String? uid;

    for (var attempt = 0; attempt < 4 && uid == null; attempt++) {
      final email = emailFor(c.parentLoginId);
      try {
        final created = await auth.createUserWithEmailAndPassword(
          email: email,
          password: c.password,
        );
        uid = created.user!.uid;
      } on FirebaseAuthException catch (e) {
        if (e.code != 'email-already-in-use') rethrow;
        try {
          // A half-finished earlier sync: the stored password signs in.
          final signed = await auth.signInWithEmailAndPassword(
            email: email,
            password: c.password,
          );
          uid = signed.user!.uid;
        } on FirebaseAuthException catch (e2) {
          if (!_isWrongCredential(e2)) rethrow;
          // The ID belongs to another account: pick a fresh random ID.
          final prefix = c.parentLoginId.substring(0, 3);
          final newId = generateParentId(prefix);
          await _write(_creds(schoolId).doc(c.studentId).update({
            'parentLoginId': newId,
            'updatedAt': FieldValue.serverTimestamp(),
          }));
          c = c.copyWith(parentLoginId: newId);
        }
      }
    }
    if (uid == null) throw const AppAuthException('err_parent_create_failed');

    await _activate(schoolId, uid, c, updatedBy);
    await auth.signOut();
  }

  /// Writes the parent's /users profile, links the student and marks the
  /// credential active.
  Future<void> _activate(
    String schoolId,
    String uid,
    ParentCredentialModel c,
    String updatedBy,
  ) async {
    final userRef = FirestorePaths.user(uid);
    final profile = UserModel(
      uid: uid,
      email: emailFor(c.parentLoginId),
      name: 'Parent of ${c.studentName}',
      role: UserRole.parent,
      schoolId: schoolId,
      linkedStudentIds: [c.studentId],
      isActive: true,
      loginId: c.parentLoginId,
      createdAt: DateTime.now(),
    );
    try {
      await _write(userRef.set(profile.toFirestore()));
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
      // The profile already exists (retry): only add this student.
      await _write(userRef.update({
        'linkedStudentIds': FieldValue.arrayUnion([c.studentId]),
      }));
    }

    final batch = _db.batch();
    batch.update(FirestorePaths.students(schoolId).doc(c.studentId),
        {'linkedParentUserId': uid});
    batch.update(_creds(schoolId).doc(c.studentId), {
      'parentLoginId': c.parentLoginId,
      'status': ParentCredentialStatus.active,
      'linkedUid': uid,
      'errorMessage': FieldValue.delete(),
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': updatedBy,
    });
    await _write(batch.commit());
  }

  /// Returns true when attached, false when the main login is not ready yet.
  Future<bool> _attachSibling(
    String schoolId,
    ParentCredentialModel c,
    String updatedBy,
  ) async {
    final siblingSnap = await _creds(schoolId).doc(c.shareWithStudentId).get();
    if (!siblingSnap.exists) {
      throw const AppAuthException('err_parent_create_failed');
    }
    final sibling = ParentCredentialModel.fromFirestore(siblingSnap);

    if (sibling.status == ParentCredentialStatus.error) {
      throw const AppAuthException('err_parent_create_failed');
    }
    final uid = sibling.linkedUid;
    if (sibling.status != ParentCredentialStatus.active ||
        uid == null ||
        uid.isEmpty) {
      return false; // wait until the main login is active
    }

    await _write(FirestorePaths.user(uid).update({
      'linkedStudentIds': FieldValue.arrayUnion([c.studentId]),
    }));
    final batch = _db.batch();
    batch.update(FirestorePaths.students(schoolId).doc(c.studentId),
        {'linkedParentUserId': uid});
    batch.update(_creds(schoolId).doc(c.studentId), {
      'parentLoginId': sibling.parentLoginId,
      'password': sibling.password,
      'status': ParentCredentialStatus.active,
      'linkedUid': uid,
      'shareWithStudentId': FieldValue.delete(),
      'errorMessage': FieldValue.delete(),
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': updatedBy,
    });
    await _write(batch.commit());
    return true;
  }

  Future<void> _markError(String schoolId, String studentId, String key) async {
    try {
      await _creds(schoolId).doc(studentId).update({
        'status': ParentCredentialStatus.error,
        'errorMessage': key,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  /// Puts a failed credential back to 'pending' so the next sync retries it.
  Future<void> retry(String schoolId, String studentId) async {
    try {
      await _creds(schoolId).doc(studentId).update({
        'status': ParentCredentialStatus.pending,
        'errorMessage': FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  // ---------------------------------------------------------------------
  // Changing credentials
  // ---------------------------------------------------------------------
  Future<ParentCredentialModel> _load(String schoolId, String studentId) async {
    final snap = await _creds(schoolId).doc(studentId).get();
    if (!snap.exists) throw const AppAuthException('err_unknown');
    return ParentCredentialModel.fromFirestore(snap);
  }

  /// Changes the password. Still 'pending': just edits the document (works
  /// offline). Already 'active': needs internet; signs in with the stored
  /// password on the second app and updates the real account.
  Future<void> changePassword({
    required String schoolId,
    required String studentId,
    required String newPassword,
    required String updatedBy,
  }) async {
    try {
      if (newPassword.length < 6 || newPassword.length > 32) {
        throw const AppAuthException('err_password_short');
      }
      final c = await _load(schoolId, studentId);

      if (c.status != ParentCredentialStatus.active) {
        await _write(_creds(schoolId).doc(studentId).update({
          'password': newPassword,
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedBy': updatedBy,
        }));
        return;
      }
      if (!await _isOnline()) throw const AppAuthException('err_network');

      final auth = await _secondaryAuth();
      try {
        final signed = await auth.signInWithEmailAndPassword(
          email: emailFor(c.parentLoginId),
          password: c.password,
        );
        await signed.user!.updatePassword(newPassword);
      } on FirebaseAuthException catch (e) {
        if (_isWrongCredential(e)) {
          throw const AppAuthException('err_parent_password_mismatch');
        }
        rethrow;
      } finally {
        try {
          await auth.signOut();
        } catch (_) {}
      }

      // Every student sharing this login gets the new password.
      final uid = c.linkedUid;
      final batch = _db.batch();
      if (uid != null && uid.isNotEmpty) {
        final shared = await _creds(schoolId).where('linkedUid', isEqualTo: uid).get();
        for (final d in shared.docs) {
          batch.update(d.reference, {
            'password': newPassword,
            'updatedAt': FieldValue.serverTimestamp(),
            'updatedBy': updatedBy,
          });
        }
      } else {
        batch.update(_creds(schoolId).doc(studentId), {
          'password': newPassword,
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedBy': updatedBy,
        });
      }
      await _write(batch.commit());
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  Future<String> regeneratePassword({
    required String schoolId,
    required String studentId,
    required String updatedBy,
  }) async {
    final fresh = generatePassword();
    await changePassword(
      schoolId: schoolId,
      studentId: studentId,
      newPassword: fresh,
      updatedBy: updatedBy,
    );
    return fresh;
  }

  /// Changes the Parent ID. The new ID must keep the institution prefix.
  /// Active logins: Firebase cannot rename a placeholder email, so a NEW
  /// account is created, the data is moved, and the old account is deleted.
  /// The parent is logged out and must use the new ID.
  Future<void> changeParentId({
    required String schoolId,
    required String studentId,
    required String newParentId,
    required String updatedBy,
  }) async {
    try {
      final c = await _load(schoolId, studentId);
      final prefix = c.parentLoginId.substring(0, 3).toUpperCase();
      final newId = newParentId.trim().toUpperCase();
      if (!RegExp('^$prefix[A-Z0-9]{3,12}\$').hasMatch(newId)) {
        throw const AppAuthException('err_parent_id_format');
      }
      if (newId == c.parentLoginId.toUpperCase()) return;

      if (c.status != ParentCredentialStatus.active) {
        await _write(_creds(schoolId).doc(studentId).update({
          'parentLoginId': newId,
          'status': ParentCredentialStatus.pending,
          'errorMessage': FieldValue.delete(),
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedBy': updatedBy,
        }));
        return;
      }
      if (!await _isOnline()) throw const AppAuthException('err_network');
      final oldUid = c.linkedUid;
      if (oldUid == null || oldUid.isEmpty) {
        throw const AppAuthException('err_unknown');
      }

      final auth = await _secondaryAuth();
      try {
        // 1) New Auth account (same password).
        String newUid;
        try {
          final created = await auth.createUserWithEmailAndPassword(
            email: emailFor(newId),
            password: c.password,
          );
          newUid = created.user!.uid;
        } on FirebaseAuthException catch (e) {
          if (e.code != 'email-already-in-use') rethrow;
          try {
            // Our own half-finished earlier attempt signs in with this password.
            final signed = await auth.signInWithEmailAndPassword(
              email: emailFor(newId),
              password: c.password,
            );
            newUid = signed.user!.uid;
          } on FirebaseAuthException {
            throw const AppAuthException('err_parent_id_taken');
          }
        }

        // 2) Every student that shares this login moves to the new account.
        final shared =
            await _creds(schoolId).where('linkedUid', isEqualTo: oldUid).get();
        final studentIds = shared.docs.map((d) => d.id).toList();
        if (!studentIds.contains(studentId)) studentIds.add(studentId);

        final batch = _db.batch();
        batch.set(
          FirestorePaths.user(newUid),
          UserModel(
            uid: newUid,
            email: emailFor(newId),
            name: 'Parent of ${c.studentName}',
            role: UserRole.parent,
            schoolId: schoolId,
            linkedStudentIds: studentIds,
            isActive: true,
            loginId: newId,
            createdAt: DateTime.now(),
          ).toFirestore(),
        );
        for (final id in studentIds) {
          batch.update(FirestorePaths.students(schoolId).doc(id),
              {'linkedParentUserId': newUid});
          batch.update(_creds(schoolId).doc(id), {
            'parentLoginId': newId,
            'linkedUid': newUid,
            'updatedAt': FieldValue.serverTimestamp(),
            'updatedBy': updatedBy,
          });
        }
        batch.delete(FirestorePaths.user(oldUid));
        await _write(batch.commit());

        // 3) Delete the old Auth account (best effort).
        try {
          final old = await auth.signInWithEmailAndPassword(
            email: emailFor(c.parentLoginId),
            password: c.password,
          );
          await old.user!.delete();
        } catch (_) {}
      } finally {
        try {
          await auth.signOut();
        } catch (_) {}
      }
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// "Use same login as a sibling": this student's credential becomes a copy
  /// of the sibling's login at the next sync. Only for students that do not
  /// have their own ACTIVE login yet.
  Future<void> linkSibling({
    required String schoolId,
    required String studentId,
    required String siblingStudentId,
    required String updatedBy,
  }) async {
    try {
      if (studentId == siblingStudentId) {
        throw const AppAuthException('err_unknown');
      }
      final c = await _load(schoolId, studentId);
      if (c.status == ParentCredentialStatus.active) {
        throw const AppAuthException('err_parent_link_active');
      }
      await _write(_creds(schoolId).doc(studentId).update({
        'shareWithStudentId': siblingStudentId,
        'status': ParentCredentialStatus.pending,
        'errorMessage': FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': updatedBy,
      }));
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }
}
