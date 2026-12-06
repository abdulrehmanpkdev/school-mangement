import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/class_model.dart';
import '../../models/fee_model.dart';
import '../../models/student_summary_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/class_service.dart';
import '../../services/fee_service.dart';
import '../../services/push_sender_client.dart';
import '../../utils/fee_utils.dart';
import '../../utils/format_utils.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';
import '../../widgets/fees/fee_actions.dart';

/// Fee dashboard: one month at a time (one query) plus an "Outstanding"
/// tab built from the small student summaries.
class FeeDashboardScreen extends StatefulWidget {
  const FeeDashboardScreen({super.key});

  @override
  State<FeeDashboardScreen> createState() => _FeeDashboardScreenState();
}

class _FeeDashboardScreenState extends State<FeeDashboardScreen> {
  final _fees = FeeService();
  final _classes = ClassService();

  String _month = FeeUtils.monthKeyOf(DateTime.now());
  String? _classId; // null = all classes

  Stream<List<ClassModel>>? _classStream;
  Stream<List<FeeModel>>? _feeStream;
  String? _feeStreamFor;
  Stream<List<StudentSummaryModel>>? _pendingStream;

  bool _generating = false;
  bool _pushing = false;
  bool _online = true;
  StreamSubscription<List<ConnectivityResult>>? _connSub;

  @override
  void initState() {
    super.initState();
    Connectivity().checkConnectivity().then((r) {
      if (mounted) setState(() => _online = !r.contains(ConnectivityResult.none));
    });
    _connSub = Connectivity().onConnectivityChanged.listen((r) {
      if (mounted) setState(() => _online = !r.contains(ConnectivityResult.none));
    });
  }

