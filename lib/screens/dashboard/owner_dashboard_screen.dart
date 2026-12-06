import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/class_model.dart';
import '../../models/fee_model.dart';
import '../../models/school_stats_model.dart';
import '../../models/stats_monthly_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/dashboard_service.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';
import '../../widgets/common/stat_card.dart';
import 'reports_screen.dart';

class OwnerDashboardScreen extends StatefulWidget {
  const OwnerDashboardScreen({super.key});

  @override
  State<OwnerDashboardScreen> createState() => _OwnerDashboardScreenState();
}

class _OwnerDashboardScreenState extends State<OwnerDashboardScreen> {
  final _dashboardService = DashboardService();
  StatsMonthlyModel? _currentMonthStats;
  List<FeeModel> _recentPayments = [];
  int _studentsWithDues = 0;
  List<ClassModel> _classes = [];
  Map<String, bool> _attendanceMarked = {};
  bool _loadingExtras = true;

  @override
  void initState() {
    super.initState();
    _loadExtras();
  }

  Future<void> _loadExtras() async {
    final schoolId = context.read<AuthProvider>().schoolId;
    if (schoolId == null) return;

    try {
      final results = await Future.wait([
        _dashboardService.getCurrentMonthStats(schoolId),
        _dashboardService.getRecentPayments(schoolId),
        _dashboardService.countStudentsWithDues(schoolId),
        _dashboardService.getClasses(schoolId),
      ]);

      _currentMonthStats = results[0] as StatsMonthlyModel?;
      _recentPayments = results[1] as List<FeeModel>;
      _studentsWithDues = results[2] as int;
      _classes = results[3] as List<ClassModel>;

      // Check attendance status for each class in parallel
      final markedStatuses = await Future.wait(
        _classes.map((cls) => _dashboardService.isAttendanceMarkedToday(schoolId, cls.id)),
      );
      final marked = <String, bool>{};
      for (var i = 0; i < _classes.length; i++) {
        marked[_classes[i].id] = markedStatuses[i];
      }

      if (mounted) {
        setState(() {
          _attendanceMarked = marked;
          _loadingExtras = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loadingExtras = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final schoolId = context.watch<AuthProvider>().schoolId;
    if (schoolId == null) {
      return const Scaffold(
        body: Center(child: Text('No school selected')),
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: StreamBuilder<SchoolStatsModel>(
        stream: _dashboardService.watchCurrentStats(schoolId),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: AppErrorWidget(
                message: 'Failed to load dashboard',
                onRetry: () => setState(() {}),
              ),
            );
          }

          if (!snapshot.hasData) {
            return const Center(child: LoadingIndicator());
          }

          final stats = snapshot.data!;
          return RefreshIndicator(
            onRefresh: _loadExtras,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildHeader(),
                const SizedBox(height: 16),
                _buildStatsCards(stats),
                const SizedBox(height: 16),
                _buildQuickActions(),
                const SizedBox(height: 16),
                if (_loadingExtras)
                  const Center(
                      child: Padding(
                    padding: EdgeInsets.all(24),
                    child: LoadingIndicator(),
                  ))
                else ...[
                  _buildAttendanceStatus(stats),
                  const SizedBox(height: 16),
                  _buildRecentPayments(),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'dashboard_title'.tr(),
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                DateFormat('EEEE, d MMMM yyyy').format(DateTime.now()),
                style: const TextStyle(
                    fontSize: 14, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        OutlinedButton.icon(
          onPressed: () => context.push('/reports'),
          icon: const Icon(Icons.bar_chart),
          label: Text('reports_title'.tr()),
        ),
      ],
    );
  }

  Widget _buildStatsCards(SchoolStatsModel stats) {
    final currentMonthExpected = _currentMonthStats?.expected ?? 0;
    final currentMonthCollected = _currentMonthStats?.collected ?? 0;
    final collectionPct = currentMonthExpected > 0
        ? (currentMonthCollected / currentMonthExpected * 100).toStringAsFixed(0)
        : '0';

    final presentToday = stats.presentTodayShown;
    final absentToday = stats.absentTodayShown;
    final totalMarked = presentToday + absentToday;
    final attendancePct = totalMarked > 0
        ? ((presentToday / totalMarked) * 100).toStringAsFixed(0)
        : '0';

    final markedClassCount = _attendanceMarked.values.where((m) => m).length;
    final totalClassCount = _classes.length;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: StatCard(
                label: 'active_students'.tr(),
                value: '${stats.activeStudents}',
                icon: Icons.people,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: StatCard(
                label: 'fees_collected_month'.tr(),
                value:
                    'PKR ${NumberFormat('#,##0').format(currentMonthCollected)}',
                icon: Icons.payments,
                color: AppColors.success,
              ),
            ),
          ],
        ),
        if (currentMonthExpected > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4, right: 8),
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                '$collectionPct% of expected',
                style:
                    const TextStyle(fontSize: 11, color: AppColors.textSecondary),
              ),
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: StatCard(
                label: 'fees_pending'.tr(),
                value: 'PKR ${NumberFormat('#,##0').format(stats.feesDueTotal)}',
                icon: Icons.account_balance_wallet,
                color: AppColors.warning,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: StatCard(
                label: 'attendance_today'.tr(),
                value: '$attendancePct%',
                icon: Icons.check_circle,
                color: AppColors.info,
              ),
            ),
          ],
        ),
        if (totalMarked > 0 || totalClassCount > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                if (totalMarked > 0)
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        '$_studentsWithDues students',
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.textSecondary),
                      ),
                    ),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      '$markedClassCount of $totalClassCount classes marked',
                      style: const TextStyle(
                          fontSize: 11, color: AppColors.textSecondary),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildQuickActions() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'quick_actions'.tr(),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _ActionChip(
                  label: 'mark_attendance'.tr(),
                  icon: Icons.check_box,
                  onTap: () => context.go('/attendance'),
                ),
                _ActionChip(
                  label: 'collect_fee'.tr(),
                  icon: Icons.payment,
                  onTap: () => context.go('/fees'),
                ),
                _ActionChip(
                  label: 'add_student'.tr(),
                  icon: Icons.person_add,
                  onTap: () => context.go('/students/add'),
                ),
                _ActionChip(
                  label: 'send_reminders'.tr(),
                  icon: Icons.notifications,
                  onTap: () => context.go('/fees/reminders'),
                ),
                _ActionChip(
                  label: 'rollover_title'.tr(),
                  icon: Icons.calendar_today,
                  onTap: () => context.go('/rollover'),
                ),
                _ActionChip(
                  label: 'export_title'.tr(),
                  icon: Icons.file_download,
                  onTap: () => context.go('/export'),
                ),
                _ActionChip(
                  label: 'subscription_label'.tr(),
                  icon: Icons.info,
                  onTap: () => context.go('/subscription'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAttendanceStatus(SchoolStatsModel stats) {
    if (_classes.isEmpty) {
      return const SizedBox.shrink();
    }

    final unmarkedClasses =
        _classes.where((c) => !(_attendanceMarked[c.id] ?? false)).toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.calendar_today, size: 20),
                const SizedBox(width: 8),
                Text(
                  'today_attendance_status'.tr(),
                  style:
                      const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (unmarkedClasses.isEmpty)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle,
                        color: AppColors.success, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'All classes marked for today',
                        style: const TextStyle(color: AppColors.success),
                      ),
                    ),
                  ],
                ),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Unmarked classes (${unmarkedClasses.length}):',
                    style: const TextStyle(
                        fontSize: 13, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: unmarkedClasses.map((cls) {
                      return Chip(
                        label: Text(cls.name),
                        backgroundColor: AppColors.warning.withValues(alpha: 0.1),
                        side: BorderSide.none,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        labelStyle: const TextStyle(fontSize: 12),
                      );
                    }).toList(),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentPayments() {
    if (_recentPayments.isEmpty) {
      return const SizedBox.shrink();
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.history, size: 20),
                const SizedBox(width: 8),
                Text(
                  'recent_payments'.tr(),
                  style:
                      const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => context.go('/fees'),
                  child: Text('view_all'.tr()),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _recentPayments.length,
              separatorBuilder: (_, __) => const Divider(height: 16),
              itemBuilder: (context, index) {
                final fee = _recentPayments[index];
                return _PaymentTile(fee: fee);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _ActionChip({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 6),
          Text(label),
        ],
      ),
      onPressed: onTap,
      backgroundColor: AppColors.primary.withValues(alpha: 0.1),
      side: BorderSide.none,
    );
  }
}

class _PaymentTile extends StatelessWidget {
  final FeeModel fee;

  const _PaymentTile({required this.fee});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.success.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Icon(Icons.check_circle,
              color: AppColors.success, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                fee.studentName,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                '${fee.month} • ${fee.paymentMethod ?? 'Cash'}',
                style:
                    const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              'PKR ${NumberFormat('#,##0').format(fee.amountPaid)}',
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.success,
              ),
            ),
            if (fee.paidAt != null)
              Text(
                DateFormat('MMM d, h:mm a').format(fee.paidAt!),
                style:
                    const TextStyle(fontSize: 11, color: AppColors.textSecondary),
              ),
          ],
        ),
      ],
    );
  }
}
