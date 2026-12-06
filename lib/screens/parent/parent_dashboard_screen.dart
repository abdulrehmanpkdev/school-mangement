import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/class_model.dart';
import '../../models/student_summary_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/class_service.dart';
import '../../services/student_service.dart';
import 'package:go_router/go_router.dart';
import '../../utils/format_utils.dart';

class ParentDashboardScreen extends StatefulWidget {
  const ParentDashboardScreen({super.key});

  @override
  State<ParentDashboardScreen> createState() => _ParentDashboardScreenState();
}

class _ParentDashboardScreenState extends State<ParentDashboardScreen> {
  String? _selectedStudentId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.read<AuthProvider>();
    if (_selectedStudentId == null && auth.linkedStudentIds.isNotEmpty) {
      _selectedStudentId = auth.linkedStudentIds.first;
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (auth.linkedStudentIds.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text('parent_dashboard_title'.tr())),
        body: Center(child: Text('no_students_linked'.tr())),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('parent_dashboard_title'.tr()),
        actions: [
          IconButton(
            tooltip: 'sign_out'.tr(),
            icon: const Icon(Icons.logout),
            onPressed: auth.signOut,
          ),
        ],
      ),
      body: Column(
        children: [
          if (auth.linkedStudentIds.length > 1)
            _buildChildSwitcher(auth),
          Expanded(
            child: _buildDashboardContent(auth),
          ),
        ],
      ),
    );
  }

  Widget _buildChildSwitcher(AuthProvider auth) {
    return FutureBuilder<List<StudentSummaryModel>>(
      // We fetch all summaries once to show names.
      future: _loadAllSummaries(auth),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const SizedBox(height: 80);
        final summaries = snapshot.data!;
        return Container(
          height: 80,
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: summaries.length,
            itemBuilder: (context, index) {
              final s = summaries[index];
              final isSelected = s.studentId == _selectedStudentId;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  avatar: CircleAvatar(
                    backgroundColor: isSelected ? Colors.white : AppColors.primary,
                    child: Text(
                      s.studentName.characters.first.toUpperCase(),
                      style: TextStyle(
                        color: isSelected ? AppColors.primary : Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  label: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.studentName, style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text(s.rollNumber, style: const TextStyle(fontSize: 10)),
                    ],
                  ),
                  selected: isSelected,
                  onSelected: (val) {
                    if (val) setState(() => _selectedStudentId = s.studentId);
                  },
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<List<StudentSummaryModel>> _loadAllSummaries(AuthProvider auth) async {
    final summaries = <StudentSummaryModel>[];
    for (final id in auth.linkedStudentIds) {
      final s = await StudentService().watchSummary(auth.schoolId!, id).first;
      if (s != null) summaries.add(s);
    }
    return summaries;
  }

  Widget _buildDashboardContent(AuthProvider auth) {
    return StreamBuilder<StudentSummaryModel?>(
      stream: StudentService().watchSummary(auth.schoolId!, _selectedStudentId!),
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: Text('error'.tr()));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());

        final summary = snapshot.data!;
        return StreamBuilder<ClassModel?>(
          stream: ClassService().watchClass(auth.schoolId!, summary.classId),
          builder: (context, classSnap) {
            final workingDays = classSnap.data?.workingDays ?? 0;
            final attendancePct = summary.attendancePercent(workingDays);

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildAttendanceCard(summary, attendancePct),
                const SizedBox(height: 12),
                _buildFeeCard(summary),
                const SizedBox(height: 12),
                _buildResultCard(summary),
                const SizedBox(height: 12),
                _buildUpdatesCard(summary),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildAttendanceCard(StudentSummaryModel summary, double attendancePct) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('attendance'.tr(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                Text('${attendancePct.toStringAsFixed(0)}%',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: attendancePct < 75 ? AppColors.error : AppColors.success,
                    )),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: attendancePct / 100,
              backgroundColor: AppColors.divider,
              color: attendancePct < 75 ? AppColors.error : AppColors.success,
            ),
            if (summary.recentAbsences.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('recent_absences'.tr(), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                children: summary.recentAbsences.take(3).map((d) => Chip(
                  label: Text(FormatUtils.date(FormatUtils.parseDate(d)), style: const TextStyle(fontSize: 10)),
                  visualDensity: VisualDensity.compact,
                  backgroundColor: AppColors.error.withOpacity(0.1),
                )).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFeeCard(StudentSummaryModel summary) {
    final hasDues = summary.feesDue > 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: hasDues ? AppColors.error.withOpacity(0.1) : AppColors.success.withOpacity(0.1),
              child: Icon(Icons.payments, color: hasDues ? AppColors.error : AppColors.success),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('fees_status'.tr(), style: const TextStyle(fontSize: 14, color: AppColors.textSecondary)),
                  Text(
                    hasDues ? 'dues_pkr'.tr(args: [FormatUtils.pkr(summary.feesDue)]) : 'no_dues'.tr(),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: hasDues ? AppColors.error : AppColors.success,
                    ),
                  ),
                ],
              ),
            ),
            if (hasDues)
              TextButton(
                onPressed: () => context.go('/parent/fees'),
                child: Text('view_details'.tr()),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultCard(StudentSummaryModel summary) {
    if (summary.latestExamId == null) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('latest_result'.tr(), style: const TextStyle(fontSize: 14, color: AppColors.textSecondary)),
            const SizedBox(height: 4),
            Text(summary.latestExamName ?? '', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Row(
              children: [
                _buildMetric('percentage'.tr(), '${summary.latestPercentage?.toStringAsFixed(1)}%'),
                const SizedBox(width: 24),
                _buildMetric('grade'.tr(), summary.latestGrade ?? '-'),
                const Spacer(),
                TextButton(
                  onPressed: () => context.go('/parent/results'),
                  child: Text('view_all_results'.tr()),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetric(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: AppColors.textSecondary)),
        Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      ],
    );
  }

  Widget _buildUpdatesCard(StudentSummaryModel summary) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('latest_updates'.tr(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            if (summary.lastPaymentAt != null)
              _buildUpdateItem(
                Icons.check_circle,
                AppColors.success,
                'last_payment_received'.tr(args: [FormatUtils.date(summary.lastPaymentAt!)]),
              ),
            if (summary.latestExamId != null)
              _buildUpdateItem(
                Icons.assignment,
                AppColors.primary,
                'result_published'.tr(args: [summary.latestExamName ?? '']),
              ),
            if (summary.updatedAt != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'last_updated'.tr(args: [FormatUtils.time(summary.updatedAt!)]),
                  style: const TextStyle(fontSize: 10, color: AppColors.textSecondary),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildUpdateItem(IconData icon, Color color, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, color: color, size: 16),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }
}
