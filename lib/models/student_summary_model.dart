import 'package:cloud_firestore/cloud_firestore.dart';
import 'attendance_model.dart';

/// ONE small document per student:
///   /schools/{schoolId}/student_summaries/{studentId}
///
/// The Parent portal home screen reads ONLY this document (1 read per child
/// instead of ~20). Fee history and result details load on demand.
///
/// Attendance is stored as counts of NON-present days only, so marking a
/// class touches only the summaries of absent/leave students:
///   percentage = (workingDays - absentDays - leaveDays) / workingDays
/// where workingDays is the counter on the class document
/// (classes/{classId}.workingDays).
///
/// Security rule (Module 2): allow read if resource.data.studentId is in the
/// caller's /users/{uid}.linkedStudentIds; allow write only for owner/teacher
/// of the same school.
class StudentSummaryModel {
  final String studentId; // also the document id
  final String classId;
  final String studentName;
  final String rollNumber;
  final bool isActive;

  // Attendance (non-present counters)
  final int absentDays;
  final int leaveDays;
  final List<String> recentAbsences; // YYYY-MM-DD, newest first, max 30

  // Fees
  final double feesDue; // total outstanding, PKR
  final int pendingFeeMonths;
  final String? lastPaidMonth; // "2026-09"
  final DateTime? lastPaymentAt;

  // Latest published result
  final String? latestExamId;
  final String? latestExamName;
  final double? latestPercentage;
  final String? latestGrade;

  final DateTime? updatedAt;

  static const int maxRecentAbsences = 30;

  const StudentSummaryModel({
    required this.studentId,
    required this.classId,
    required this.studentName,
    this.rollNumber = '',
    this.isActive = true,
    this.absentDays = 0,
    this.leaveDays = 0,
    this.recentAbsences = const [],
    this.feesDue = 0,
    this.pendingFeeMonths = 0,
    this.lastPaidMonth,
    this.lastPaymentAt,
    this.latestExamId,
    this.latestExamName,
    this.latestPercentage,
    this.latestGrade,
    this.updatedAt,
  });

  /// Created when a student is enrolled (same batch as the student doc).
  factory StudentSummaryModel.empty({
    required String studentId,
    required String classId,
    required String studentName,
    String rollNumber = '',
  }) =>
      StudentSummaryModel(
        studentId: studentId,
        classId: classId,
        studentName: studentName,
        rollNumber: rollNumber,
      );

  // ---------- Derived ----------
  double attendancePercent(int workingDays) {
    if (workingDays <= 0) return 100;
    final pct = ((workingDays - absentDays - leaveDays) / workingDays) * 100;
    return pct.clamp(0, 100).toDouble();
  }

  bool get hasDues => feesDue > 0;

  // ---------- Delta helpers (use with batch.update, same batch as the
  // record they describe; no read needed first) ----------
  static Map<String, dynamic> attendanceDelta({
    required String? from,
    required String to,
    required String date, // YYYY-MM-DD
  }) {
    final update = <String, dynamic>{'updatedAt': FieldValue.serverTimestamp()};

    void bump(String? status, int by) {
      if (status == AttendanceStatus.absent) {
        update['absentDays'] = FieldValue.increment(by);
      } else if (status == AttendanceStatus.leave) {
        update['leaveDays'] = FieldValue.increment(by);
      }
    }

    bump(from, -1);
    bump(to, 1);

    if (to == AttendanceStatus.absent && from != AttendanceStatus.absent) {
      update['recentAbsences'] = FieldValue.arrayUnion([date]);
    } else if (from == AttendanceStatus.absent && to != AttendanceStatus.absent) {
      update['recentAbsences'] = FieldValue.arrayRemove([date]);
    }
    return update;
  }

  static Map<String, dynamic> feeDelta({
    double dueChange = 0,
    int pendingMonthsChange = 0,
    String? lastPaidMonth,
    bool paidNow = false,
  }) {
    return {
      if (dueChange != 0) 'feesDue': FieldValue.increment(dueChange),
      if (pendingMonthsChange != 0)
        'pendingFeeMonths': FieldValue.increment(pendingMonthsChange),
      if (lastPaidMonth != null) 'lastPaidMonth': lastPaidMonth,
      if (paidNow) 'lastPaymentAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  static Map<String, dynamic> latestResultUpdate({
    required String examId,
    required String examName,
    required double percentage,
    required String grade,
  }) {
    return {
      'latestExamId': examId,
      'latestExamName': examName,
      'latestPercentage': percentage,
      'latestGrade': grade,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  // ---------- Serialization ----------
  static DateTime? _date(dynamic v) => v is Timestamp ? v.toDate() : null;

  factory StudentSummaryModel.fromJson(Map<String, dynamic> json) {
    final absences = List<String>.from(json['recentAbsences'] ?? const []);
    absences.sort((a, b) => b.compareTo(a)); // newest first
    return StudentSummaryModel(
      studentId: json['studentId'] as String? ?? '',
      classId: json['classId'] as String? ?? '',
      studentName: json['studentName'] as String? ?? '',
      rollNumber: json['rollNumber'] as String? ?? '',
      isActive: json['isActive'] as bool? ?? true,
      absentDays: (json['absentDays'] as num?)?.toInt() ?? 0,
      leaveDays: (json['leaveDays'] as num?)?.toInt() ?? 0,
      recentAbsences: absences.take(maxRecentAbsences).toList(),
      feesDue: (json['feesDue'] as num?)?.toDouble() ?? 0,
      pendingFeeMonths: (json['pendingFeeMonths'] as num?)?.toInt() ?? 0,
      lastPaidMonth: json['lastPaidMonth'] as String?,
      lastPaymentAt: _date(json['lastPaymentAt']),
      latestExamId: json['latestExamId'] as String?,
      latestExamName: json['latestExamName'] as String?,
      latestPercentage: (json['latestPercentage'] as num?)?.toDouble(),
      latestGrade: json['latestGrade'] as String?,
      updatedAt: _date(json['updatedAt']),
    );
  }

  factory StudentSummaryModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    data['studentId'] = doc.id;
    return StudentSummaryModel.fromJson(data);
  }

  Map<String, dynamic> toJson() => {
        'studentId': studentId,
        'classId': classId,
        'studentName': studentName,
        'rollNumber': rollNumber,
        'isActive': isActive,
        'absentDays': absentDays,
        'leaveDays': leaveDays,
        'recentAbsences': recentAbsences,
        'feesDue': feesDue,
        'pendingFeeMonths': pendingFeeMonths,
        'lastPaidMonth': lastPaidMonth,
        'lastPaymentAt':
            lastPaymentAt != null ? Timestamp.fromDate(lastPaymentAt!) : null,
        'latestExamId': latestExamId,
        'latestExamName': latestExamName,
        'latestPercentage': latestPercentage,
        'latestGrade': latestGrade,
        'updatedAt': updatedAt != null ? Timestamp.fromDate(updatedAt!) : null,
      };

  /// Use ONLY to create the initial document at enrolment. Afterwards update
  /// with the delta helpers above (a full set() would reset the counters).
  Map<String, dynamic> toFirestore() =>
      {...toJson(), 'updatedAt': FieldValue.serverTimestamp()};
}
