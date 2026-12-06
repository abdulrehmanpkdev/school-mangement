import 'package:cloud_firestore/cloud_firestore.dart';
import '../app/firestore_paths.dart';
import '../models/student_summary_model.dart';
import '../models/fee_model.dart';
import '../models/result_model.dart';

/// Scoped service for parents: ensures every query uses the studentId filter.
/// Parents only have permission to read documents where they are the linked user.
class ParentService {
  static final ParentService instance = ParentService._();
  ParentService._();

  /// Watch a student summary.
  Stream<StudentSummaryModel?> watchSummary(String schoolId, String studentId) {
    return FirestorePaths.studentSummary(schoolId, studentId)
        .snapshots()
        .map((s) => s.exists ? StudentSummaryModel.fromFirestore(s) : null);
  }

  /// Watch fees for a student, newest first.
  Stream<List<FeeModel>> watchFees(String schoolId, String studentId, {int limit = 24}) {
    return FirestorePaths.fees(schoolId)
        .where('studentId', isEqualTo: studentId)
        .orderBy('month', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map(FeeModel.fromFirestore).toList());
  }

  /// Watch published results for a student, newest exam date first.
  Stream<List<ResultModel>> watchPublishedResults(String schoolId, String studentId, {int limit = 20}) {
    // published results only.
    return FirestorePaths.results(schoolId)
        .where('studentId', isEqualTo: studentId)
        .where('isPublished', isEqualTo: true)
        .orderBy('examDate', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map(ResultModel.fromFirestore).toList());
  }

  /// Update notification preference for the parent user.
  Future<void> updateNotificationPreference(String uid, bool enabled) async {
    await FirestorePaths.user(uid).update({'pushEnabled': enabled});
  }
}
