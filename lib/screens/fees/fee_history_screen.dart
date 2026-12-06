import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/fee_model.dart';
import '../../models/student_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/class_service.dart';
import '../../services/fee_service.dart';
import '../../services/student_service.dart';
import '../../utils/academic_year_utils.dart';
import '../../utils/format_utils.dart';
import '../../utils/pdf_share.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';
import '../../widgets/fees/fee_actions.dart';

/// Fee history of ONE student: the current academic year first, "load
/// earlier year" on demand, totals and a statement PDF. With [unpaidOnly]
/// it shows only the unpaid / partly paid months (any year).
class FeeHistoryScreen extends StatefulWidget {
  final String studentId;
  final bool unpaidOnly;
  const FeeHistoryScreen({super.key, required this.studentId, this.unpaidOnly = false});

  @override
  State<FeeHistoryScreen> createState() => _FeeHistoryScreenState();
}

class _FeeHistoryScreenState extends State<FeeHistoryScreen> {
  final _fees = FeeService();

  StudentModel? _student;
  String _className = '';
  final List<FeeModel> _list = [];
  final List<String> _yearsLoaded = [];
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initialLoad();
  }

  Future<void> _initialLoad() async {
    final auth = context.read<AuthProvider>();
    final schoolId = auth.schoolId;
    final school = auth.school;
    if (schoolId == null || school == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _list.clear();
      _yearsLoaded.clear();
    });
    try {
      _student = await StudentService().getStudentById(schoolId, widget.studentId);
      if (_student != null) {
        final classes = await ClassService().loadClasses(schoolId);
        for (final c in classes) {
          if (c.id == _student!.classId) _className = c.name;
        }
      }
      if (widget.unpaidOnly) {
        _list.addAll(await _fees.getUnpaidFees(schoolId, widget.studentId));
      } else {
        final label = AcademicYearUtils.currentLabel(school);
        await _loadYear(schoolId, school.academicYearStartMonth, label);
      }
    } catch (e) {
      _error = AuthService.mapError(e).message;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadYear(String schoolId, int startMonth, String label) async {
    final months = AcademicYearUtils.monthKeys(label, startMonth);
    final fees = await _fees.getStudentFeeHistory(
      schoolId,
      widget.studentId,
      fromMonth: months.first,
      toMonth: months.last,
    );
    _list
      ..addAll(fees)
      ..sort((a, b) => b.month.compareTo(a.month));
    _yearsLoaded.add(label);
  }

  Future<void> _loadEarlier() async {
    final auth = context.read<AuthProvider>();
    final schoolId = auth.schoolId;
    final school = auth.school;
    if (schoolId == null || school == null || _yearsLoaded.isEmpty || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final previous = AcademicYearUtils.previousLabel(
          _yearsLoaded.last, school.academicYearStartMonth);
      await _loadYear(schoolId, school.academicYearStartMonth, previous);
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    }
    if (mounted) setState(() => _loadingMore = false);
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _statement() async {
    final school = context.read<AuthProvider>().school;
    final student = _student;
    if (school == null || student == null || _list.isEmpty) return;
    try {
      final period = widget.unpaidOnly
          ? 'fee_history_unpaid'.tr()
          : _yearsLoaded.reversed.map((y) => y).join(', ');
      final bytes = await _fees.generateStatementPDF(
        studentName: student.name,
        className: _className,
        rollNumber: student.rollNumber,
        periodLabel: period,
        fees: _list,
        school: school,
      );
      await PdfShare.share(bytes, 'statement_${student.rollNumber}_${student.name}.pdf'
          .replaceAll(' ', '_'));
    } catch (_) {
      _snack('fee_receipt_failed'.tr());
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final canCollect = auth.isOwner || auth.isTeacher;

    return Scaffold(
      appBar: AppBar(
        title: Text(_student?.name ?? 'fee_history_title'.tr()),
        actions: [
          IconButton(
            tooltip: 'fee_statement'.tr(),
            icon: const Icon(Icons.picture_as_pdf),
            onPressed: (_list.isEmpty || _student == null) ? null : _statement,
          ),
        ],
      ),
      body: Builder(builder: (context) {
        if (_loading) return LoadingIndicator(message: 'loading'.tr());
        if (_error != null) return AppErrorWidget(message: _error!, onRetry: _initialLoad);
        if (_student == null) {
          return EmptyState(icon: Icons.person_off, title: 'student_not_found'.tr());
        }

        final totalDue = _list.fold<double>(0, (s, f) => s + f.amountDue);
        final totalPaid = _list.fold<double>(0, (s, f) => s + f.amountPaid);
        final totalBalance = _list.fold<double>(0, (s, f) => s + f.balance);

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Text(
                  [
                    if (_className.isNotEmpty) _className,
                    'roll_short'.tr(namedArgs: {'roll': _student!.rollNumber}),
                    if (!widget.unpaidOnly && _yearsLoaded.isNotEmpty)
                      'fee_year'.tr(namedArgs: {'label': _yearsLoaded.first}),
                  ].join('  ·  '),
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _Total('fee_total_due'.tr(), totalDue, null),
                    _Total('fee_total_paid'.tr(), totalPaid, AppColors.success),
                    _Total('fee_total_balance'.tr(), totalBalance,
                        totalBalance > 0 ? AppColors.error : AppColors.success),
                  ],
                ),
                const SizedBox(height: 8),
                if (_list.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 40),
                    child: EmptyState(
                        icon: Icons.receipt_long_outlined, title: 'no_fees'.tr()),
                  ),
                for (final fee in _list) _historyTile(fee, canCollect, auth.isOwner),
                if (!widget.unpaidOnly)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Center(
                      child: _loadingMore
                          ? const CircularProgressIndicator()
                          : OutlinedButton(
                              onPressed: _loadEarlier,
                              child: Text('fee_load_earlier_year'.tr()),
                            ),
                    ),
                  ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _historyTile(FeeModel fee, bool canCollect, bool isOwner) {
    late final Color color;
    late final String label;
    if (fee.isFullyPaid) {
      color = AppColors.success;
      label = 'fee_paid'.tr();
    } else if (fee.amountPaid > 0) {
      color = AppColors.warning;
      label = 'fee_partial'.tr();
    } else {
      color = AppColors.error;
      label = 'fee_unpaid'.tr();
    }

    return Card(
      child: ListTile(
        title: Text(Fmt.monthLabel(fee.month)),
        subtitle: Text('fee_row'.tr(namedArgs: {
          'due': Fmt.pkr(fee.amountDue),
          'paid': Fmt.pkr(fee.amountPaid),
        })),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Chip(
              visualDensity: VisualDensity.compact,
              side: BorderSide.none,
              backgroundColor: color.withValues(alpha: 0.14),
              label: Text(label,
                  style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w700)),
            ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                switch (v) {
                  case 'pay':
                    if (await FeeActions.markPaid(context, fee, _className)) _initialLoad();
                    break;
                  case 'receipt':
                    await FeeActions.chooseReceipt(context, fee, _className);
                    break;
                  case 'reverse':
                    await FeeActions.reverse(context, fee);
                    _initialLoad();
                    break;
                }
              },
              itemBuilder: (_) => [
                if (canCollect && !fee.isFullyPaid)
                  PopupMenuItem(value: 'pay', child: Text('fee_mark_paid'.tr())),
                if (fee.hasPayments)
                  PopupMenuItem(value: 'receipt', child: Text('fee_receipt'.tr())),
                if (isOwner && fee.hasPayments)
                  PopupMenuItem(value: 'reverse', child: Text('fee_reverse'.tr())),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Total extends StatelessWidget {
  final String label;
  final double value;
  final Color? color;
  const _Total(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          child: Column(
            children: [
              Text(label,
                  style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                  textAlign: TextAlign.center),
              const SizedBox(height: 4),
              FittedBox(
                child: Text(Fmt.pkr(value),
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: color)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
