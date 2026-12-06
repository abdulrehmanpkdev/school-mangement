import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../app/firestore_paths.dart';
import '../models/class_model.dart';
import '../models/fee_model.dart';
import '../models/school_model.dart';
import '../models/school_stats_model.dart';
import '../models/stats_monthly_model.dart';
import '../models/student_model.dart';
import '../models/student_summary_model.dart';
import '../utils/fee_utils.dart';
import '../utils/firestore_utils.dart';
import 'auth_service.dart';
import 'pdf/fee_pdf_service.dart';

class GenerateResult {
  final int created;
  final int alreadyExisted;
  final int noFeeSet; // students skipped because no monthly fee is known
  final bool synced;
  const GenerateResult({
    required this.created,
    required this.alreadyExisted,
    required this.noFeeSet,
    required this.synced,
  });
}

class PaymentResult {
  final FeeModel fee; // the fee AFTER the payment
  final FeePayment payment;
  final bool synced;
  const PaymentResult(this.fee, this.payment, this.synced);
}

/// Fees. Every change is ONE WriteBatch (works offline) that also keeps the
/// student's summary, stats/current and stats_monthly in step, using
/// increments so nothing is ever read just to add a number.
class FeeService {
  static const int chunkSize = 200; // students per batch (2 writes each)
  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  // ---------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------

  /// All fees of one month (one query). Class filtering and sorting are done
  /// on screen, so no composite index is needed.
  Stream<List<FeeModel>> watchFeesByMonth(String schoolId, String month) {
    return FirestorePaths.fees(schoolId)
        .where('month', isEqualTo: month)
        .limit(1000)
        .snapshots()
        .map((snap) => snap.docs.map(FeeModel.fromFirestore).toList());
  }

