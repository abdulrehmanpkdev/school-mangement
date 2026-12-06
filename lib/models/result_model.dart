import 'package:cloud_firestore/cloud_firestore.dart';

/// /schools/{schoolId}/results/{examId}_{studentId}
///
/// studentId, published and examDate are on every result because the parent
/// security rules and indexes rely on them. total / percentage / grade /
/// passed are computed when the marks are saved; position is set when the
/// result is finalized and published.
class ResultModel {
  final String id;
  final String examId;
  final String examName;
  final DateTime? examDate;
  final String studentId;
  final String studentName;
  final String classId;
  final String rollNumber;
  final Map<String, double> marks; // subject -> marks obtained
  final double total;
  final double totalMax;
  final double percentage;
  final String grade;
  final bool passed;
  final int? position; // null until finalized
  final String remarks;
  final bool published;
  final bool isLocked;

  const ResultModel({
    required this.id,
    required this.examId,
    this.examName = '',
    this.examDate,
    required this.studentId,
    this.studentName = '',
    required this.classId,
    this.rollNumber = '',
    required this.marks,
    this.total = 0,
    this.totalMax = 0,
    this.percentage = 0,
    this.grade = '',
    this.passed = true,
    this.position,
    this.remarks = '',
    this.published = false,
    this.isLocked = false,
  });

  static String docId(String examId, String studentId) => '${examId}_$studentId';

  factory ResultModel.fromJson(Map<String, dynamic> json) {
    final rawMarks = json['marks'] as Map? ?? {};
    final examDate = json['examDate'];
    return ResultModel(
      id: json['id'] as String,
      examId: json['examId'] as String? ?? '',
      examName: json['examName'] as String? ?? '',
      examDate: examDate is Timestamp ? examDate.toDate() : null,
      studentId: json['studentId'] as String? ?? '',
      studentName: json['studentName'] as String? ?? '',
      classId: json['classId'] as String? ?? '',
      rollNumber: json['rollNumber'] as String? ?? '',
      marks: {
        for (final e in rawMarks.entries)
          e.key.toString(): (e.value as num?)?.toDouble() ?? 0,
      },
      total: (json['total'] as num?)?.toDouble() ?? 0,
      totalMax: (json['totalMax'] as num?)?.toDouble() ?? 0,
      percentage: (json['percentage'] as num?)?.toDouble() ?? 0,
      grade: json['grade'] as String? ?? '',
      passed: json['passed'] as bool? ?? true,
      position: (json['position'] as num?)?.toInt(),
      remarks: json['remarks'] as String? ?? '',
      published: json['published'] as bool? ?? false,
      isLocked: json['isLocked'] as bool? ?? false,
    );
  }

  factory ResultModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    data['id'] = doc.id;
    return ResultModel.fromJson(data);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'examId': examId,
        'examName': examName,
        'examDate': examDate != null ? Timestamp.fromDate(examDate!) : null,
        'studentId': studentId,
        'studentName': studentName,
        'classId': classId,
        'rollNumber': rollNumber,
        'marks': marks,
        'total': total,
        'totalMax': totalMax,
        'percentage': percentage,
        'grade': grade,
        'passed': passed,
        'position': position,
        'remarks': remarks,
        'published': published,
        'isLocked': isLocked,
      };

  Map<String, dynamic> toFirestore() => toJson();
}
