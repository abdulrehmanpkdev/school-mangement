import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../app/firestore_paths.dart';
import '../models/student_model.dart';
import '../models/fee_model.dart';
import '../models/result_model.dart';
import '../utils/format_utils.dart';

/// Service for exporting data as CSV files.
class DataExportService {
  static final DataExportService instance = DataExportService._();
  DataExportService._();

  /// Stream students in chunks of [pageSize].
  Stream<List<StudentModel>> watchStudents(
    String schoolId, {
    int pageSize = 50,
  }) {
    return _studentsStream(schoolId, pageSize);
  }

  Stream<List<StudentModel>> _studentsStream(
    String schoolId, int pageSize, {
    DocumentSnapshot? startAfter,
  }) async* {
    Query query = FirestorePaths.students(schoolId)
        .orderBy('name')
        .limit(pageSize);
    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }

    final snap = await query.get();
    yield snap.docs.map((d) => StudentModel.fromFirestore(d)).toList();
  }

  /// Fetch all fees for a student within date range.
  Future<List<FeeModel>> getFeesInRange(
    String schoolId,
    DateTime from,
    DateTime to,
  ) async {
    try {
      final fromKey = '${from.year}-${from.month.toString().padLeft(2, '0')}';
      final toKey = '${to.year}-${to.month.toString().padLeft(2, '0')}';

      final snap = await FirestorePaths.fees(schoolId)
          .where('month', isGreaterThanOrEqualTo: fromKey)
          .where('month', isLessThanOrEqualTo: toKey)
          .get();

      return snap.docs.map(FeeModel.fromFirestore).toList();
    } catch (e) {
      rethrow;
    }
  }

  /// Fetch results for a specific exam.
  Future<List<ResultModel>> getResultsForExam(
    String schoolId,
    String examId,
  ) async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('results')
          .where('examId', isEqualTo: examId)
          .where('published', isEqualTo: true)
          .get();

      return snap.docs.map(ResultModel.fromFirestore).toList();
    } catch (e) {
      rethrow;
    }
  }
}
