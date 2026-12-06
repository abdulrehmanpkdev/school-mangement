import 'dart:async';
import 'dart:io' show Platform;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../app/firestore_paths.dart';
import '../models/school_model.dart';
import '../models/school_stats_model.dart';
import '../models/user_model.dart';
import '../utils/password_generator.dart';
import '../utils/phone_utils.dart';

/// An error whose message is a translation key, so it is shown in the
/// user's language (English / Urdu).
class AppAuthException implements Exception {
  final String messageKey;
  const AppAuthException(this.messageKey);

  String get message => messageKey.tr();

  @override
  String toString() => message;
}

/// Values collected by the institution setup screen.
class InstitutionSetupData {
  final String name;
  final String institutionType;
  final String address;
  final String city;
  final String phone;
  final String ownerName;
  final int academicYearStartMonth; // 1 or 4
  final String gradingSystem; // matric | olevel | custom

  const InstitutionSetupData({
    required this.name,
    required this.institutionType,
    required this.address,
    required this.city,
    required this.phone,
    required this.ownerName,
    required this.academicYearStartMonth,
    required this.gradingSystem,
  });
}

/// Login details of a newly created teacher/staff account. Shown ONCE on
/// screen; the password is never stored anywhere.
class TeamCredentials {
  final String uid;
  final String name;
  final String email;
  final String password;
  final String? phone;

  const TeamCredentials({
    required this.uid,
    required this.name,
    required this.email,
    required this.password,
    this.phone,
  });
}

class AuthService {
  AuthService({FirebaseAuth? auth, FirebaseFirestore? firestore})
      : _auth = auth ?? FirebaseAuth.instance,
        _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;

  static const String _secondaryAppName = 'teamCreator';

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  User? get currentUser => _auth.currentUser;

