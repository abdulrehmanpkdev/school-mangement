import 'package:cloud_firestore/cloud_firestore.dart';

import '../app/firestore_paths.dart';
import '../models/fee_model.dart';
import '../models/result_model.dart';
import '../models/school_stats_model.dart';
import '../models/stats_monthly_model.dart';
import '../models/student_model.dart';
import '../models/student_summary_model.dart';
import '../utils/firestore_utils.dart';
import '../utils/name_utils.dart';
import '../utils/phone_utils.dart';
import 'auth_service.dart';
import 'parent_credential_service.dart';

/// Result of a write: [synced] is false when the change was saved on this
/// device only (offline) and will sync automatically.
class StudentWriteResult {
  final String studentId;
  final bool synced;
  const StudentWriteResult(this.studentId, this.synced);
}

class SummaryPage {
  final List<StudentSummaryModel> items;
  final DocumentSnapshot<Map<String, dynamic>>? last;
  final bool hasMore;
  const SummaryPage(this.items, this.last, this.hasMore);
}

class FeePage {
  final List<FeeModel> items;
  final DocumentSnapshot<Map<String, dynamic>>? last;
  final bool hasMore;
  const FeePage(this.items, this.last, this.hasMore);
}

/// Students: one write batch per action (works offline) that also keeps the
/// student_summaries, parent_credentials, stats/current and stats_monthly
/// documents in step with the student document.
class StudentService {
  static const int pageSize = 50;
  static const int feePageSize = 12;

  static Query<Map<String, dynamic>> queryStudents(String schoolId) {
    return FirestorePaths.students(schoolId).where('active', isEqualTo: true);
  }

  // ---------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------
  static int _compareRoll(StudentSummaryModel a, StudentSummaryModel b) {
    final x = int.tryParse(a.rollNumber);
    final y = int.tryParse(b.rollNumber);
    if (x != null && y != null) return x.compareTo(y);
    return a.rollNumber.compareTo(b.rollNumber);
  }

  /// Active students of one class (one query, sorted by roll number here so
  /// no composite index is needed).
  Stream<List<StudentSummaryModel>> watchClassSummaries(
      String schoolId, String classId) {
    return FirestorePaths.studentSummaries(schoolId)
        .where('classId', isEqualTo: classId)
        .where('isActive', isEqualTo: true)
        .limit(200)
        .snapshots()
        .map((snap) {
      final list = snap.docs.map(StudentSummaryModel.fromFirestore).toList();
      list.sort(_compareRoll);
      return list;
    });
  }