  Future<List<FeeModel>> getFeesByMonth(String schoolId, String month) async {
    try {
      final snap = await FirestorePaths.fees(schoolId)
          .where('month', isEqualTo: month)
          .limit(1000)
          .get();
      return snap.docs.map(FeeModel.fromFirestore).toList();
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Months of one student between [fromMonth] and [toMonth] (inclusive),
  /// newest first. Needs the (studentId, month) index.
  Future<List<FeeModel>> getStudentFeeHistory(
    String schoolId,
    String studentId, {
    required String fromMonth,
    required String toMonth,
  }) async {
    try {
      final snap = await FirestorePaths.fees(schoolId)
          .where('studentId', isEqualTo: studentId)
          .where('month', isGreaterThanOrEqualTo: fromMonth)
          .where('month', isLessThanOrEqualTo: toMonth)
          .orderBy('month', descending: true)
          .get();
      return snap.docs.map(FeeModel.fromFirestore).toList();
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Unpaid / partly paid months of a student (last 36 months, filtered here).
  Future<List<FeeModel>> getUnpaidFees(String schoolId, String studentId) async {
    try {
      final snap = await FirestorePaths.fees(schoolId)
          .where('studentId', isEqualTo: studentId)
          .orderBy('month', descending: true)
          .limit(36)
          .get();
      return snap.docs
          .map(FeeModel.fromFirestore)
          .where((f) => f.balance > 0.001)
          .toList();
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Students with money due (summary documents with feesDue > 0).
  Stream<List<StudentSummaryModel>> getPendingFees(String schoolId) {
    return FirestorePaths.studentSummaries(schoolId)
        .where('feesDue', isGreaterThan: 0)
        .limit(500)
        .snapshots()
        .map((snap) {
      final list = snap.docs.map(StudentSummaryModel.fromFirestore).toList();
      list.sort((a, b) => b.feesDue.compareTo(a.feesDue));
      return list;
    });
  }

  // ---------------------------------------------------------------------
  // Generate a month for all active students
  // ---------------------------------------------------------------------
  Future<GenerateResult> generateMonthlyFees({
    required String schoolId,
    required String month,
    required List<ClassModel> classes,
  }) async {
    try {
      final studentsSnap = await FirestorePaths.students(schoolId)
          .where('active', isEqualTo: true)
          .limit(2000)
          .get();
      final students = studentsSnap.docs.map(StudentModel.fromFirestore).toList();

      // Fee ids are {studentId}_{month}: existing ones are simply skipped.
      final existingSnap = await FirestorePaths.fees(schoolId)
          .where('month', isEqualTo: month)
          .get();
      final existing = existingSnap.docs.map((d) => d.id).toSet();

      final classFee = {for (final c in classes) c.id: c.monthlyFee};
      final todo = <FeeModel>[];
      var noFee = 0;
      var already = 0;

      for (final s in students) {
        final id = '${s.id}_$month';
        if (existing.contains(id)) {
          already++;
          continue;
        }
        final amount = s.monthlyFee > 0 ? s.monthlyFee : (classFee[s.classId] ?? 0);
        if (amount <= 0) {
          noFee++;
          continue;
        }
        todo.add(FeeModel(
          id: id,
          studentId: s.id,
          studentName: s.name,
          classId: s.classId,
          month: month,
          amountDue: amount,
          balance: amount,
          rollNumber: s.rollNumber,
          fatherName: s.fatherName,
          fatherPhone: s.fatherPhone,
        ));
      }

      var allSynced = true;
      for (var i = 0; i < todo.length; i += chunkSize) {
        final chunk = todo.sublist(i, min(i + chunkSize, todo.length));
        final batch = _db.batch();
        var total = 0.0;
        final byClass = <String, double>{};

        for (final fee in chunk) {
          batch.set(FirestorePaths.fees(schoolId).doc(fee.id), fee.toFirestore());
          batch.set(
            FirestorePaths.studentSummary(schoolId, fee.studentId),
            StudentSummaryModel.feeDelta(
                dueChange: fee.amountDue, pendingMonthsChange: 1),
            SetOptions(merge: true),
          );
          total += fee.amountDue;
          byClass[fee.classId] = (byClass[fee.classId] ?? 0) + fee.amountDue;
        }

        batch.set(
          FirestorePaths.stats(schoolId),
          SchoolStatsModel.increments(dueChange: total),
          SetOptions(merge: true),
        );
        batch.set(
          FirestorePaths.statsMonthlyDoc(schoolId, month),
          {
            'expected': FieldValue.increment(total),
            'byClass': {
              for (final e in byClass.entries)
                e.key: {'expected': FieldValue.increment(e.value)},
            },
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );

        final synced = await FirestoreUtils.commit(batch);
        allSynced = allSynced && synced;
      }

      return GenerateResult(
        created: todo.length,
        alreadyExisted: already,
        noFeeSet: noFee,
        synced: allSynced,
      );
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  // ---------------------------------------------------------------------
  // Payments
  // ---------------------------------------------------------------------

  /// Records a (possibly partial) payment. [fee] is the document as loaded on
  /// screen; the new numbers are computed from it, so no read is needed.
  Future<PaymentResult> markAsPaid({
    required String schoolId,
    required FeeModel fee,
    required double amount,
    required String method,
    required DateTime date,
    String notes = '',
    required String by,
  }) async {
    try {
      if (amount <= 0 || amount > fee.balance + 0.001) {
        throw const AppAuthException('fee_amount_exceeds');
      }

      final payment = FeePayment(
        amount: amount,
        method: method,
        date: date,
        receiptNumber: FeeUtils.newReceiptNumber(date),
        by: by,
        notes: notes.trim(),
      );
      final newPaid = fee.amountPaid + amount;
      final newBalance = max(0.0, fee.amountDue - newPaid);
      final fully = newBalance <= 0.001;

      final paymentMonth = FeeUtils.monthKeyOf(date);
      final currentMonth = FeeUtils.monthKeyOf(DateTime.now());

      final batch = _db.batch();
      batch.update(FirestorePaths.fees(schoolId).doc(fee.id), {
        'amountPaid': newPaid,
        'balance': newBalance,
        'status': fully ? FeeStatus.paid : FeeStatus.partial,
        'paidAt': Timestamp.fromDate(date),
        'paidBy': by,
        'paymentMethod': method,
        'receiptNumber': payment.receiptNumber,
        'payments': FieldValue.arrayUnion([payment.toMap()]),
      });
      batch.set(
        FirestorePaths.studentSummary(schoolId, fee.studentId),
        StudentSummaryModel.feeDelta(
          dueChange: -amount,
          pendingMonthsChange: fully ? -1 : 0,
          lastPaidMonth: fully ? fee.month : null,
          paidNow: true,
        ),
        SetOptions(merge: true),
      );

      // New calendar month: restart "collected this month" first.
      if (await _statsMonthIsStale(schoolId, currentMonth)) {
        batch.set(
          FirestorePaths.stats(schoolId),
          SchoolStatsModel.resetMonth(monthKey: currentMonth),
          SetOptions(merge: true),
        );
      }
      batch.set(
        FirestorePaths.stats(schoolId),
        SchoolStatsModel.increments(
          collected: paymentMonth == currentMonth ? amount : 0,
          dueChange: -amount,
        ),
        SetOptions(merge: true),
      );
      batch.set(
        FirestorePaths.statsMonthlyDoc(schoolId, paymentMonth),
        StatsMonthlyModel.paymentChange(fee.classId, method, amount),
        SetOptions(merge: true),
      );

      final synced = await FirestoreUtils.commit(batch);
      final updated = fee.copyWith(
        amountPaid: newPaid,
        balance: newBalance,
        status: fully ? FeeStatus.paid : FeeStatus.partial,
        paidAt: date,
        paidBy: by,
        paymentMethod: method,
        receiptNumber: payment.receiptNumber,
        payments: [...fee.payments, payment],
      );
      return PaymentResult(updated, payment, synced);
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Owner only: undoes one payment with the exact inverse numbers.
  Future<bool> reversePayment({
    required String schoolId,
    required FeeModel fee,
    required int paymentIndex,
  }) async {
    try {
      if (paymentIndex < 0 || paymentIndex >= fee.payments.length) {
        throw const AppAuthException('err_unknown');
      }
      final removed = fee.payments[paymentIndex];
      final remaining = [...fee.payments]..removeAt(paymentIndex);

      final newPaid = max(0.0, fee.amountPaid - removed.amount);
      final newBalance = fee.amountDue - newPaid;
      final wasFullyPaid = fee.isFullyPaid;
      final status = newPaid <= 0.001 ? FeeStatus.unpaid : FeeStatus.partial;

      final paymentMonth = FeeUtils.monthKeyOf(removed.date);
      final currentMonth = FeeUtils.monthKeyOf(DateTime.now());

      final update = <String, dynamic>{
        'amountPaid': newPaid,
        'balance': newBalance,
        'status': status,
        'payments': remaining.map((p) => p.toMap()).toList(),
      };
      if (remaining.isEmpty) {
        update['paidAt'] = FieldValue.delete();
        update['paidBy'] = FieldValue.delete();
        update['paymentMethod'] = FieldValue.delete();
        update['receiptNumber'] = FieldValue.delete();
      } else {
        final last = remaining.last;
        update['paidAt'] = Timestamp.fromDate(last.date);
        update['paidBy'] = last.by;
        update['paymentMethod'] = last.method;
        update['receiptNumber'] = last.receiptNumber;
      }

      final batch = _db.batch();
      batch.update(FirestorePaths.fees(schoolId).doc(fee.id), update);
      batch.set(
        FirestorePaths.studentSummary(schoolId, fee.studentId),
        StudentSummaryModel.feeDelta(
          dueChange: removed.amount,
          pendingMonthsChange: wasFullyPaid ? 1 : 0,
        ),
        SetOptions(merge: true),
      );
      batch.set(
        FirestorePaths.stats(schoolId),
        SchoolStatsModel.increments(
          collected: paymentMonth == currentMonth ? -removed.amount : 0,
          dueChange: removed.amount,
        ),
        SetOptions(merge: true),
      );
      batch.set(
        FirestorePaths.statsMonthlyDoc(schoolId, paymentMonth),
        StatsMonthlyModel.paymentChange(fee.classId, removed.method, -removed.amount),
        SetOptions(merge: true),
      );
      return await FirestoreUtils.commit(batch);
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  Future<bool> _statsMonthIsStale(String schoolId, String currentMonth) async {
    try {
      final snap = await FirestorePaths.stats(schoolId).get();
      if (!snap.exists) return false;
      final key = (snap.data()?['monthKey'] as String?) ?? '';
      return key != currentMonth;
    } catch (_) {
      return false; // offline with nothing cached: skip the reset
    }
  }

  // ---------------------------------------------------------------------
  // Reminders
  // ---------------------------------------------------------------------

  /// After the human opened WhatsApp: stamps reminderSentAt and writes a
  /// notifications_log entry (IDs only) in ONE batch.
  Future<void> recordReminderSent({
    required String schoolId,
    required FeeModel fee,
    required String by,
  }) async {
    try {
      final batch = _db.batch();
      batch.update(FirestorePaths.fees(schoolId).doc(fee.id), {
        'reminderSentAt': FieldValue.serverTimestamp(),
      });
      batch.set(FirestorePaths.notificationsLog(schoolId).doc(), {
        'studentId': fee.studentId,
        'type': 'fee_reminder',
        'channel': 'whatsapp',
        'sentBy': by,
        'createdAt': FieldValue.serverTimestamp(),
      });
      await FirestoreUtils.commit(batch);
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  // ---------------------------------------------------------------------
  // PDFs (generated on the device, never uploaded)
  // ---------------------------------------------------------------------
  Future<Uint8List> generateReceiptPDF({
    required FeeModel fee,
    required String className,
    required SchoolModel school,
    int? paymentIndex,
  }) {
    return FeePdfService().generateReceiptPDF(
      fee: fee,
      className: className,
      school: school,
      paymentIndex: paymentIndex,
    );
  }

  Future<Uint8List> generateStatementPDF({
    required String studentName,
    required String className,
    required String rollNumber,
    required String periodLabel,
    required List<FeeModel> fees,
    required SchoolModel school,
  }) {
    return FeePdfService().generateStatementPDF(
      studentName: studentName,
      className: className,
      rollNumber: rollNumber,
      periodLabel: periodLabel,
      fees: fees,
      school: school,
    );
  }
}