  // ---------------------------------------------------------------------
  // Error mapping
  // ---------------------------------------------------------------------
  static AppAuthException mapError(Object e) {
    if (e is AppAuthException) return e;
    if (e is TimeoutException) return const AppAuthException('err_network');
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'invalid-email':
          return const AppAuthException('err_invalid_email');
        case 'wrong-password':
        case 'invalid-credential':
        case 'invalid-login-credentials':
          return const AppAuthException('err_wrong_credentials');
        case 'user-not-found':
          return const AppAuthException('err_user_not_found');
        case 'email-already-in-use':
          return const AppAuthException('err_email_in_use');
        case 'weak-password':
          return const AppAuthException('err_weak_password');
        case 'network-request-failed':
          return const AppAuthException('err_network');
        case 'too-many-requests':
          return const AppAuthException('err_too_many');
        case 'user-disabled':
          return const AppAuthException('err_disabled');
        default:
          return const AppAuthException('err_unknown');
      }
    }
    if (e is FirebaseException) {
      switch (e.code) {
        case 'permission-denied':
          return const AppAuthException('err_permission');
        case 'unavailable':
        case 'network-request-failed':
          return const AppAuthException('err_network');
        case 'failed-precondition':
          return const AppAuthException('err_index');
        case 'resource-exhausted':
          return const AppAuthException('err_quota');
        default:
          return const AppAuthException('err_unknown');
      }
    }
    return const AppAuthException('err_unknown');
  }

  // ---------------------------------------------------------------------
  // Sign in / out / register
  // ---------------------------------------------------------------------
  Future<void> signIn({required String email, required String password}) async {
    try {
      final cred = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = cred.user;
      if (user != null) {
        try {
          final snap = await FirestorePaths.user(user.uid).get();
          final active = snap.data()?['isActive'] as bool? ?? true;
          if (snap.exists && !active) {
            await _auth.signOut();
            throw const AppAuthException('err_disabled');
          }
        } on AppAuthException {
          rethrow;
        } catch (_) {
          // Offline / cache miss: AuthProvider re-checks isActive from the
          // live profile and the router sends disabled users to a lock screen.
        }
      }
    } catch (e) {
      throw mapError(e);
    }
  }

  /// Creates the Firebase Auth user for a new institution owner. The
  /// institution itself is created next by [setupInstitution].
  Future<void> registerOwner({
    required String name,
    required String email,
    required String password,
  }) async {
    try {
      final cred = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      await cred.user?.updateDisplayName(name.trim());
    } catch (e) {
      throw mapError(e);
    }
  }

  Future<void> sendPasswordReset(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } catch (e) {
      throw mapError(e);
    }
  }

  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } catch (e) {
      throw mapError(e);
    }
  }

  Future<UserModel?> getUserProfile(String uid) async {
    try {
      final snap = await FirestorePaths.user(uid).get();
      return snap.exists ? UserModel.fromFirestore(snap) : null;
    } catch (e) {
      throw mapError(e);
    }
  }

  // ---------------------------------------------------------------------
  // Institution setup (needs internet: claims a unique Parent ID prefix)
  // ---------------------------------------------------------------------
  Future<void> setupInstitution(InstitutionSetupData data) async {
    final user = _auth.currentUser;
    if (user == null) throw const AppAuthException('err_not_signed_in');
    final uid = user.uid; // schoolId == the owner's uid

    final phone = PhoneUtils.normalizeAny(data.phone);
    if (phone == null) throw const AppAuthException('err_invalid_phone');

    try {
      for (var attempt = 0; attempt < 6; attempt++) {
        final prefix = PasswordGenerator.randomLetters(3);
        final prefixRef = FirestorePaths.parentPrefix(prefix);

        // Server read on purpose: a cached "not found" must not count.
        final existing =
            await prefixRef.get(const GetOptions(source: Source.server));
        if (existing.exists) continue;

        final now = DateTime.now();
        final school = SchoolModel(
          id: uid,
          name: data.name.trim(),
          institutionType: data.institutionType,
          address: data.address.trim(),
          city: data.city.trim(),
          phone: phone,
          ownerName: data.ownerName.trim(),
          parentIdPrefix: prefix,
          academicYearStartMonth: data.academicYearStartMonth,
          subscriptionStatus: 'trial',
          activeUntil: now.add(const Duration(days: 30)),
          gradingSystem: data.gradingSystem,
          feeDueDay: 10,
          createdAt: now,
        );
        final profile = UserModel(
          uid: uid,
          email: user.email,
          name: data.ownerName.trim(),
          role: UserRole.owner,
          schoolId: uid,
          isActive: true,
          createdAt: now,
        );
        final stats = SchoolStatsModel(
          schoolId: uid,
          todayDateKey: SchoolStatsModel.todayKey(now),
          monthKey: SchoolStatsModel.currentMonthKey(now),
        );

        final batch = _db.batch()
          ..set(FirestorePaths.school(uid), school.toFirestore())
          ..set(prefixRef, {
            'schoolId': uid,
            'createdAt': FieldValue.serverTimestamp(),
          })
          ..set(FirestorePaths.user(uid), profile.toFirestore())
          ..set(FirestorePaths.stats(uid), stats.toFirestore());

        try {
          await batch.commit().timeout(const Duration(seconds: 25));
          return;
        } on FirebaseException catch (e) {
          // Someone claimed the same prefix a moment ago: try another one.
          if (e.code == 'permission-denied' && attempt < 5) continue;
          rethrow;
        }
      }
      throw const AppAuthException('err_setup_prefix');
    } catch (e) {
      throw mapError(e);
    }
  }

  // ---------------------------------------------------------------------
  // Team accounts (teacher / staff), created by the owner
  // ---------------------------------------------------------------------
  Future<FirebaseApp> _secondaryApp() async {
    try {
      return Firebase.app(_secondaryAppName);
    } catch (_) {
      return Firebase.initializeApp(
        name: _secondaryAppName,
        options: Firebase.app().options,
      );
    }
  }

  /// Creates a teacher/staff login WITHOUT signing the owner out, by using a
  /// second Firebase app instance. Needs internet. The generated password is
  /// returned once and is not stored anywhere.
  Future<TeamCredentials> createTeamMember({
    required String schoolId,
    required String name,
    required String email,
    required String role, // teacher | staff
    String? phone,
    List<String> assignedClassIds = const [],
  }) async {
    final password = PasswordGenerator.generate();
    final normalizedPhone = PhoneUtils.normalizeMobile(phone);

    FirebaseAuth? secondAuth;
    try {
      final app = await _secondaryApp();
      secondAuth = FirebaseAuth.instanceFor(app: app);

      final cred = await secondAuth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final newUser = cred.user!;
      await newUser.updateDisplayName(name.trim());

      final profile = UserModel(
        uid: newUser.uid,
        email: email.trim(),
        phone: normalizedPhone,
        name: name.trim(),
        role: role,
        schoolId: schoolId,
        assignedClassIds: role == UserRole.teacher ? assignedClassIds : const [],
        isActive: true,
        createdAt: DateTime.now(),
      );

      // Written with the OWNER's session (primary app), allowed by the rules.
      try {
        await FirestorePaths.user(newUser.uid).set(profile.toFirestore());
      } catch (_) {
        // The Auth account exists but the profile failed. Retry once.
        try {
          await FirestorePaths.user(newUser.uid).set(profile.toFirestore());
        } catch (_) {
          throw const AppAuthException('err_team_profile_failed');
        }
      }

      return TeamCredentials(
        uid: newUser.uid,
        name: name.trim(),
        email: email.trim(),
        password: password,
        phone: normalizedPhone,
      );
    } on AppAuthException {
      rethrow;
    } on FirebaseAuthException catch (e) {
      throw mapError(e);
    } on FirebaseException catch (e) {
      throw mapError(e);
    } catch (e) {
      // The second Firebase app may be unsupported on some desktop builds.
      if (!kIsWeb && Platform.isWindows) {
        throw const AppAuthException('err_team_windows');
      }
      throw mapError(e);
    } finally {
      try {
        await secondAuth?.signOut();
      } catch (_) {}
    }
  }
}
