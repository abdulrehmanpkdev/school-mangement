import 'package:cloud_firestore/cloud_firestore.dart';

class ExamType {
  static const String monthly = 'monthly';
  static const String term = 'term';
  static const String annual = 'annual';
  static const String custom = 'custom';
  static const List<String> all = [monthly, term, annual, custom];

  /// Translation key of the label.
  static String labelKey(String type) => 'exam_type_$type';
}

class ExamSubject {
  final String name;
  final double maxMarks;
  final double passMarks;

  const ExamSubject({
    required this.name,
    required this.maxMarks,
    required this.passMarks,
  });

  Map<String, dynamic> toMap() =>
      {'name': name, 'maxMarks': maxMarks, 'passMarks': passMarks};

  factory ExamSubject.fromMap(Map<dynamic, dynamic> m) => ExamSubject(
        name: m['name'] as String? ?? '',
        maxMarks: (m['maxMarks'] as num?)?.toDouble() ?? 100,
        passMarks: (m['passMarks'] as num?)?.toDouble() ?? 0,
      );
}

/// /schools/{schoolId}/exams/{examId}
class ExamModel {
  final String id;
  final String name; // e.g. "Mid Term 2026"
  final String type; // monthly | term | annual | custom
  final DateTime examDate;
  final String classId;
  final String academicYear; // AcademicYear label, e.g. "2026-27"
  final List<ExamSubject> subjects;

  /// null = use the institution's grading system.
  final String? gradingSystem;
  final bool published;
  final String createdBy;
  final bool hasPendingPush; // result push still to be sent (offline)
  final DateTime? createdAt;

  const ExamModel({
    required this.id,
    required this.name,
    required this.type,
    required this.examDate,
    required this.classId,
    required this.academicYear,
    required this.subjects,
    this.gradingSystem,
    this.published = false,
    this.createdBy = '',
    this.hasPendingPush = false,
    this.createdAt,
  });

  double get totalMax => subjects.fold<double>(0, (s, e) => s + e.maxMarks);

  static DateTime? _date(dynamic v) => v is Timestamp ? v.toDate() : null;

  factory ExamModel.fromJson(Map<String, dynamic> json) {
    final raw = json['subjects'] as List<dynamic>? ?? const [];
    return ExamModel(
      id: json['id'] as String,
      name: json['name'] as String? ?? '',
      type: json['type'] as String? ?? ExamType.custom,
      examDate: _date(json['examDate']) ?? DateTime.now(),
      classId: json['classId'] as String? ?? '',
      academicYear: json['academicYear'] as String? ?? '',
      subjects: raw
          .whereType<Map>()
          .map((m) => ExamSubject.fromMap(m))
          .toList(),
      gradingSystem: json['gradingSystem'] as String?,
      published: json['published'] as bool? ?? false,
      createdBy: json['createdBy'] as String? ?? '',
      hasPendingPush: json['hasPendingPush'] as bool? ?? false,
      createdAt: _date(json['createdAt']),
    );
  }

  factory ExamModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    data['id'] = doc.id;
    return ExamModel.fromJson(data);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type,
        'examDate': Timestamp.fromDate(examDate),
        'classId': classId,
        'academicYear': academicYear,
        'subjects': subjects.map((s) => s.toMap()).toList(),
        'gradingSystem': gradingSystem,
        'published': published,
        'createdBy': createdBy,
        'hasPendingPush': hasPendingPush,
        'createdAt': createdAt != null
            ? Timestamp.fromDate(createdAt!)
            : FieldValue.serverTimestamp(),
      };

  Map<String, dynamic> toFirestore() => toJson();
}
