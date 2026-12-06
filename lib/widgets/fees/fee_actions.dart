import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/fee_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/fee_service.dart';
import '../../services/student_service.dart';
import '../../services/whatsapp_service.dart';
import '../../utils/fee_utils.dart';
import '../../utils/format_utils.dart';
import '../../utils/pdf_share.dart';
import 'mark_paid_sheet.dart';

/// Actions shared by the fee dashboard and the fee history screen.
class FeeActions {
  FeeActions._();

  static final FeeService _service = FeeService();

  static void snack(BuildContext context, String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Opens the "record payment" sheet. Returns true when a payment was saved.
  static Future<bool> markPaid(
      BuildContext context, FeeModel fee, String className) async {
    final auth = context.read<AuthProvider>();
    final schoolId = auth.schoolId;
    if (schoolId == null) return false;

    final outcome = await showModalBottomSheet<MarkPaidOutcome>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => MarkPaidSheet(
        schoolId: schoolId,
        fee: fee,
        className: className,
        paidBy: auth.firebaseUser?.uid ?? '',
      ),
    );
    if (outcome == null || !context.mounted) return false;

    snack(context,
        outcome.result.synced ? 'fee_payment_saved'.tr() : 'saved_offline'.tr());
    if (outcome.wantsReceipt) {
      await shareReceipt(
        context,
        outcome.result.fee,
        className,
        paymentIndex: outcome.result.fee.payments.length - 1,
      );
    }
    return true;
  }

  static Future<void> shareReceipt(
    BuildContext context,
    FeeModel fee,
    String className, {
    int? paymentIndex,
  }) async {
    final school = context.read<AuthProvider>().school;
    if (school == null) return;
    try {
      final bytes = await _service.generateReceiptPDF(
        fee: fee,
        className: className,
        school: school,
        paymentIndex: paymentIndex,
      );
      final number = (paymentIndex != null && paymentIndex < fee.payments.length)
          ? fee.payments[paymentIndex].receiptNumber
          : (fee.receiptNumber ?? fee.id);
      await PdfShare.share(bytes, 'receipt_$number.pdf',
          message: '${school.name} - ${fee.studentName} (${Fmt.monthLabel(fee.month)})');
    } catch (_) {
      snack(context, 'fee_receipt_failed'.tr());
    }
  }

  /// One payment: share directly. Several payments: pick one first.
  static Future<void> chooseReceipt(
      BuildContext context, FeeModel fee, String className) async {
    if (fee.payments.isEmpty) return;
    if (fee.payments.length == 1) {
      return shareReceipt(context, fee, className, paymentIndex: 0);
    }
    final index = await _pickPayment(context, fee, 'fee_choose_receipt'.tr());
    if (index == null || !context.mounted) return;
    await shareReceipt(context, fee, className, paymentIndex: index);
  }

  static Future<int?> _pickPayment(
      BuildContext context, FeeModel fee, String title) {
    return showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 360,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (var i = 0; i < fee.payments.length; i++)
                ListTile(
                  dense: true,
                  title: Text(Fmt.pkr(fee.payments[i].amount)),
                  subtitle: Text(
                      '${Fmt.date(fee.payments[i].date)}  ·  ${fee.payments[i].receiptNumber}'),
                  onTap: () => Navigator.pop(ctx, i),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('cancel'.tr())),
        ],
      ),
    );
  }

  /// Owner only: reverse one payment (exact inverse numbers).
  static Future<void> reverse(BuildContext context, FeeModel fee) async {
    final auth = context.read<AuthProvider>();
    final schoolId = auth.schoolId;
    if (schoolId == null || !auth.isOwner || fee.payments.isEmpty) return;

    final index = fee.payments.length == 1
        ? 0
        : await _pickPayment(context, fee, 'fee_reverse'.tr());
    if (index == null || !context.mounted) return;

    final payment = fee.payments[index];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text('fee_reverse_confirm'.tr(namedArgs: {
          'amount': Fmt.pkr(payment.amount),
          'receipt': payment.receiptNumber,
        })),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr())),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('fee_reverse'.tr()),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.reversePayment(
          schoolId: schoolId, fee: fee, paymentIndex: index);
      snack(context, 'fee_reversed'.tr());
    } catch (e) {
      snack(context, AuthService.mapError(e).message);
    }
  }

  /// Opens WhatsApp with the reminder (the human taps Send), then stamps
  /// reminderSentAt and logs it. Returns true when WhatsApp was opened.
  static Future<bool> whatsAppReminder(
      BuildContext context, FeeModel fee, String className) async {
    final auth = context.read<AuthProvider>();
    final schoolId = auth.schoolId;
    final school = auth.school;
    if (schoolId == null || school == null) return false;

    try {
      var phone = fee.fatherPhone;
      var father = fee.fatherName;
      if (phone.isEmpty) {
        // Older fee record without the copied phone: read the student once.
        final student = await StudentService().getStudentById(schoolId, fee.studentId);
        phone = student?.fatherPhone ?? '';
        father = student?.fatherName ?? father;
      }
      if (phone.isEmpty) {
        snack(context, 'fee_no_phone'.tr());
        return false;
      }

      final message = const WhatsAppService().buildFeeReminderMessage(
        fatherName: father,
        studentName: fee.studentName,
        className: className,
        monthLabel: Fmt.monthLabel(fee.month),
        balance: fee.balance,
        dueDate: FeeUtils.dueDateFor(fee.month, school.feeDueDay),
        institution: school.name,
      );
      await const WhatsAppService().openWhatsApp(phone, message);
      await _service.recordReminderSent(
        schoolId: schoolId,
        fee: fee,
        by: auth.firebaseUser?.uid ?? '',
      );
      return true;
    } catch (e) {
      snack(context, AuthService.mapError(e).message);
      return false;
    }
  }
}