  @override
  void dispose() {
    _connSub?.cancel();
    super.dispose();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // ------------------------------------------------------------------
  // Actions
  // ------------------------------------------------------------------
  Future<void> _generate(String schoolId, List<ClassModel> classes) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text('fee_generate_confirm'
            .tr(namedArgs: {'month': Fmt.monthLabel(_month)})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr())),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text('fee_generate'.tr())),
        ],
      ),
    );
    if (ok != true || _generating) return;

    setState(() => _generating = true);
    try {
      final r = await _fees.generateMonthlyFees(
        schoolId: schoolId,
        month: _month,
        classes: classes,
      );
      if (r.created == 0) {
        _snack('fee_generated_none'.tr());
      } else {
        final base = 'fee_generated'.tr(namedArgs: {
          'created': '${r.created}',
          'existing': '${r.alreadyExisted}',
        });
        _snack(r.noFeeSet > 0
            ? '$base  ${'fee_generate_nofee'.tr(namedArgs: {'n': '${r.noFeeSet}'})}'
            : base);
      }
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _pushReminders(String schoolId, List<FeeModel> unpaid) async {
    if (unpaid.isEmpty) {
      _snack('fee_push_none'.tr());
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text('fee_push_confirm'.tr(namedArgs: {'count': '${unpaid.length}'})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr())),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text('fee_push_send'.tr())),
        ],
      ),
    );
    if (ok != true || _pushing) return;

    setState(() => _pushing = true);
    try {
      final result = await PushSenderClient().sendPush(
        schoolId: schoolId,
        type: 'fee_reminder',
        studentIds: unpaid.map((f) => f.studentId).toSet().toList(),
      );
      _snack('fee_push_result'.tr(namedArgs: {
        'ok': '${result.successCount}',
        'failed': '${result.failureCount}',
      }));
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    } finally {
      if (mounted) setState(() => _pushing = false);
    }
  }

  // ------------------------------------------------------------------
  // Build
  // ------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final schoolId = auth.schoolId;
    if (schoolId == null) return LoadingIndicator(message: 'loading'.tr());

    _classStream ??= _classes.watchClasses(schoolId);
    if (_feeStreamFor != _month || _feeStream == null) {
      _feeStreamFor = _month;
      _feeStream = _fees.watchFeesByMonth(schoolId, _month);
    }
    _pendingStream ??= _fees.getPendingFees(schoolId);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: StreamBuilder<List<ClassModel>>(
        stream: _classStream,
        builder: (context, classSnap) {
          if (classSnap.hasError) {
            return AppErrorWidget(
                message: AuthService.mapError(classSnap.error!).message);
          }
          if (!classSnap.hasData) return LoadingIndicator(message: 'loading'.tr());
          final classes = classSnap.data!;
          final classNames = {for (final c in classes) c.id: c.name};

          return DefaultTabController(
            length: 2,
            child: Column(
              children: [
                TabBar(
                  labelColor: AppColors.primary,
                  tabs: [
                    Tab(text: 'fee_tab_month'.tr()),
                    Tab(text: 'fee_tab_outstanding'.tr()),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _buildMonthTab(auth, schoolId, classes, classNames),
                      _buildOutstandingTab(classNames),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------------
  // Month tab
  // ------------------------------------------------------------------
  Widget _buildMonthTab(AuthProvider auth, String schoolId, List<ClassModel> classes,
      Map<String, String> classNames) {
    final dueDay = auth.school?.feeDueDay ?? 10;
    final canCollect = auth.isOwner || auth.isTeacher;

    return StreamBuilder<List<FeeModel>>(
      stream: _feeStream,
      builder: (context, snap) {
        if (snap.hasError) {
          return AppErrorWidget(message: AuthService.mapError(snap.error!).message);
        }
        if (!snap.hasData) return LoadingIndicator(message: 'loading'.tr());

        final all = snap.data!;
        final visible = (_classId == null
                ? all
                : all.where((f) => f.classId == _classId).toList())
          ..sort((a, b) {
            // Unpaid first, then by class and roll number.
            final pa = a.isFullyPaid ? 1 : 0;
            final pb = b.isFullyPaid ? 1 : 0;
            if (pa != pb) return pa.compareTo(pb);
            final c = (classNames[a.classId] ?? '').compareTo(classNames[b.classId] ?? '');
            if (c != 0) return c;
            final x = int.tryParse(a.rollNumber);
            final y = int.tryParse(b.rollNumber);
            if (x != null && y != null) return x.compareTo(y);
            return a.studentName.compareTo(b.studentName);
          });

        double expected = 0, collected = 0, pending = 0, overdue = 0;
        for (final f in visible) {
          expected += f.amountDue;
          collected += f.amountPaid;
          pending += f.balance;
          if (FeeUtils.isOverdue(f, dueDay)) overdue += f.balance;
        }
        final unpaid = visible.where((f) => f.balance > 0.001).toList();

        return Column(
          children: [
            _monthSelector(),
            _classChips(classes),
            _summaryCards(expected, collected, pending, overdue),
            _actionBar(auth, schoolId, classes, unpaid),
            const SizedBox(height: 4),
            Expanded(
              child: visible.isEmpty
                  ? _emptyMonth(auth, schoolId, classes)
                  : Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 820),
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                          itemCount: visible.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 6),
                          itemBuilder: (context, i) => _FeeTile(
                            fee: visible[i],
                            className: classNames[visible[i].classId] ?? '',
                            dueDay: dueDay,
                            canCollect: canCollect,
                            isOwner: auth.isOwner,
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _monthSelector() {
    final thisMonth = FeeUtils.monthKeyOf(DateTime.now());
    final nextMonth = FeeUtils.shiftMonth(thisMonth, 1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            onPressed: () => setState(() => _month = FeeUtils.shiftMonth(_month, -1)),
          ),
          InkWell(
            onTap: () => setState(() => _month = thisMonth),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(Fmt.monthLabel(_month),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            onPressed: _month.compareTo(nextMonth) >= 0
                ? null
                : () => setState(() => _month = FeeUtils.shiftMonth(_month, 1)),
          ),
        ],
      ),
    );
  }

  Widget _classChips(List<ClassModel> classes) {
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: ChoiceChip(
              label: Text('all_classes'.tr()),
              selected: _classId == null,
              onSelected: (_) => setState(() => _classId = null),
            ),
          ),
          for (final c in classes)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ChoiceChip(
                label: Text(c.name),
                selected: _classId == c.id,
                onSelected: (_) => setState(() => _classId = c.id),
              ),
            ),
        ],
      ),
    );
  }

  Widget _summaryCards(double expected, double collected, double pending, double overdue) {
    Widget card(String label, double value, Color color) => Expanded(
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
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700, color: color)),
                  ),
                ],
              ),
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(9, 4, 9, 0),
      child: Row(
        children: [
          card('fee_expected'.tr(), expected, AppColors.textPrimary),
          card('fee_collected'.tr(), collected, AppColors.success),
          card('fee_pending'.tr(), pending, AppColors.warning),
          card('fee_overdue'.tr(), overdue, AppColors.error),
        ],
      ),
    );
  }

  Widget _actionBar(AuthProvider auth, String schoolId, List<ClassModel> classes,
      List<FeeModel> unpaid) {
    final canCollect = auth.isOwner || auth.isTeacher;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        alignment: WrapAlignment.center,
        children: [
          if (auth.isOwner)
            FilledButton.icon(
              onPressed: _generating ? null : () => _generate(schoolId, classes),
              icon: _generating
                  ? const SizedBox(
                      height: 16,
                      width: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.playlist_add),
              label: Text('fee_generate'.tr()),
            ),
          if (canCollect)
            OutlinedButton.icon(
              onPressed: unpaid.isEmpty
                  ? null
                  : () => context.push('/fees/reminders/$_month'),
              icon: const Icon(Icons.chat),
              label: Text('fee_send_reminders'.tr()),
            ),
          if (canCollect)
            Tooltip(
              message: _online ? '' : 'err_push_offline'.tr(),
              child: OutlinedButton.icon(
                onPressed: (_online && !_pushing) ? () => _pushReminders(schoolId, unpaid) : null,
                icon: _pushing
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.notifications_active_outlined),
                label: Text('fee_push_button'.tr()),
              ),
            ),
        ],
      ),
    );
  }

  Widget _emptyMonth(AuthProvider auth, String schoolId, List<ClassModel> classes) {
    return ListView(
      children: [
        const SizedBox(height: 40),
        EmptyState(
          icon: Icons.receipt_long_outlined,
          title: 'fee_no_records'.tr(),
          subtitle: auth.isOwner ? 'fee_no_records_hint'.tr() : null,
        ),
      ],
    );
  }

  // ------------------------------------------------------------------
  // Outstanding tab (all months, from the summaries)
  // ------------------------------------------------------------------
  Widget _buildOutstandingTab(Map<String, String> classNames) {
    return StreamBuilder<List<StudentSummaryModel>>(
      stream: _pendingStream,
      builder: (context, snap) {
        if (snap.hasError) {
          return AppErrorWidget(message: AuthService.mapError(snap.error!).message);
        }
        if (!snap.hasData) return LoadingIndicator(message: 'loading'.tr());
        final list = snap.data!.where((s) => s.isActive).toList();
        if (list.isEmpty) {
          return EmptyState(
              icon: Icons.verified_outlined, title: 'fee_none_outstanding'.tr());
        }
        final total = list.fold<double>(0, (s, e) => s + e.feesDue);
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'fee_outstanding_total'.tr(namedArgs: {'amount': Fmt.pkr(total)}),
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.error),
              ),
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (context, i) {
                      final s = list[i];
                      return Card(
                        margin: EdgeInsets.zero,
                        child: ListTile(
                          title: Text(s.studentName),
                          subtitle: Text([
                            classNames[s.classId] ?? '',
                            'roll_short'.tr(namedArgs: {'roll': s.rollNumber}),
                            'fee_outstanding_months'
                                .tr(namedArgs: {'n': '${s.pendingFeeMonths}'}),
                          ].where((e) => e.isNotEmpty).join('  ·  ')),
                          trailing: Text(Fmt.pkr(s.feesDue),
                              style: const TextStyle(
                                  color: AppColors.error, fontWeight: FontWeight.w700)),
                          onTap: () => context.push(
                              '/fees/history/${s.studentId}?unpaid=1'),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// One fee row
// ---------------------------------------------------------------------------
class _FeeTile extends StatelessWidget {
  final FeeModel fee;
  final String className;
  final int dueDay;
  final bool canCollect;
  final bool isOwner;

  const _FeeTile({
    required this.fee,
    required this.className,
    required this.dueDay,
    required this.canCollect,
    required this.isOwner,
  });

  @override
  Widget build(BuildContext context) {
    final overdue = FeeUtils.isOverdue(fee, dueDay);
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
      label = overdue ? 'fee_overdue'.tr() : 'fee_unpaid'.tr();
    }

    final reminded = fee.reminderSentAt;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          if (canCollect && !fee.isFullyPaid) {
            FeeActions.markPaid(context, fee, className);
          } else {
            context.push('/fees/history/${fee.studentId}');
          }
        },
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 5, color: color),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(fee.studentName,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text(
                        [
                          className,
                          'roll_short'.tr(namedArgs: {'roll': fee.rollNumber}),
                        ].where((e) => e.trim().isNotEmpty).join('  ·  '),
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'fee_row'.tr(namedArgs: {
                          'due': Fmt.pkr(fee.amountDue),
                          'paid': Fmt.pkr(fee.amountPaid),
                        }),
                        style: const TextStyle(fontSize: 12),
                      ),
                      if (reminded != null)
                        Text(
                          'fee_reminder_sent_at'.tr(namedArgs: {'date': Fmt.date(reminded)}),
                          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Chip(
                      visualDensity: VisualDensity.compact,
                      side: BorderSide.none,
                      backgroundColor: color.withValues(alpha: 0.14),
                      label: Text(label,
                          style: TextStyle(
                              fontSize: 11, color: color, fontWeight: FontWeight.w700)),
                    ),
                    Text(Fmt.pkr(fee.balance),
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: fee.isFullyPaid ? AppColors.success : color)),
                  ],
                ),
              ),
              if (canCollect && !fee.isFullyPaid)
                IconButton(
                  tooltip: 'fee_whatsapp'.tr(),
                  icon: const Icon(Icons.chat, color: Color(0xFF25D366)),
                  onPressed: () => FeeActions.whatsAppReminder(context, fee, className),
                ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  switch (v) {
                    case 'pay':
                      FeeActions.markPaid(context, fee, className);
                      break;
                    case 'receipt':
                      FeeActions.chooseReceipt(context, fee, className);
                      break;
                    case 'history':
                      context.push('/fees/history/${fee.studentId}');
                      break;
                    case 'reverse':
                      FeeActions.reverse(context, fee);
                      break;
                  }
                },
                itemBuilder: (_) => [
                  if (canCollect && !fee.isFullyPaid)
                    PopupMenuItem(value: 'pay', child: Text('fee_mark_paid'.tr())),
                  if (fee.hasPayments)
                    PopupMenuItem(value: 'receipt', child: Text('fee_receipt'.tr())),
                  PopupMenuItem(value: 'history', child: Text('fee_history_title'.tr())),
                  if (isOwner && fee.hasPayments)
                    PopupMenuItem(value: 'reverse', child: Text('fee_reverse'.tr())),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
