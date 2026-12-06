import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import '../app/firestore_paths.dart';
import '../models/school_model.dart';
import '../models/user_model.dart';
import '../services/push_notification_service.dart';
import '../services/parent_credential_service.dart';
import 'school_provider.dart';

/// Where the app is in the sign-in process. The router redirects from this.
enum AuthStatus {
  /// Waiting for Firebase Auth / the profile / the institution document.
  initializing,
  signedOut,

  /// Signed in, but /users/{uid} does not exist yet (new owner).
  needsSetup,
  ready,
  error,
}

/// App-wide auth state: Firebase user + /users/{uid} profile + institution.
/// Uses one snapshot listener on the profile and one on the institution
/// (2 reads at login; later reads are only changed documents).
class AuthProvider extends ChangeNotifier {
  AuthProvider({SchoolProvider? schoolProvider})
      : _schoolProvider = schoolProvider {
    _authSub = FirebaseAuth.instance.authStateChanges().listen(_onAuthChanged);
  }

  final SchoolProvider? _schoolProvider;

  StreamSubscription<User?>? _authSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _profileSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _schoolSub;

  User? _firebaseUser;
  UserModel? _profile;
  SchoolModel? _school;

  bool _authResolved = false;
  bool _profileResolved = false;
  bool _schoolResolved = false;
  bool _hasError = false;
  String? _errorMessage;
  String? _watchedSchoolId;
  String? _tokenRegisteredFor;

  // ------------------------------------------------------------------
  // Public state
  // ------------------------------------------------------------------
  User? get firebaseUser => _firebaseUser;
  UserModel? get profile => _profile;
  UserModel? get currentUser => _profile; // kept for Module 1 compatibility
  SchoolModel? get school => _school;
  String? get errorMessage => _errorMessage;

  AuthStatus get status {
    if (!_authResolved) return AuthStatus.initializing;
    if (_firebaseUser == null) return AuthStatus.signedOut;
    if (_hasError) return AuthStatus.error;
    if (!_profileResolved) return AuthStatus.initializing;
    if (_profile == null) return AuthStatus.needsSetup;
    final sid = _profile!.schoolId;
    if (sid != null && sid.isNotEmpty && !_schoolResolved) {
      return AuthStatus.initializing;
    }
    return AuthStatus.ready;
  }

  bool get isLoading => status == AuthStatus.initializing;
  bool get isLoggedIn => _firebaseUser != null;

  String? get role => _profile?.role;
  String? get schoolId => _profile?.schoolId;
  List<String> get linkedStudentIds => _profile?.linkedStudentIds ?? const [];
  List<String> get assignedClassIds => _profile?.assignedClassIds ?? const [];

  bool get isOwner => role == UserRole.owner;
  bool get isTeacher => role == UserRole.teacher;
  bool get isStaff => role == UserRole.staff;
  bool get isParent => role == UserRole.parent;

  /// Owner: every class. Teacher: only classes in assignedClassIds.
  bool canManageClass(String classId) =>
      isOwner || (isTeacher && assignedClassIds.contains(classId));

  bool get accountDisabled => _profile != null && !_profile!.isActive;

  /// Client-side check only (soft control for v1): the developer changes
  /// subscriptionStatus in the Firebase console, and Firestore rules do not
  /// enforce it. Acceptable for v1.
  bool get subscriptionExpired => _school?.isExpired ?? false;

  String get displayName => (_profile?.name.isNotEmpty ?? false)
      ? _profile!.name
      : (_firebaseUser?.displayName ?? _firebaseUser?.email ?? '');

  // ------------------------------------------------------------------
  // Listeners
  // ------------------------------------------------------------------
  void _resetSubscriptions() {
    _profileSub?.cancel();
    _schoolSub?.cancel();
    _profileSub = null;
    _schoolSub = null;
    _watchedSchoolId = null;
  }

  void _onAuthChanged(User? user) {
    _resetSubscriptions();
    _authResolved = true;
    _firebaseUser = user;
    _profile = null;
    _school = null;
    _profileResolved = false;
    _schoolResolved = false;
    _hasError = false;
    _errorMessage = null;
    _tokenRegisteredFor = null;
    _schoolProvider?.clear();

    if (user != null) {
      _profileSub = FirestorePaths.user(user.uid)
          .snapshots(includeMetadataChanges: true)
          .listen(_onProfile, onError: _onProfileError);
    }
    notifyListeners();
  }

  void _onProfile(DocumentSnapshot<Map<String, dynamic>> snap) {
    if (!snap.exists) {
      // A cache-only "missing" answer is not trustworthy yet: wait for the
      // server snapshot before sending an existing user to setup.
      if (snap.metadata.isFromCache) return;
      final email = _firebaseUser?.email ?? '';
      if (email.endsWith('@${ParentCredentialService.emailDomain}')) {
        // A parent login whose profile is not ready: never send them to the
        // owner setup screen.
        FirebaseAuth.instance.signOut();
        return;
      }
      _profile = null;
      _profileResolved = true;
      _schoolSub?.cancel();
      _schoolSub = null;
      _watchedSchoolId = null;
      _school = null;
      _schoolProvider?.clear();
      notifyListeners();
      return;
    }

    _profile = UserModel.fromFirestore(snap);
    _profileResolved = true;
    _hasError = false;

    final sid = _profile!.schoolId;
    if (sid != null && sid.isNotEmpty) {
      if (_watchedSchoolId != sid) _listenSchool(sid);
    } else {
      _school = null;
      _schoolResolved = true;
    }
    _registerPushTokenOnce();
    notifyListeners();
  }

  void _onProfileError(Object error) {
  _hasError = true;
  _errorMessage = error.toString();
  if (kDebugMode) debugPrint('Profile listener error: $error');
  notifyListeners();
}

  void _listenSchool(String schoolId) {
    _schoolSub?.cancel();
    _watchedSchoolId = schoolId;
    _schoolResolved = false;
    _schoolSub = FirestorePaths.school(schoolId)
        .snapshots(includeMetadataChanges: true)
        .listen((snap) {
      if (!snap.exists && snap.metadata.isFromCache) return;
      _school = snap.exists ? SchoolModel.fromFirestore(snap) : null;
      _schoolResolved = true;
      _schoolProvider?.setSchool(_school);
      notifyListeners();
    }, onError: (Object _) {
      // The app can still work without the institution document.
      _school = null;
      _schoolResolved = true;
      notifyListeners();
    });
  }

  void _registerPushTokenOnce() {
    final uid = _firebaseUser?.uid;
    if (uid == null || _tokenRegisteredFor == uid) return;
    _tokenRegisteredFor = uid;
    // Safe no-op on Windows / web.
    PushNotificationService().registerTokenForCurrentUser();
  }

  /// Re-subscribes after an error (used by the splash screen's Retry).
  void retry() => _onAuthChanged(_firebaseUser);

  Future<void> signOut() async {
    await FirebaseAuth.instance.signOut();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _resetSubscriptions();
    super.dispose();
  }
}
