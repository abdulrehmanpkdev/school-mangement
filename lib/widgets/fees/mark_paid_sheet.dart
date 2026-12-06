import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../models/fee_model.dart';
import '../../services/auth_service.dart';
import '../../services/fee_service.dart';
import '../../utils/fee_utils.dart';
import '../../utils/format_utils.dart';

/// What the sheet returns when a payment was saved.
class MarkPaidOutcome {
  final PaymentResult result;
  final bool wantsReceipt;
  const MarkPaidOutcome(this.result, this.wantsReceipt);
}

/// Bottom sheet to record a (possibly partial) payment.
/// The Save button is disabled after the first tap so a payment can never be
/// recorded twice.
class MarkPaidSheet extends StatefulWidget {
  final String schoolId;
  final FeeModel fee;
  final String className;
  final String paidBy;

  const MarkPaidSheet({
    super.key,
    required this.schoolId,
    required this.fee,
    required this.className,
    required this.paidBy,
  });

  @override
  State<MarkPaidSheet> createState() => _MarkPaidSheetState();
}

class _MarkPaidSheetState extends State<MarkPaidSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amount =
      TextEditingController(text: widget.fee.balance.toStringAsFixed(0));
  final _notes = TextEditingController();

  String _method = FeeMethods.cash;
  DateTime _date = DateTime.now();
  bool _receipt = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(now.year - 1),
      lastDate: now,
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final amount = double.parse(_amount.text.replaceAll(',', '').trim());
      final result = await FeeService().markAsPaid(
        schoolId: widget.schoolId,
        fee: widget.fee,
        amount: amount,
        method: _method,
        date: _date,
        notes: _notes.text,
        by: widget.paidBy,
      );
      if (mounted) Navigator.pop(context, MarkPaidOutcome(result, _receipt));
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = AuthService.mapError(e).message;
          _saving = false; // allow a corrected retry after an error
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fee = widget.fee;
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('fee_record_payment'.tr(),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                '${fee.studentName}  ·  ${widget.className}  ·  ${Fmt.monthLabel(fee.month)}',
                style: const TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _Info(label: 'fee_amount_due_label'.tr(), value: Fmt.pkr(fee.amountDue)),
                  ),
                  Expanded(
                    child: _Info(label: 'fee_paid_label'.tr(), value: Fmt.pkr(fee.amountPaid)),
                  ),
                  Expanded(
                    child: _Info(
                      label: 'fee_balance_label'.tr(),
                      value: Fmt.pkr(fee.balance),
                      color: AppColors.error,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _amount,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'fee_amount'.tr(),
                  prefixText: 'PKR ',
                  border: const OutlineInputBorder(),
                ),
                validator: (v) {
                  final n = double.tryParse((v ?? '').replaceAll(',', '').trim());
                  if (n == null || n <= 0) return 'err_invalid_amount'.tr();
                  if (n > fee.balance + 0.001) return 'fee_amount_exceeds'.tr();
                  return null;
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _method,
                decoration: InputDecoration(
                  labelText: 'fee_method'.tr(),
                  border: const OutlineInputBorder(),
                ),
                items: FeeMethods.all
                    .map((m) => DropdownMenuItem(
                        value: m, child: Text(FeeMethods.labelKey(m).tr())))
                    .toList(),
                onChanged: _saving ? null : (v) => setState(() => _method = v ?? _method),
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: _saving ? null : _pickDate,
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'fee_pay_date'.tr(),
                    border: const OutlineInputBorder(),
                    suffixIcon: const Icon(Icons.calendar_today, size: 18),
                  ),
                  child: Text(Fmt.date(_date)),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notes,
                decoration: InputDecoration(
                  labelText: 'fee_notes'.tr(),
                  border: const OutlineInputBorder(),
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _receipt,
                onChanged: _saving ? null : (v) => setState(() => _receipt = v ?? true),
                title: Text('fee_generate_receipt'.tr()),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              if (_error != null) ...[
                Text(_error!,
                    style: const TextStyle(color: AppColors.error),
                    textAlign: TextAlign.center),
                const SizedBox(height: 8),
              ],
              ElevatedButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Text('save'.tr()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Info extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  const _Info({required this.label, required this.value, this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
        const SizedBox(height: 2),
        Text(value,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: color)),
      ],
    );
  }
}
