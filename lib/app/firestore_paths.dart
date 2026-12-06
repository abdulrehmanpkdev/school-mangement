import 'package:cloud_firestore/cloud_firestore.dart';

/// Single source of truth for the (optimized) Firestore layout.
/// All services should use these helpers instead of hand-typing paths.
///
///   /users/{uid}
///   /parent_prefixes/{ABC}   (prefix claim, created at setup)
///   /schools/{schoolId}
///   /schools/{schoolId}/students/{studentId}
///   /schools/{schoolId}/student_summaries/{studentId}   <- parent reads this
///   /schools/{schoolId}/stats/current                    <- dashboard reads this
///   /schools/{schoolId}/stats_monthly/{YYYY-MM}          <- chart aggregates
///   /schools/{schoolId}/classes/{classId}                (has workingDays)
///   /schools/{schoolId}/attendance/{YYYY-MM-DD}_{classId}  (1 doc/class/day)
///   /schools/{schoolId}/fees/{feeId}                     (has studentId, month)
///   /schools/{schoolId}/exams/{examId}
///   /schools/{schoolId}/results/{resultId}               (has studentId)
///   /schools/{schoolId}/staff/{staffId}
///   /schools/{schoolId}/salaries/{salaryId}
///   /schools/{schoolId}/notifications_log/{logId}        (IDs only, no text)
///   /schools/{schoolId}/parent_credentials/{studentId}   <- owner/teacher only (Module 4A)
class FirestorePaths {
  FirestorePaths._();

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  static CollectionReference<Map<String, dynamic>> get users =>
      _db.collection('users');

  static DocumentReference<Map<String, dynamic>> user(String uid) =>
      users.doc(uid);

  /// /parent_prefixes/{ABC}: claims a 3-letter Parent ID prefix so two
  /// institutions can never share one (doc id = prefix, created at setup).
  static CollectionReference<Map<String, dynamic>> get parentPrefixes =>
      _db.collection('parent_prefixes');

  static DocumentReference<Map<String, dynamic>> parentPrefix(String prefix) =>
      parentPrefixes.doc(prefix);

  static CollectionReference<Map<String, dynamic>> get schools =>
      _db.collection('schools');

  static DocumentReference<Map<String, dynamic>> school(String schoolId) =>
      schools.doc(schoolId);

  static CollectionReference<Map<String, dynamic>> _sub(
          String schoolId, String name) =>
      school(schoolId).collection(name);

  static CollectionReference<Map<String, dynamic>> students(String schoolId) =>
      _sub(schoolId, 'students');

  static CollectionReference<Map<String, dynamic>> studentSummaries(
          String schoolId) =>
      _sub(schoolId, 'student_summaries');

  static DocumentReference<Map<String, dynamic>> studentSummary(
          String schoolId, String studentId) =>
      studentSummaries(schoolId).doc(studentId);

  static DocumentReference<Map<String, dynamic>> stats(String schoolId) =>
      _sub(schoolId, 'stats').doc('current');

  static CollectionReference<Map<String, dynamic>> statsMonthly(
          String schoolId) =>
      _sub(schoolId, 'stats_monthly');

  /// monthKey = "YYYY-MM"
  static DocumentReference<Map<String, dynamic>> statsMonthlyDoc(
          String schoolId, String monthKey) =>
      statsMonthly(schoolId).doc(monthKey);

  static CollectionReference<Map<String, dynamic>> classes(String schoolId) =>
      _sub(schoolId, 'classes');

  static CollectionReference<Map<String, dynamic>> attendance(
          String schoolId) =>
      _sub(schoolId, 'attendance');

  static CollectionReference<Map<String, dynamic>> fees(String schoolId) =>
      _sub(schoolId, 'fees');

  static CollectionReference<Map<String, dynamic>> exams(String schoolId) =>
      _sub(schoolId, 'exams');

  static CollectionReference<Map<String, dynamic>> results(String schoolId) =>
      _sub(schoolId, 'results');

  static CollectionReference<Map<String, dynamic>> staff(String schoolId) =>
      _sub(schoolId, 'staff');

  static CollectionReference<Map<String, dynamic>> salaries(String schoolId) =>
      _sub(schoolId, 'salaries');

  /// Parent Login ID + password per student. Readable by owner/teacher only.
  static CollectionReference<Map<String, dynamic>> parentCredentials(
          String schoolId) =>
      _sub(schoolId, 'parent_credentials');

  static CollectionReference<Map<String, dynamic>> notificationsLog(
          String schoolId) =>
      _sub(schoolId, 'notifications_log');
}
