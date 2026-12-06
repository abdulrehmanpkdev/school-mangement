import 'package:cloud_firestore/cloud_firestore.dart';

/// Status values stored in the `records` map (plain strings so they sort,
/// query and debug easily in the Firebase console).
class AttendanceStatus {
  static const String present = 'present';
  static const String absent = 'absent';
  static const String leave = 'leave';
  static const String holiday = 'holiday';

  static const List<String> all = [present, absent, leave, holiday];
}

/// One student's status change between two versions of a day's sheet.
/// AttendanceService (Module 5) uses this to touch ONLY the summaries of
/// students whose status actually changed.
class AttendanceChange {
  final String studentId;
  final String? from; // null = first time this day is marked
  final String to;

  const AttendanceChange({
    required this.studentId,
    required this.from,
    required this.to,
  });
}

/// ONE document per class per day (optimized layout):
///   /schools/{schoolId}/attendance/{YYYY-MM-DD}_{classId}
///
/// Marking a whole class = 1 write. Viewing a class = 1 read.
/// Parents can NOT read this document (it contains other children's data);
/// they read their own child's StudentSummaryModel instead.
class AttendanceModel {
  final String id; // "{date}_{classId}"
  final String date; // "YYYY-MM-DD"
  final String classId;
  final String schoolId;
  final Map<String, String> records; // studentId -> present|absent|leave|holiday
  final String markedBy; // uid of teacher/owner
  final DateTime markedAt;
  final bool isLocked;

  /// Absent-alert pushes that could not be sent (offline). PushQueueService
  /// sends them later and clears these fields.
  final List<String> pendingPushIds;
  final bool hasPendingPush;

  AttendanceModel({
    required this.id,
    required this.date,
    required this.classId,
    required this.schoolId,
    required this.records,
    required this.markedBy,
    required this.markedAt,
    this.isLocked = false,
    this.pendingPushIds = const [],
    this.hasPendingPush = false,
  });

  // ---------- Keys & formatting ----------
  static String buildId(String date, String classId) => '${date}_$classId';

  /// Storage/query key "YYYY-MM-DD" (display format is DD/MM/YYYY).
  static String dateKeyOf(DateTime d) {
    final mm = d.month.toString().padLeft(2, '0');
    final dd = d.day.toString().padLeft(2, '0');
    return '${d.year}-$mm-$dd';
  }

  /// Pakistani display format DD/MM/YYYY.
  String get displayDate {
    final parts = date.split('-');
    if (parts.length != 3) return date;
    return '${parts[2]}/${parts[1]}/${parts[0]}';
  }

  factory AttendanceModel.create({
    required String schoolId,
    required String classId,
    required DateTime date,
    required Map<String, String> records,
    required String markedBy,
    bool isLocked = false,
  }) {
    final key = dateKeyOf(date);
    return AttendanceModel(
      id: buildId(key, classId),
      date: key,
      classId: classId,
      schoolId: schoolId,
      records: records,
      markedBy: markedBy,
      markedAt: DateTime.now(),
      isLocked: isLocked,
    );
  }

  // ---------- Counts ----------
  int countOf(String status) => records.values.where((v) => v == status).length;

  int get totalStudents => records.length;
  int get presentCount => countOf(AttendanceStatus.present);
  int get absentCount => countOf(AttendanceStatus.absent);
  int get leaveCount => countOf(AttendanceStatus.leave);

  /// True when the whole class was marked as a holiday. A holiday must NOT
  /// increment the class's workingDays counter.
  bool get isHoliday =>
      records.isNotEmpty &&
      records.values.every((v) => v == AttendanceStatus.holiday);

  double get presentPercent {
    final counted = totalStudents - countOf(AttendanceStatus.holiday);
    return counted <= 0 ? 0 : (presentCount / counted) * 100;
  }

  // ---------- Change detection ----------
  /// Students whose status differs from [previous]. If [previous] is null
  /// every student is returned as a first-time mark.
  List<AttendanceChange> changesFrom(AttendanceModel? previous) {
    final changes = <AttendanceChange>[];
    records.forEach((studentId, status) {
      final old = previous?.records[studentId];
      if (old != status) {
        changes.add(AttendanceChange(studentId: studentId, from: old, to: status));
      }
    });
    return changes;
  }

  // ---------- Serialization ----------
  factory AttendanceModel.fromJson(Map<String, dynamic> json) {
    return AttendanceModel(
      id: json['id'] as String,
      date: json['date'] as String? ?? '',
      classId: json['classId'] as String? ?? '',
      schoolId: json['schoolId'] as String? ?? '',
      records: Map<String, String>.from(json['records'] as Map? ?? {}),
      markedBy: json['markedBy'] as String? ?? '',
      markedAt: json['markedAt'] is Timestamp
          ? (json['markedAt'] as Timestamp).toDate()
          : DateTime.now(),
      isLocked: json['isLocked'] as bool? ?? false,
      pendingPushIds: (json['pendingPushIds'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      hasPendingPush: json['hasPendingPush'] as bool? ?? false,
    );
  }

  factory AttendanceModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    data['id'] = doc.id;
    return AttendanceModel.fromJson(data);
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'date': date,
      'classId': classId,
      'schoolId': schoolId,
      'records': records,
      'markedBy': markedBy,
      'markedAt': Timestamp.fromDate(markedAt),
      'isLocked': isLocked,
      'pendingPushIds': pendingPushIds,
      'hasPendingPush': hasPendingPush,
    };
  }

  Map<String, dynamic> toFirestore() => toJson();
}
