import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

/// Firestore path (ONE document per institution):
///   /schools/{schoolId}/stats/current
///
/// The owner/admin dashboard reads only this document (1 read) instead of
/// scanning hundreds of student, fee and attendance records.
///
/// Keep it accurate by updating it with FieldValue.increment inside the
/// SAME WriteBatch as the change that affects it (see [increments]).
class SchoolStatsModel {
  final String schoolId;

  // ---- People ----
  final int totalStudents;
  final int activeStudents;
  final int totalStaff;

  // ---- Attendance (today) ----
  /// yyyy-MM-dd the today* counters belong to. If it isn't today's date,
  /// treat presentToday/absentToday as 0 (see [isTodayCurrent]).
  final String todayDateKey;
  final int presentToday;
  final int absentToday;

  // ---- Fees (current month) ----
  /// yyyy-MM the month* counters belong to.
  final String monthKey;
  final double feesCollectedThisMonth; // PKR
  final double feesDueTotal; // PKR outstanding across all students

  final DateTime? updatedAt;

  const SchoolStatsModel({
    required this.schoolId,
    this.totalStudents = 0,
    this.activeStudents = 0,
    this.totalStaff = 0,
    this.todayDateKey = '',
    this.presentToday = 0,
    this.absentToday = 0,
    this.monthKey = '',
    this.feesCollectedThisMonth = 0,
    this.feesDueTotal = 0,
    this.updatedAt,
  });

  static const String docId = 'current';

  static String docPath(String schoolId) => 'schools/$schoolId/stats/$docId';

  static DocumentReference<Map<String, dynamic>> ref(String schoolId) =>
      FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolId)
          .collection('stats')
          .doc(docId);

  // ---------- Date helpers ----------
  static String todayKey([DateTime? now]) =>
      DateFormat('yyyy-MM-dd').format(now ?? DateTime.now());

  static String currentMonthKey([DateTime? now]) =>
      DateFormat('yyyy-MM').format(now ?? DateTime.now());

  bool get isTodayCurrent => todayDateKey == todayKey();
  bool get isMonthCurrent => monthKey == currentMonthKey();

  /// Values safe to show on the dashboard (auto-zero when stale).
  int get presentTodayShown => isTodayCurrent ? presentToday : 0;
  int get absentTodayShown => isTodayCurrent ? absentToday : 0;
  double get feesCollectedShown => isMonthCurrent ? feesCollectedThisMonth : 0;

  // ---------- Formatting ----------
  static String pkr(num amount) =>
      'PKR ${NumberFormat('#,##0', 'en_US').format(amount)}';

  String get feesCollectedLabel => pkr(feesCollectedShown);
  String get feesDueLabel => pkr(feesDueTotal);

  // ---------- Increment helpers (use inside a WriteBatch) ----------
  /// Build an update map of atomic increments. Only non-zero values are
  /// included. Apply with: batch.set(ref, map, SetOptions(merge: true));
  ///
  /// Enrol a student:      increments(students: 1, activeStudents: 1)
  /// Record a payment:     increments(collected: 5000, dueChange: -5000,
  ///                                  monthKey: '2026-09')
  /// Generate monthly fee: increments(dueChange: 5000)
  static Map<String, dynamic> increments({
    int students = 0,
    int activeStudents = 0,
    int staff = 0,
    double collected = 0,
    double dueChange = 0,
    String? monthKey,
  }) {
    return {
      if (students != 0) 'totalStudents': FieldValue.increment(students),
      if (activeStudents != 0)
        'activeStudents': FieldValue.increment(activeStudents),
      if (staff != 0) 'totalStaff': FieldValue.increment(staff),
      if (collected != 0)
        'feesCollectedThisMonth': FieldValue.increment(collected),
      if (dueChange != 0) 'feesDueTotal': FieldValue.increment(dueChange),
      if (monthKey != null) 'monthKey': monthKey,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// Attendance counters for today. If the stored day is old, reset first
  /// (call [resetToday] in a transaction/batch when todayDateKey != today).
  static Map<String, dynamic> attendanceIncrements({
    required String dateKey,
    int presentChange = 0,
    int absentChange = 0,
  }) {
    return {
      'todayDateKey': dateKey,
      if (presentChange != 0) 'presentToday': FieldValue.increment(presentChange),
      if (absentChange != 0) 'absentToday': FieldValue.increment(absentChange),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// Use when the stored todayDateKey is not today: overwrite with fresh
  /// values instead of incrementing stale ones.
  static Map<String, dynamic> resetToday({
    required String dateKey,
    required int present,
    required int absent,
  }) {
    return {
      'todayDateKey': dateKey,
      'presentToday': present,
      'absentToday': absent,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// Use at the first fee action of a new month: overwrite monthly totals.
  static Map<String, dynamic> resetMonth({required String monthKey}) {
    return {
      'monthKey': monthKey,
      'feesCollectedThisMonth': 0,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  // ---------- Serialization ----------
  static DateTime? _toDate(dynamic v) {
    if (v == null) return null;
    if (v is Timestamp) return v.toDate();
    if (v is DateTime) return v;
    if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
    if (v is String) return DateTime.tryParse(v);
    return null;
  }

  factory SchoolStatsModel.fromJson(Map<String, dynamic> json) {
    return SchoolStatsModel(
      schoolId: json['schoolId'] as String? ?? '',
      totalStudents: (json['totalStudents'] as num?)?.toInt() ?? 0,
      activeStudents: (json['activeStudents'] as num?)?.toInt() ?? 0,
      totalStaff: (json['totalStaff'] as num?)?.toInt() ?? 0,
      todayDateKey: json['todayDateKey'] as String? ?? '',
      presentToday: (json['presentToday'] as num?)?.toInt() ?? 0,
      absentToday: (json['absentToday'] as num?)?.toInt() ?? 0,
      monthKey: json['monthKey'] as String? ?? '',
      feesCollectedThisMonth:
          (json['feesCollectedThisMonth'] as num?)?.toDouble() ?? 0,
      feesDueTotal: (json['feesDueTotal'] as num?)?.toDouble() ?? 0,
      updatedAt: _toDate(json['updatedAt']),
    );
  }

  Map<String, dynamic> toJson() => {
        'schoolId': schoolId,
        'totalStudents': totalStudents,
        'activeStudents': activeStudents,
        'totalStaff': totalStaff,
        'todayDateKey': todayDateKey,
        'presentToday': presentToday,
        'absentToday': absentToday,
        'monthKey': monthKey,
        'feesCollectedThisMonth': feesCollectedThisMonth,
        'feesDueTotal': feesDueTotal,
        'updatedAt': updatedAt?.toIso8601String(),
      };

  factory SchoolStatsModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
    String schoolId,
  ) {
    final data = doc.data() ?? <String, dynamic>{};
    return SchoolStatsModel.fromJson({...data, 'schoolId': schoolId});
  }

  /// Only used to create the initial document when a school is set up.
  Map<String, dynamic> toFirestore() => {
        'schoolId': schoolId,
        'totalStudents': totalStudents,
        'activeStudents': activeStudents,
        'totalStaff': totalStaff,
        'todayDateKey': todayDateKey,
        'presentToday': presentToday,
        'absentToday': absentToday,
        'monthKey': monthKey,
        'feesCollectedThisMonth': feesCollectedThisMonth,
        'feesDueTotal': feesDueTotal,
        'updatedAt': FieldValue.serverTimestamp(),
      };
}
