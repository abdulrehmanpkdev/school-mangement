import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

import '../app/firestore_paths.dart';
import '../app/server_config.dart';
import '../models/exam_model.dart';
import '../models/result_model.dart';
import '../models/school_model.dart';
import '../models/student_summary_model.dart';
import '../utils/firestore_utils.dart';
import 'auth_service.dart';
import 'grading_service.dart';
import 'pdf/result_pdf_service.dart';
import 'push_sender_client.dart';

/// One student's row in the marks table.
class MarksRow {
  final String studentId;
  final String studentName;
  final String rollNumber;
  final Map<String, double> marks;
  final String remarks;
  const MarksRow({
    required this.studentId,
    required this.studentName,
    required this.rollNumber,
    required this.marks,
    this.remarks = '',
  });
}

class ComputedMarks {
  final double total;
  final double totalMax;
  final double percentage;
  final String grade;
  final bool passed;
  const ComputedMarks(this.total, this.totalMax, this.percentage, this.grade, this.passed);
}

class PublishOutcome {
  final int published;
  final bool synced;
  final bool pushSent;
  final bool pushPending;
  final String? pushErrorKey;
  const PublishOutcome({
    required this.published,
    required this.synced,
    this.pushSent = false,
    this.pushPending = false,
    this.pushErrorKey,
  });
}

/// Exams, marks, results and report cards. Every write action is a chunked
/// WriteBatch (works offline). Parents only ever see PUBLISHED results.
class ResultService {
  static const int chunkSize = 200;
  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  // ---------------------------------------------------------------------
  // Calculations
  // ---------------------------------------------------------------------
  /// Total, percentage, grade and pass/fail for one student's marks.
  /// A student passes only when the overall percentage reaches the pass mark
  /// of the scale AND every subject reaches its own pass marks.
  static ComputedMarks compute(
      ExamModel exam, Map<String, double> marks, List<GradeBand> scale) {
    var total = 0.0;
    var subjectsPassed = true;
    for (final s in exam.subjects) {
      final v = marks[s.name] ?? 0;
      total += v;
      if (v + 0.0001 < s.passMarks) subjectsPassed = false;
    }
    final max = exam.totalMax;
    final pct = max <= 0 ? 0.0 : (total / max) * 100;
    final rounded = (pct * 100).round() / 100;
    final grade = GradingService.calculateGrade(rounded, scale);
    final passed =
        subjectsPassed && rounded + 0.0001 >= GradingService.passPercent(scale);
    return ComputedMarks(total, max, rounded, grade, passed);
  }

  /// Equal percentages share a position (1, 2, 2, 4 ...).
  static Map<String, int> computePositions(List<ResultModel> results) {
    int key(ResultModel r) => (r.percentage * 100).round();
    final positions = <String, int>{};
    for (final r in results) {
      positions[r.studentId] = 1 + results.where((o) => key(o) > key(r)).length;
    }
    return positions;
  }

  // ---------------------------------------------------------------------
  // Exams
  // ---------------------------------------------------------------------
  Stream<List<ExamModel>> watchExams(String schoolId,
      {String? classId, required String academicYear}) {
    Query<Map<String, dynamic>> q = FirestorePaths.exams(schoolId)
        .where('academicYear', isEqualTo: academicYear);
    if (classId != null) q = q.where('classId', isEqualTo: classId);
    return q.limit(300).snapshots().map((snap) {
      final list = snap.docs.map(ExamModel.fromFirestore).toList();
      list.sort((a, b) => b.examDate.compareTo(a.examDate));
      return list;
    });
  }

