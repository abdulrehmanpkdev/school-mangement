import 'package:cloud_firestore/cloud_firestore.dart';

class ClassModel {
  final String id;
  final String schoolId;
  final String name; // e.g. "Grade 1", "9th A", "Matric B"
  final String? teacherId;
  final double monthlyFee;
  final int displayOrder;
  final int studentCount;

  /// Number of days attendance has been marked for this class this academic
  /// year (holidays excluded). Incremented ONCE per new attendance date by
  /// AttendanceService with FieldValue.increment(1). Attendance % for any
  /// student = (workingDays - absentDays - leaveDays) / workingDays.
  ///
  /// Never overwrite this with set(); use update() / increment so the
  /// counter isn't reset.
  final int workingDays;

  ClassModel({
    required this.id,
    this.schoolId = '',
    required this.name,
    this.teacherId,
    this.monthlyFee = 0,
    this.displayOrder = 0,
    this.studentCount = 0,
    this.workingDays = 0,
  });

  factory ClassModel.fromJson(Map<String, dynamic> json) {
    return ClassModel(
      id: json['id'] as String,
      schoolId: json['schoolId'] as String? ?? '',
      name: json['name'] as String? ?? '',
      teacherId: json['teacherId'] as String?,
      monthlyFee: (json['monthlyFee'] as num?)?.toDouble() ?? 0,
      displayOrder: (json['displayOrder'] as num?)?.toInt() ?? 0,
      studentCount: (json['studentCount'] as num?)?.toInt() ?? 0,
      workingDays: (json['workingDays'] as num?)?.toInt() ?? 0,
    );
  }

  factory ClassModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    data['id'] = doc.id;
    return ClassModel.fromJson(data);
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'schoolId': schoolId,
      'name': name,
      'teacherId': teacherId,
      'monthlyFee': monthlyFee,
      'displayOrder': displayOrder,
      'studentCount': studentCount,
      'workingDays': workingDays,
    };
  }

  /// For CREATING a class. To edit name/teacher/fee later, use
  /// toEditableFields() with update() so workingDays is not reset.
  Map<String, dynamic> toFirestore() => toJson();

  Map<String, dynamic> toEditableFields() => {
        'name': name,
        'teacherId': teacherId,
        'monthlyFee': monthlyFee,
        'displayOrder': displayOrder,
      };
}
