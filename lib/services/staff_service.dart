import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../app/firestore_paths.dart';
import '../models/salary_model.dart';
import '../models/school_model.dart';
import '../models/staff_model.dart';
import '../models/stats_monthly_model.dart';
import '../models/user_model.dart';
import '../utils/fee_utils.dart';
import '../utils/firestore_utils.dart';
import 'auth_service.dart';
import 'pdf/salary_pdf_service.dart';

/// How many salary documents go in one batch. Each one is a single write,
/// well under Firestore's 500-write limit.
const int kSalaryChunkSize = 400;

class SalaryGenerateResult {
  final int created;
  final int alreadyExisted;
  final bool synced;
  const SalaryGenerateResult({
    required this.created,
    required this.alreadyExisted,
    required this.synced,
  });
}

class SalaryPaymentResult {
  final SalaryModel salary;
  final bool synced;
  const SalaryPaymentResult(this.salary, this.synced);
}

/// Staff records and monthly salaries. Owner only (rules enforce it).
///
/// Marking a salary paid updates the salary document AND
/// stats_monthly.salariesPaid in the same WriteBatch.
class StaffService {
  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  // ---------------------------------------------------------------------
  // Staff
  // ---------------------------------------------------------------------

  Stream<List<StaffModel>> watchStaff(String schoolId) {
    return FirestorePaths.staff(schoolId).snapshots().map((snap) {
      final list = snap.docs.map(StaffModel.fromFirestore).toList();
      list.sort((a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()));
      return list;
    });
  }

