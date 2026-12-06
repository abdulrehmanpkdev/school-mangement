import 'student_model.dart';
import 'student_summary_model.dart';

/// One row of the student list. Built from a student_summaries document
/// (normal case, includes fees due) or from a students document (parent
/// phone lookup, no fee information).
class StudentListItem {
  final String id;
  final String name;
  final String classId;
  final String rollNumber;
  final double? feesDue; // null = unknown
  final bool isActive;
  final String? fatherName;

  const StudentListItem({
    required this.id,
    required this.name,
    required this.classId,
    required this.rollNumber,
    this.feesDue,
    this.isActive = true,
    this.fatherName,
  });

  factory StudentListItem.fromSummary(StudentSummaryModel s) => StudentListItem(
        id: s.studentId,
        name: s.studentName,
        classId: s.classId,
        rollNumber: s.rollNumber,
        feesDue: s.feesDue,
        isActive: s.isActive,
      );

  factory StudentListItem.fromStudent(StudentModel s) => StudentListItem(
        id: s.id,
        name: s.name,
        classId: s.classId,
        rollNumber: s.rollNumber,
        isActive: s.active,
        fatherName: s.fatherName,
      );
}
