import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/school_stats_model.dart';
import '../models/stats_monthly_model.dart';
import '../models/student_summary_model.dart';
import '../models/fee_model.dart';
import '../models/class_model.dart';

/// Efficient dashboard data fetching using counter documents.
/// Never scans hundreds of fee or attendance documents.
class DashboardService {
  final FirebaseFirestore _db;

  DashboardService({FirebaseFirestore? db})
      : _db = db ?? FirebaseFirestore.instance;

  // ---------- Dashboard Data ----------

  /// Reads stats/current (1 read) for the dashboard cards.
  Stream<SchoolStatsModel> watchCurrentStats(String schoolId) {
    return _db
        .collection('schools')
        .doc(schoolId)
        .collection('stats')
        .doc(SchoolStatsModel.docId)
        .snapshots()
        .map((doc) => doc.exists
            ? SchoolStatsModel.fromFirestore(doc, schoolId)
            : SchoolStatsModel(schoolId: schoolId));
  }

  /// Reads the current month's stats_monthly for "fees collected this month".
  Future<StatsMonthlyModel?> getCurrentMonthStats(String schoolId) async {
    final monthKey = SchoolStatsModel.currentMonthKey();
    final doc = await _db
        .collection('schools')
        .doc(schoolId)
        .collection('stats_monthly')
        .doc(monthKey)
        .get();
    return doc.exists ? StatsMonthlyModel.fromFirestore(doc) : null;
  }

  /// Last 10 payments (ordered by paidAt desc).
  Future<List<FeeModel>> getRecentPayments(String schoolId) async {
    final snap = await _db
        .collection('schools')
        .doc(schoolId)
        .collection('fees')
        .where('status', whereIn: ['paid', 'partial'])
        .orderBy('paidAt', descending: true)
        .limit(10)
        .get();
    return snap.docs.map((d) => FeeModel.fromFirestore(d)).toList();
  }

  /// Count students with dues (for the "fees pending" card).
  Future<int> countStudentsWithDues(String schoolId) async {
    final snap = await _db
        .collection('schools')
        .doc(schoolId)
        .collection('student_summaries')
        .where('feesDue', isGreaterThan: 0)
        .count()
        .get();
    return snap.count ?? 0;
  }

  /// Get all classes (cached list for attendance status display).
  Future<List<ClassModel>> getClasses(String schoolId) async {
    final snap = await _db
        .collection('schools')
        .doc(schoolId)
        .collection('classes')
        .orderBy('displayOrder')
        .get();
    return snap.docs.map((d) => ClassModel.fromFirestore(d)).toList();
  }

  /// For teacher dashboard: get classes assigned to this teacher.
  Future<List<ClassModel>> getTeacherClasses(
      String schoolId, String teacherId) async {
    final snap = await _db
        .collection('schools')
        .doc(schoolId)
        .collection('classes')
        .where('teacherId', isEqualTo: teacherId)
        .orderBy('displayOrder')
        .get();
    return snap.docs.map((d) => ClassModel.fromFirestore(d)).toList();
  }

  /// Check if attendance is marked for a class today.
  Future<bool> isAttendanceMarkedToday(
      String schoolId, String classId) async {
    final today = SchoolStatsModel.todayKey();
    final doc = await _db
        .collection('schools')
        .doc(schoolId)
        .collection('attendance')
        .doc('${classId}_$today')
        .get();
    return doc.exists;
  }

  // ---------- Reports ----------

  /// Last 12 months of stats_monthly (12 reads max).
  Future<List<StatsMonthlyModel>> getLast12MonthsStats(String schoolId) async {
    final now = DateTime.now();
    final months = <String>[];
    for (int i = 0; i < 12; i++) {
      final month = DateTime(now.year, now.month - i, 1);
      months.add(
          '${month.year}-${month.month.toString().padLeft(2, '0')}');
    }

    final results = <StatsMonthlyModel>[];
    for (final monthKey in months) {
      final doc = await _db
          .collection('schools')
          .doc(schoolId)
          .collection('stats_monthly')
          .doc(monthKey)
          .get();
      if (doc.exists) {
        results.add(StatsMonthlyModel.fromFirestore(doc));
      } else {
        // Month before app usage - return empty
        results.add(StatsMonthlyModel(monthKey: monthKey));
      }
    }
    return results.reversed.toList(); // oldest to newest
  }

  /// Get student summaries for attendance/student reports (on demand).
  Future<List<StudentSummaryModel>> getStudentSummaries(
      String schoolId) async {
    final snap = await _db
        .collection('schools')
        .doc(schoolId)
        .collection('student_summaries')
        .where('isActive', isEqualTo: true)
        .get();
    return snap.docs.map((d) => StudentSummaryModel.fromFirestore(d)).toList();
  }

  /// Get unpaid/partial fees for aging report.
  Future<List<FeeModel>> getUnpaidFees(String schoolId) async {
    final snap = await _db
        .collection('schools')
        .doc(schoolId)
        .collection('fees')
        .where('status', whereIn: ['unpaid', 'partial'])
        .orderBy('month', descending: true)
        .get();
    return snap.docs.map((d) => FeeModel.fromFirestore(d)).toList();
  }

  /// Daily attendance for a class in a specific month (on demand, max 31 docs).
  Future<Map<String, int>> getClassMonthlyAttendance(
      String schoolId, String classId, String monthKey) async {
    // monthKey: YYYY-MM
    final snap = await _db
        .collection('schools')
        .doc(schoolId)
        .collection('attendance')
        .where('classId', isEqualTo: classId)
        .where('date',
            isGreaterThanOrEqualTo: '$monthKey-01',
            isLessThan:
                '${monthKey.split('-')[0]}-${(int.parse(monthKey.split('-')[1]) + 1).toString().padLeft(2, '0')}-01')
        .get();

    final dailyCounts = <String, int>{}; // date -> present count
    for (final doc in snap.docs) {
      final data = doc.data();
      final date = data['date'] as String? ?? '';
      final statuses = Map<String, String>.from(data['statuses'] ?? {});
      final present =
          statuses.values.where((s) => s == 'present').length;
      dailyCounts[date] = present;
    }
    return dailyCounts;
  }
}