  Future<StaffModel?> getStaff(String schoolId, String staffId) async {
    try {
      final snap = await FirestorePaths.staff(schoolId).doc(staffId).get();
      return snap.exists ? StaffModel.fromFirestore(snap) : null;
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  Future<String> addStaff(String schoolId, StaffModel staff) async {
    try {
      final ref = FirestorePaths.staff(schoolId).doc();
      final saved = staff.copyWithId(ref.id);
      final synced = await FirestoreUtils.commit(
        _db.batch()..set(ref, saved.toFirestore()),
      );
      if (!synced) {
        // Still saved locally; the caller shows the offline note.
      }
      return ref.id;
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  Future<bool> updateStaff(String schoolId, StaffModel staff) async {
    try {
      return FirestoreUtils.commit(
        _db.batch()..set(
          FirestorePaths.staff(schoolId).doc(staff.id),
          staff.toFirestore(),
        ),
      );
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Keeps the record (and its salary history). Only flips isActive.
  Future<bool> deactivateStaff(String schoolId, String staffId, {bool active = false}) async {
    try {
      return FirestoreUtils.commit(
        _db.batch()..update(
          FirestorePaths.staff(schoolId).doc(staffId),
          {'isActive': active},
        ),
      );
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  // ---------------------------------------------------------------------
  // Salaries
  // ---------------------------------------------------------------------

  /// One query for the month. Sorting is done here so no index is needed.
  Stream<List<SalaryModel>> watchSalariesByMonth(String schoolId, String month) {
    return FirestorePaths.salaries(schoolId)
        .where('month', isEqualTo: month)
        .limit(1000)
        .snapshots()
        .map((snap) {
      final list = snap.docs.map(SalaryModel.fromFirestore).toList();
      list.sort((a, b) => a.staffName.toLowerCase().compareTo(b.staffName.toLowerCase()));
      return list;
    });
  }

  Future<List<SalaryModel>> getSalariesByMonth(String schoolId, String month) async {
    try {
      final snap = await FirestorePaths.salaries(schoolId)
          .where('month', isEqualTo: month)
          .limit(1000)
          .get();
      final list = snap.docs.map(SalaryModel.fromFirestore).toList();
      list.sort((a, b) => a.staffName.toLowerCase().compareTo(b.staffName.toLowerCase()));
      return list;
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Creates a pending salary for every active staff member who does not
  /// already have one this month. Ids are {staffId}_{YYYY-MM}, so running it
  /// twice never duplicates. Written in chunked batches.
  Future<SalaryGenerateResult> generateMonthlySalaries({
    required String schoolId,
    required String month,
  }) async {
    try {
      final staffSnap = await FirestorePaths.staff(schoolId).get();
      final staff = staffSnap.docs
          .map(StaffModel.fromFirestore)
          .where((s) => s.isActive)
          .toList();

      final existingSnap = await FirestorePaths.salaries(schoolId)
          .where('month', isEqualTo: month)
          .get();
      final existing = existingSnap.docs.map((d) => d.id).toSet();

      final todo = <SalaryModel>[];
      var already = 0;
      for (final s in staff) {
        final id = SalaryModel.docId(s.id, month);
        if (existing.contains(id)) {
          already++;
          continue;
        }
        final net = max(0.0, s.monthlySalary + s.allowances);
        todo.add(SalaryModel(
          id: id,
          staffId: s.id,
          staffName: s.fullName,
          month: month,
          basic: s.monthlySalary,
          allowances: s.allowances,
          deductions: 0,
          net: net,
          status: SalaryStatus.pending,
        ));
      }

      var allSynced = true;
      for (var i = 0; i < todo.length; i += kSalaryChunkSize) {
        final chunk = todo.sublist(i, min(i + kSalaryChunkSize, todo.length));
        final batch = _db.batch();
        for (final salary in chunk) {
          batch.set(
            FirestorePaths.salaries(schoolId).doc(salary.id),
            salary.toFirestore(),
          );
        }
        final synced = await FirestoreUtils.commit(batch);
        allSynced = allSynced && synced;
      }

      return SalaryGenerateResult(
        created: todo.length,
        alreadyExisted: already,
        synced: allSynced,
      );
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Marks one salary paid. The salary document and stats_monthly.salariesPaid
  /// are written in ONE batch. Slip numbers are generated on the device
  /// ({YYMMDD}-{4 random base36}) so they work offline.
  Future<SalaryPaymentResult> markSalaryPaid({
    required String schoolId,
    required SalaryModel salary,
    required double amount,
    required double deductions,
    required String method,
    required DateTime date,
    String notes = '',
  }) async {
    try {
      if (salary.isPaid) throw const AppAuthException('salary_already_paid');
      if (amount < 0 || deductions < 0) {
        throw const AppAuthException('err_invalid_amount');
      }

      final net = max(0.0, amount - deductions);
      final slip = FeeUtils.newReceiptNumber(date);
      final monthKey = FeeUtils.monthKeyOf(date);

      final batch = _db.batch();
      batch.update(FirestorePaths.salaries(schoolId).doc(salary.id), {
        'basic': amount,
        'deductions': deductions,
        'net': net,
        'status': SalaryStatus.paid,
        'paidAt': Timestamp.fromDate(date),
        'method': method,
        'notes': notes.trim(),
        'slipNumber': slip,
      });
      batch.set(
        FirestorePaths.statsMonthlyDoc(schoolId, monthKey),
        StatsMonthlyModel.salaryPaid(net),
        SetOptions(merge: true),
      );

      final synced = await FirestoreUtils.commit(batch);
      return SalaryPaymentResult(
        salary.copyWith(
          basic: amount,
          deductions: deductions,
          net: net,
          status: SalaryStatus.paid,
          paidAt: date,
          method: method,
          notes: notes.trim(),
          slipNumber: slip,
        ),
        synced,
      );
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// A5 salary slip. Generated on the device; nothing is uploaded.
  Future<Uint8List> generateSalarySlipPDF({
    required SalaryModel salary,
    required StaffModel staff,
    required SchoolModel institution,
  }) {
    return SalaryPdfService().generate(
      salary: salary,
      staff: staff,
      school: institution,
    );
  }

  /// Login role used when "Create a login" is on. Admin and Support both
  /// become staff logins; only Teacher becomes a teacher login.
  static String loginRoleFor(String staffRole) {
    return StaffRole.normalize(staffRole) == StaffRole.teacher
        ? UserRole.teacher
        : UserRole.staff;
  }
}