  /// Cheap check (one read at most) used by the exam form.
  Future<bool> hasResults(String schoolId, String examId) async {
    try {
      final snap = await FirestorePaths.results(schoolId)
          .where('examId', isEqualTo: examId)
          .limit(1)
          .get();
      return snap.docs.isNotEmpty;
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  Future<ExamModel?> getExam(String schoolId, String examId) async {
    try {
      final snap = await FirestorePaths.exams(schoolId).doc(examId).get();
      return snap.exists ? ExamModel.fromFirestore(snap) : null;
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  Future<String> createExam({
    required String schoolId,
    required String name,
    required String type,
    required DateTime examDate,
    required String classId,
    required String academicYear,
    required List<ExamSubject> subjects,
    String? gradingSystem,
    required String createdBy,
  }) async {
    try {
      final ref = FirestorePaths.exams(schoolId).doc();
      final exam = ExamModel(
        id: ref.id,
        name: name.trim(),
        type: type,
        examDate: examDate,
        classId: classId,
        academicYear: academicYear,
        subjects: subjects,
        gradingSystem: gradingSystem,
        createdBy: createdBy,
      );
      final batch = _db.batch()..set(ref, exam.toFirestore());
      await FirestoreUtils.commit(batch);
      return ref.id;
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Edits an exam. When [propagateToResults] is true the new name / date are
  /// copied onto the existing result documents (owner only, since results
  /// are locked for teachers).
  Future<void> updateExam({
    required String schoolId,
    required ExamModel exam,
    bool changeStructure = false,
    bool propagateToResults = false,
  }) async {
    try {
      final data = <String, dynamic>{
        'name': exam.name.trim(),
        'type': exam.type,
        'examDate': Timestamp.fromDate(exam.examDate),
        'academicYear': exam.academicYear,
        'gradingSystem': exam.gradingSystem,
      };
      if (changeStructure) {
        data['classId'] = exam.classId;
        data['subjects'] = exam.subjects.map((s) => s.toMap()).toList();
      }
      final batch = _db.batch();
      batch.update(FirestorePaths.exams(schoolId).doc(exam.id), data);
      await FirestoreUtils.commit(batch);

      if (propagateToResults) {
        final results = await getResultsByExam(schoolId, exam.id);
        for (var i = 0; i < results.length; i += 400) {
          final b = _db.batch();
          for (final r in results.skip(i).take(400)) {
            b.update(FirestorePaths.results(schoolId).doc(r.id), {
              'examName': exam.name.trim(),
              'examDate': Timestamp.fromDate(exam.examDate),
            });
          }
          await FirestoreUtils.commit(b);
        }
      }
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Owner only, and only while the exam is not published.
  Future<void> deleteExam(String schoolId, ExamModel exam) async {
    try {
      if (exam.published) throw const AppAuthException('err_exam_published');
      final results = await getResultsByExam(schoolId, exam.id);
      for (var i = 0; i < results.length; i += 400) {
        final b = _db.batch();
        for (final r in results.skip(i).take(400)) {
          b.delete(FirestorePaths.results(schoolId).doc(r.id));
        }
        await FirestoreUtils.commit(b);
      }
      final b = _db.batch()..delete(FirestorePaths.exams(schoolId).doc(exam.id));
      await FirestoreUtils.commit(b);
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  // ---------------------------------------------------------------------
  // Results (reads)
  // ---------------------------------------------------------------------
  Future<List<ResultModel>> getResultsByExam(String schoolId, String examId) async {
    try {
      final snap = await FirestorePaths.results(schoolId)
          .where('examId', isEqualTo: examId)
          .limit(500)
          .get();
      return snap.docs.map(ResultModel.fromFirestore).toList();
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// A student's results, newest exam first. Parent queries MUST use
  /// [publishedOnly] = true (the security rules require studentId == X and
  /// published == true).
  Future<List<ResultModel>> getStudentResults(
    String schoolId,
    String studentId, {
    bool publishedOnly = false,
    int limit = 20,
  }) async {
    try {
      final col = FirestorePaths.results(schoolId);
      final List<ResultModel> list;
      if (publishedOnly) {
        final snap = await col
            .where('studentId', isEqualTo: studentId)
            .where('published', isEqualTo: true)
            .orderBy('examDate', descending: true)
            .limit(limit)
            .get();
        list = snap.docs.map(ResultModel.fromFirestore).toList();
      } else {
        final snap =
            await col.where('studentId', isEqualTo: studentId).limit(50).get();
        list = snap.docs.map(ResultModel.fromFirestore).toList()
          ..sort((a, b) => (b.examDate ?? DateTime(2000))
              .compareTo(a.examDate ?? DateTime(2000)));
      }
      return list.take(limit).toList();
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  // ---------------------------------------------------------------------
  // Marks (draft / submit / unlock)
  // ---------------------------------------------------------------------

  /// Saves rows in chunked batches. [lock] = false: "Save draft".
  /// [lock] = true: "Submit marks" (isLocked true; only the owner can unlock).
  /// Returns true when the server confirmed everything.
  Future<bool> saveMarks({
    required String schoolId,
    required ExamModel exam,
    required List<GradeBand> scale,
    required List<MarksRow> rows,
    required bool lock,
  }) async {
    try {
      var allSynced = true;
      for (var i = 0; i < rows.length; i += chunkSize) {
        final batch = _db.batch();
        for (final row in rows.skip(i).take(chunkSize)) {
          final c = compute(exam, row.marks, scale);
          final result = ResultModel(
            id: ResultModel.docId(exam.id, row.studentId),
            examId: exam.id,
            examName: exam.name,
            examDate: exam.examDate,
            studentId: row.studentId,
            studentName: row.studentName,
            classId: exam.classId,
            rollNumber: row.rollNumber,
            marks: row.marks,
            total: c.total,
            totalMax: c.totalMax,
            percentage: c.percentage,
            grade: c.grade,
            passed: c.passed,
            remarks: row.remarks.trim(),
            published: false,
            isLocked: lock,
          );
          batch.set(
              FirestorePaths.results(schoolId).doc(result.id), result.toFirestore());
        }
        allSynced = await FirestoreUtils.commit(batch) && allSynced;
      }
      return allSynced;
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Owner only: re-opens submitted marks of an UNPUBLISHED exam.
  Future<void> unlockMarks(String schoolId, ExamModel exam) async {
    try {
      if (exam.published) throw const AppAuthException('err_exam_published');
      final results = await getResultsByExam(schoolId, exam.id);
      for (var i = 0; i < results.length; i += 400) {
        final b = _db.batch();
        for (final r in results.skip(i).take(400)) {
          b.update(FirestorePaths.results(schoolId).doc(r.id), {'isLocked': false});
        }
        await FirestoreUtils.commit(b);
      }
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  // ---------------------------------------------------------------------
  // Finalize & publish / unpublish
  // ---------------------------------------------------------------------

  /// Sets positions, publishes every result, updates each student's summary
  /// (latest result) and the exam, then sends ONE push to the parents.
  /// Needs submitted (locked) marks. Offline: the exam gets hasPendingPush so
  /// PushQueueService sends the alert later.
  Future<PublishOutcome> finalizeAndPublish({
    required String schoolId,
    required ExamModel exam,
    required List<ResultModel> results,
  }) async {
    try {
      if (results.isEmpty) throw const AppAuthException('err_no_results');
      if (results.any((r) => !r.isLocked)) {
        throw const AppAuthException('err_marks_not_submitted');
      }

      final positions = computePositions(results);
      var allSynced = true;

      // Chunks of at most 200 results (2 writes each = 400 operations).
      for (var i = 0; i < results.length; i += chunkSize) {
        final batch = _db.batch();
        for (final r in results.skip(i).take(chunkSize)) {
          batch.update(FirestorePaths.results(schoolId).doc(r.id), {
            'published': true,
            'position': positions[r.studentId],
          });
          batch.set(
            FirestorePaths.studentSummary(schoolId, r.studentId),
            StudentSummaryModel.latestResultUpdate(
              examId: exam.id,
              examName: exam.name,
              percentage: r.percentage,
              grade: r.grade,
            ),
            SetOptions(merge: true),
          );
        }
        allSynced = await FirestoreUtils.commit(batch) && allSynced;
      }

      // The exam is published; the alert is "pending" until it has been sent.
      final examBatch = _db.batch()
        ..update(FirestorePaths.exams(schoolId).doc(exam.id),
            {'published': true, 'hasPendingPush': true});
      allSynced = await FirestoreUtils.commit(examBatch) && allSynced;

      var pushSent = false;
      String? pushError;
      final online = !(await Connectivity().checkConnectivity())
          .contains(ConnectivityResult.none);
      if (isPushServerConfigured && online) {
        try {
          await PushSenderClient().sendPush(
            schoolId: schoolId,
            type: 'result_published',
            studentIds: results.map((r) => r.studentId).toList(),
          );
          pushSent = true;
          await FirestorePaths.exams(schoolId)
              .doc(exam.id)
              .update({'hasPendingPush': false})
              .catchError((_) {});
        } catch (e) {
          pushError = AuthService.mapError(e).messageKey;
        }
      }

      return PublishOutcome(
        published: results.length,
        synced: allSynced,
        pushSent: pushSent,
        pushPending: !pushSent,
        pushErrorKey: pushError,
      );
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Owner only: hides the results from parents again.
  /// (The "latest result" shown on a student's summary stays until the next
  /// publish, because replacing it safely would need a read per student.)
  Future<void> unpublish(String schoolId, ExamModel exam) async {
    try {
      final results = await getResultsByExam(schoolId, exam.id);
      for (var i = 0; i < results.length; i += 400) {
        final b = _db.batch();
        for (final r in results.skip(i).take(400)) {
          b.update(FirestorePaths.results(schoolId).doc(r.id), {'published': false});
        }
        await FirestoreUtils.commit(b);
      }
      final b = _db.batch()
        ..update(FirestorePaths.exams(schoolId).doc(exam.id),
            {'published': false, 'hasPendingPush': false});
      await FirestoreUtils.commit(b);
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  // ---------------------------------------------------------------------
  // PDFs (generated on the device, never uploaded)
  // ---------------------------------------------------------------------
  Future<Uint8List> generateReportCardPDF({
    required ResultModel result,
    required ExamModel exam,
    required SchoolModel institution,
    required String className,
    String fatherName = '',
    StudentSummaryModel? summary,
    int workingDays = 0,
    int? classSize,
  }) {
    return ResultPdfService().generateReportCardPDF(
      ReportCardData(
        result: result,
        exam: exam,
        school: institution,
        className: className,
        fatherName: fatherName,
        attendancePercent:
            summary == null ? null : summary.attendancePercent(workingDays),
        classSize: classSize,
      ),
    );
  }

  Future<Uint8List> generateReportCardsPDF(List<ReportCardData> cards) =>
      ResultPdfService().generateReportCardsPDF(cards);

  Future<Uint8List> generateResultSheetPDF({
    required ExamModel exam,
    required SchoolModel institution,
    required String className,
    required List<ResultModel> results,
  }) {
    return ResultPdfService().generateResultSheetPDF(
      exam: exam,
      school: institution,
      className: className,
      results: results,
    );
  }

  /// Average helper used by screens.
  static double average(List<ResultModel> r) =>
      r.isEmpty ? 0 : r.map((e) => e.percentage).reduce((a, b) => a + b) / r.length;

  static double highest(List<ResultModel> r) =>
      r.isEmpty ? 0 : r.map((e) => e.percentage).reduce(max);
}
