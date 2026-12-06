import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/class_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/dashboard_service.dart';
import '../../utils/format_utils.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';
import '../../widgets/common/stat_card.dart';

/// Lighter dashboard for teachers: only their own classes, today's attendance
/// status per class, quick actions. Same surface as the owner dashboard but
/// without fees cards or recent-payment list.
class TeacherDashboardScreen extends StatefulWidget {
  const TeacherDashboardScreen({super.key});

  @override
  State<TeacherDashboardScreen> createState() => _TeacherDashboardScreenState();
}

class _TeacherDashboardScreenState extends State<TeacherDashboardScreen> {
  final _service = DashboardService();
  List<ClassModel> _classes = [];
  Map<String, bool> _markedToday = {}; // classId -> marked
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final schoolId = context.read<AuthProvider>().schoolId;
    final uid = context.read<AuthProvider>().firebaseUser?.uid ?? '';
    if (schoolId == null || schoolId.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    try {
      final classes = await _service.getTeacherClasses(schoolId, uid);
      final markedStatuses = await Future.wait(
        classes.map((c) => _service.isAttendanceMarkedToday(schoolId, c.id)),
      );
      final markedMap = <String, bool>{};
      for (var i = 0; i < classes.length; i++) {
        markedMap[classes[i].id] = markedStatuses[i];
      }
      if (mounted) {
        setState(() {
          _classes = classes;
          _markedToday = markedMap;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to load dashboard';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(child: LoadingIndicator()),
      );
    }

    if (_error != null) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: AppErrorWidget(
            message: _error!,
            onRetry: _load,
          ),
        ),
      );
    }

    final c = AppColors.primary;
    final markedCount = _markedToday.values.where((m) => m).length;
    final total = _classes.length;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(16),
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
                      style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(child: _buildCards(c, markedCount, total)),
            SliverToBoxAdapter(child: _buildClassesList()),
            SliverToBoxAdapter(child: _buildQuickActions()),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }

  Widget _buildCards(Color c, int marked, int total) {
    final allMarked = total > 0 && marked == total;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: StatCard(
                  label: 'my_classes'.tr(),
                  value: '$total',
                  icon: Icons.grid_view,
                  color: c,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: StatCard(
                  label: 'attendance_today'.tr(),
                  value: total > 0 ? '$marked / $total' : '0',
                  icon: Icons.check_circle,
                  color: allMarked ? AppColors.success : (marked > 0 ? AppColors.warning : AppColors.info),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildClassesList() {
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.class_, size: 18),
                const SizedBox(width: 8),
                Text(
                  'today_attendance_status'.tr(),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_classes.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'no_classes_assigned'.tr(),
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _classes.length,
                separatorBuilder: (_, __) => const Divider(height: 12),
                itemBuilder: (context, index) {
                  final cls = _classes[index];
                  final done = _markedToday[cls.id] ?? false;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: (done ? AppColors.success : AppColors.warning).withValues(alpha: 0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        done ? Icons.check : Icons.access_time,
                        size: 16,
                        color: done ? AppColors.success : AppColors.warning,
                      ),
                    ),
                    title: Text(cls.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('${cls.studentCount} ${'students_count'.tr()}'),
                    trailing: TextButton(
                      onPressed: () => context.go('/attendance'),
                      child: Text(done ? 'view'.tr() : 'mark'.tr()),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActions() {
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 16),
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
                ActionChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.check_box, size: 16),
                      const SizedBox(width: 6),
                      Text('mark_attendance'.tr()),
                    ],
                  ),
                  onPressed: () => context.go('/attendance'),
                  backgroundColor: AppColors.primary.withValues(alpha: 0.1),
                  side: BorderSide.none,
                ),
                ActionChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.people, size: 16),
                      const SizedBox(width: 6),
                      Text('view_students'.tr()),
                    ],
                  ),
                  onPressed: () => context.go('/students'),
                  backgroundColor: AppColors.primary.withValues(alpha: 0.1),
                  side: BorderSide.none,
                ),
                ActionChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.assignment, size: 16),
                      const SizedBox(width: 6),
                      Text('exams_title'.tr()),
                    ],
                  ),
                  onPressed: () => context.go('/exams'),
                  backgroundColor: AppColors.primary.withValues(alpha: 0.1),
                  side: BorderSide.none,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