  Future<List<StudentSummaryModel>> getClassSummaries(
      String schoolId, String classId) async {
    try {
      final snap = await FirestorePaths.studentSummaries(schoolId)
          .where('classId', isEqualTo: classId)
          .where('isActive', isEqualTo: true)
          .limit(200)
          .get();
      final list = snap.docs.map(StudentSummaryModel.fromFirestore).toList();
      list.sort(_compareRoll);
      return list;
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// "All classes": active students ordered by name, 50 per page.
  Future<SummaryPage> getAllSummariesPage(
    String schoolId, {
    DocumentSnapshot<Map<String, dynamic>>? after,
  }) async {
    try {
      // Ordered by name only (single-field index, no composite index needed);
      // inactive students are filtered out here.
      var query = FirestorePaths.studentSummaries(schoolId)
          .orderBy('studentName')
          .limit(pageSize);
      if (after != null) query = query.startAfterDocument(after);
      final snap = await query.get();
      final items = snap.docs
          .map(StudentSummaryModel.fromFirestore)
          .where((s) => s.isActive)
          .toList();
      return SummaryPage(
        items,
        snap.docs.isEmpty ? after : snap.docs.last,
        snap.docs.length == pageSize,
      );
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Name PREFIX search (names are stored in Title Case) or exact roll number
  /// when the text is only digits. Max 20 results.
  Future<List<StudentSummaryModel>> searchSummaries(
    String schoolId,
    String query, {
    String? classId,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    try {
      final col = FirestorePaths.studentSummaries(schoolId);
      QuerySnapshot<Map<String, dynamic>> snap;
      if (RegExp(r'^\d+$').hasMatch(q)) {
        Query<Map<String, dynamic>> byRoll = col.where('rollNumber', isEqualTo: q);
        if (classId != null) byRoll = byRoll.where('classId', isEqualTo: classId);
        snap = await byRoll.limit(20).get();
      } else {
        final prefix = NameUtils.titleCase(q);
        snap = await col
            .orderBy('studentName')
            .startAt([prefix])
            .endAt(['$prefix\uf8ff'])
            .limit(40)
            .get();
      }
      return snap.docs
          .map(StudentSummaryModel.fromFirestore)
          .where((s) => s.isActive)
          .toList();
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Parent phone lookup on the full students documents (max 20).
  Future<List<StudentModel>> getStudentsForPhone(
      String schoolId, String phone) async {
    final normalized = PhoneUtils.normalizeMobile(phone);
    if (normalized == null) return [];
    try {
      final col = FirestorePaths.students(schoolId);
      final results = await Future.wait([
        col.where('fatherPhone', isEqualTo: normalized).limit(20).get(),
        col.where('motherPhone', isEqualTo: normalized).limit(20).get(),
      ]);
      final byId = <String, StudentModel>{};
      for (final snap in results) {
        for (final doc in snap.docs) {
          byId[doc.id] = StudentModel.fromFirestore(doc);
        }
      }
      return byId.values.where((s) => s.active).toList();
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Full documents of the active students of one class (one query).
  Future<List<StudentModel>> getClassStudents(String schoolId, String classId) async {
    try {
      final snap = await FirestorePaths.students(schoolId)
          .where('classId', isEqualTo: classId)
          .where('active', isEqualTo: true)
          .limit(300)
          .get();
      return snap.docs.map(StudentModel.fromFirestore).toList();
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  Future<StudentModel?> getStudentById(String schoolId, String studentId) async {
    try {
      final snap = await FirestorePaths.students(schoolId).doc(studentId).get();
      return snap.exists ? StudentModel.fromFirestore(snap) : null;
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  Stream<StudentModel?> watchStudent(String schoolId, String studentId) {
    return FirestorePaths.students(schoolId)
        .doc(studentId)
        .snapshots()
        .map((s) => s.exists ? StudentModel.fromFirestore(s) : null);
  }

  Stream<StudentSummaryModel?> watchSummary(String schoolId, String studentId) {
    return FirestorePaths.studentSummary(schoolId, studentId)
        .snapshots()
        .map((s) => s.exists ? StudentSummaryModel.fromFirestore(s) : null);
  }

  /// Newest months first, 12 per page (needs the fees studentId+month index).
  Future<FeePage> getStudentFees(
    String schoolId,
    String studentId, {
    DocumentSnapshot<Map<String, dynamic>>? after,
  }) async {
    try {
      var query = FirestorePaths.fees(schoolId)
          .where('studentId', isEqualTo: studentId)
          .orderBy('month', descending: true)
          .limit(feePageSize);
      if (after != null) query = query.startAfterDocument(after);
      final snap = await query.get();
      return FeePage(
        snap.docs.map(FeeModel.fromFirestore).toList(),
        snap.docs.isEmpty ? after : snap.docs.last,
        snap.docs.length == feePageSize,
      );
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Latest results of a student (5). Module 6 adds exam names/dates and the
  /// examDate ordering.
  Future<List<ResultModel>> getStudentResults(
      String schoolId, String studentId) async {
    try {
      final snap = await FirestorePaths.results(schoolId)
          .where('studentId', isEqualTo: studentId)
          .limit(30)
          .get();
      final list = snap.docs.map(ResultModel.fromFirestore).toList()
        ..sort((a, b) => (b.examDate ?? DateTime(2000))
            .compareTo(a.examDate ?? DateTime(2000)));
      return list.take(5).toList();
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  // ---------------------------------------------------------------------
  // Writes (each action is ONE batch)
  // ---------------------------------------------------------------------

  /// Enrols a student. ONE batch creates the student, its summary, its
  /// pending parent credentials and updates the counters.
  Future<StudentWriteResult> addStudent({
    required String schoolId,
    required String parentIdPrefix,
    required String updatedBy,
    required String name,
    required String fatherName,
    required String classId,
    required String rollNumber,
    DateTime? dob,
    required String fatherPhone,
    String? motherPhone,
    String address = '',
    required double monthlyFee,
    required DateTime admissionDate,
  }) async {
    try {
      final father = PhoneUtils.normalizeMobile(fatherPhone);
      if (father == null) throw const AppAuthException('err_invalid_phone');
      final mother = (motherPhone == null || motherPhone.trim().isEmpty)
          ? null
          : PhoneUtils.normalizeMobile(motherPhone);
      if (motherPhone != null && motherPhone.trim().isNotEmpty && mother == null) {
        throw const AppAuthException('err_invalid_phone');
      }
      if (parentIdPrefix.isEmpty) throw const AppAuthException('err_no_prefix');

      final studentId = FirestorePaths.students(schoolId).doc().id;
      final cleanName = NameUtils.titleCase(name);
      final student = StudentModel(
        id: studentId,
        name: cleanName,
        fatherName: NameUtils.titleCase(fatherName),
        classId: classId,
        rollNumber: rollNumber.trim(),
        dob: dob,
        fatherPhone: father,
        motherPhone: mother,
        address: address.trim(),
        monthlyFee: monthlyFee,
        admissionDate: admissionDate,
        active: true,
      );

      final batch = FirebaseFirestore.instance.batch();
      batch.set(FirestorePaths.students(schoolId).doc(studentId), student.toFirestore());
      batch.set(
        FirestorePaths.studentSummary(schoolId, studentId),
        StudentSummaryModel.empty(
          studentId: studentId,
          classId: classId,
          studentName: cleanName,
          rollNumber: student.rollNumber,
        ).toFirestore(),
      );
      ParentCredentialService.createForStudent(
        batch,
        schoolId: schoolId,
        prefix: parentIdPrefix,
        studentId: studentId,
        studentName: cleanName,
        classId: classId,
        rollNumber: student.rollNumber,
        updatedBy: updatedBy,
      );
      batch.set(
        FirestorePaths.stats(schoolId),
        SchoolStatsModel.increments(students: 1, activeStudents: 1),
        SetOptions(merge: true),
      );
      batch.set(
        FirestorePaths.statsMonthlyDoc(schoolId, SchoolStatsModel.currentMonthKey()),
        StatsMonthlyModel.studentChange(joined: 1),
        SetOptions(merge: true),
      );

      final synced = await FirestoreUtils.commit(batch);
      return StudentWriteResult(studentId, synced);
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Edits a student and the denormalized copies (summary + credentials).
  /// Never touches linkedParentUserId or the active flag.
  Future<StudentWriteResult> updateStudent({
    required String schoolId,
    required String studentId,
    required String name,
    required String fatherName,
    required String classId,
    required String rollNumber,
    DateTime? dob,
    required String fatherPhone,
    String? motherPhone,
    String address = '',
    required double monthlyFee,
    required DateTime admissionDate,
  }) async {
    try {
      final father = PhoneUtils.normalizeMobile(fatherPhone);
      if (father == null) throw const AppAuthException('err_invalid_phone');
      final mother = (motherPhone == null || motherPhone.trim().isEmpty)
          ? null
          : PhoneUtils.normalizeMobile(motherPhone);
      if (motherPhone != null && motherPhone.trim().isNotEmpty && mother == null) {
        throw const AppAuthException('err_invalid_phone');
      }

      final cleanName = NameUtils.titleCase(name);
      final roll = rollNumber.trim();
      final batch = FirebaseFirestore.instance.batch();

      batch.update(FirestorePaths.students(schoolId).doc(studentId), {
        'name': cleanName,
        'fatherName': NameUtils.titleCase(fatherName),
        'classId': classId,
        'rollNumber': roll,
        'dob': dob != null ? Timestamp.fromDate(dob) : null,
        'fatherPhone': father,
        'motherPhone': mother,
        'address': address.trim(),
        'monthlyFee': monthlyFee,
        'admissionDate': Timestamp.fromDate(admissionDate),
      });
      batch.set(
        FirestorePaths.studentSummary(schoolId, studentId),
        {
          'studentName': cleanName,
          'classId': classId,
          'rollNumber': roll,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      batch.update(FirestorePaths.parentCredentials(schoolId).doc(studentId), {
        'studentName': cleanName,
        'classId': classId,
        'rollNumber': roll,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      final synced = await FirestoreUtils.commit(batch);
      return StudentWriteResult(studentId, synced);
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Soft delete / restore. Documents are never removed.
  Future<StudentWriteResult> setStudentActive({
    required String schoolId,
    required String studentId,
    required bool active,
  }) async {
    try {
      final batch = FirebaseFirestore.instance.batch();
      batch.update(
          FirestorePaths.students(schoolId).doc(studentId), {'active': active});
      batch.set(
        FirestorePaths.studentSummary(schoolId, studentId),
        {'isActive': active, 'updatedAt': FieldValue.serverTimestamp()},
        SetOptions(merge: true),
      );
      batch.set(
        FirestorePaths.stats(schoolId),
        SchoolStatsModel.increments(activeStudents: active ? 1 : -1),
        SetOptions(merge: true),
      );
      if (!active) {
        batch.set(
          FirestorePaths.statsMonthlyDoc(
              schoolId, SchoolStatsModel.currentMonthKey()),
          StatsMonthlyModel.studentChange(left: 1),
          SetOptions(merge: true),
        );
      }
      final synced = await FirestoreUtils.commit(batch);
      return StudentWriteResult(studentId, synced);
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Convenience used by the Module 3 spec name.
  Future<StudentWriteResult> deactivateStudent(
          String schoolId, String studentId) =>
      setStudentActive(schoolId: schoolId, studentId: studentId, active: false);
}
