import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/class_model.dart';
import '../../models/fee_model.dart';
import '../../models/result_model.dart';
import '../../models/student_model.dart';
import '../../models/student_summary_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/class_service.dart';
import '../../services/student_service.dart';
import '../../services/whatsapp_service.dart';
import '../../utils/format_utils.dart';
import '../../utils/name_utils.dart';
import '../../widgets/attendance/student_month_calendar.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';
import '../../widgets/students/parent_login_widgets.dart';

/// Student profile: header, quick stats from the summary document, and
/// Fees / Attendance / Results tabs (each loads only what it shows).
class StudentDetailScreen extends StatefulWidget {
  final String studentId;
  const StudentDetailScreen({super.key, required this.studentId});

  @override
  State<StudentDetailScreen> createState() => _StudentDetailScreenState();
}

class _StudentDetailScreenState extends State<StudentDetailScreen> {
  final _students = StudentService();
  final _classes = ClassService();

  Stream<StudentModel?>? _studentStream;
  Stream<StudentSummaryModel?>? _summaryStream;
  Stream<ClassModel?>? _classStream;
  String? _classStreamFor;

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _toggleActive(String schoolId, StudentModel student) async {
    final activating = !student.active;
    if (!activating) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text('deactivate_confirm'.tr(namedArgs: {'name': student.name})),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr())),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('deactivate_student'.tr()),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      await _students.setStudentActive(
        schoolId: schoolId,
        studentId: student.id,
        active: activating,
      );
      _snack(activating ? 'student_reactivated'.tr() : 'student_deactivated'.tr());
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    }
  }

  Future<void> _whatsApp(StudentModel student, String className, String institution) async {
    final message = 'wa_greeting'.tr(namedArgs: {
      'father': student.fatherName,
      'institution': institution,
      'student': student.name,
      'class': className,
    });
    try {
      await const WhatsAppService().openWhatsApp(student.fatherPhone, message);
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final schoolId = auth.schoolId;
    if (schoolId == null) {
      return Scaffold(body: LoadingIndicator(message: 'loading'.tr()));
    }
    _studentStream ??= _students.watchStudent(schoolId, widget.studentId);
    _summaryStream ??= _students.watchSummary(schoolId, widget.studentId);

    return StreamBuilder<StudentModel?>(
      stream: _studentStream,
      builder: (context, studentSnap) {
        if (studentSnap.hasError) {
          return Scaffold(
            appBar: AppBar(),
            body: AppErrorWidget(message: AuthService.mapError(studentSnap.error!).message),
          );
        }
        if (!studentSnap.hasData && studentSnap.connectionState == ConnectionState.waiting) {
          return Scaffold(
            appBar: AppBar(),
            body: LoadingIndicator(message: 'loading'.tr()),
          );
        }
        final student = studentSnap.data;
        if (student == null) {
          return Scaffold(
            appBar: AppBar(),
            body: EmptyState(icon: Icons.person_off, title: 'student_not_found'.tr()),
          );
        }

        if (_classStreamFor != student.classId) {
          _classStreamFor = student.classId;
          _classStream = _classes.watchClass(schoolId, student.classId);
        }

        return StreamBuilder<ClassModel?>(
          stream: _classStream,
          builder: (context, classSnap) {
            final cls = classSnap.data;
            return StreamBuilder<StudentSummaryModel?>(
              stream: _summaryStream,
              builder: (context, summarySnap) {
                return _buildPage(context, auth, schoolId, student, cls, summarySnap.data);
              },
            );
          },
        );
      },
    );
  }

  Widget _buildPage(
    BuildContext context,
    AuthProvider auth,
    String schoolId,
    StudentModel student,
    ClassModel? cls,
    StudentSummaryModel? summary,
  ) {
    final className = cls?.name ?? '';
    final workingDays = cls?.workingDays ?? 0;
    final institution = auth.school?.name ?? '';
    final due = summary?.feesDue ?? 0;

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(student.name, overflow: TextOverflow.ellipsis),
          actions: [
            if (auth.isOwner)
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'edit') context.push('/students/${student.id}/edit');
                  if (v == 'toggle') _toggleActive(schoolId, student);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'edit', child: Text('edit'.tr())),
                  PopupMenuItem(
                    value: 'toggle',
                    child: Text(student.active
                        ? 'deactivate_student'.tr()
                        : 'reactivate_student'.tr()),
                  ),
                ],
              ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              children: [
                // ---- Header ----
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 30,
                            backgroundColor:
                                student.active ? AppColors.primary : AppColors.textSecondary,
                            child: Text(
                              NameUtils.initials(student.name),
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(student.name,
                                    style: const TextStyle(
                                        fontSize: 18, fontWeight: FontWeight.w700)),
                                const SizedBox(height: 2),
                                Text([
                                  if (className.isNotEmpty) className,
                                  'roll_short'.tr(namedArgs: {'roll': student.rollNumber}),
                                ].join('  ·  ')),
                                Text(student.fatherName,
                                    style: const TextStyle(color: AppColors.textSecondary)),
                                if (!student.active)
                                  Text('inactive_label'.tr(),
                                      style: const TextStyle(
                                          color: AppColors.error, fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ),
                          IconButton.filledTonal(
                            tooltip: 'whatsapp_father'.tr(),
                            icon: const Icon(Icons.chat),
                            onPressed: () => _whatsApp(student, className, institution),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // ---- Quick stats ----
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Row(
                    children: [
                      _StatTile(
                        label: 'fees_due_label'.tr(),
                        value: due > 0 ? Fmt.pkr(due) : 'fee_clear'.tr(),
                        color: due > 0 ? AppColors.error : AppColors.success,
                      ),
                      _StatTile(
                        label: 'attendance_label'.tr(),
                        value: summary == null
                            ? '-'
                            : '${summary.attendancePercent(workingDays).toStringAsFixed(0)}%',
                      ),
                      _StatTile(
                        label: 'latest_result'.tr(),
                        value: summary?.latestPercentage == null
                            ? 'no_result_yet'.tr()
                            : '${summary!.latestPercentage!.toStringAsFixed(0)}% '
                                '${summary.latestGrade ?? ''}',
                      ),
                    ],
                  ),
                ),
                // ---- Parent login (owner / teacher only) ----
                if (auth.isOwner || auth.isTeacher)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: ParentLoginCard(
                      schoolId: schoolId,
                      studentId: student.id,
                      institution: institution,
                      fatherPhone: student.fatherPhone,
                    ),
                  ),
                const SizedBox(height: 4),
                TabBar(
                  labelColor: AppColors.primary,
                  tabs: [
                    Tab(text: 'tab_fees'.tr()),
                    Tab(text: 'tab_attendance'.tr()),
                    Tab(text: 'tab_results'.tr()),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _FeesTab(schoolId: schoolId, studentId: student.id, service: _students),
                      _AttendanceTab(
                        summary: summary,
                        workingDays: workingDays,
                        schoolId: schoolId,
                        student: student,
                        className: className,
                      ),
                      _ResultsTab(schoolId: schoolId, studentId: student.id, service: _students),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  const _StatTile({required this.label, required this.value, this.color});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          child: Column(
            children: [
              Text(label,
                  style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                  textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text(value,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: color),
                  textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Fees tab: 12 months per page, newest first
// ---------------------------------------------------------------------------
class _FeesTab extends StatefulWidget {
  final String schoolId;
  final String studentId;
  final StudentService service;
  const _FeesTab({required this.schoolId, required this.studentId, required this.service});

  @override
  State<_FeesTab> createState() => _FeesTabState();
}

class _FeesTabState extends State<_FeesTab> {
  final List<FeeModel> _fees = [];
  DocumentSnapshot<Map<String, dynamic>>? _last;
  bool _hasMore = false;
  bool _loading = false;
  bool _loadedOnce = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.service
          .getStudentFees(widget.schoolId, widget.studentId, after: _last);
      if (!mounted) return;
      setState(() {
        _fees.addAll(page.items);
        _last = page.last;
        _hasMore = page.hasMore;
        _loadedOnce = true;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = AuthService.mapError(e).message;
          _loadedOnce = true;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case FeeStatus.paid:
        return AppColors.success;
      case FeeStatus.partial:
        return AppColors.warning;
      default:
        return AppColors.error;
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case FeeStatus.paid:
        return 'fee_paid'.tr();
      case FeeStatus.partial:
        return 'fee_partial'.tr();
      case FeeStatus.overdue:
        return 'fee_overdue'.tr();
      default:
        return 'fee_unpaid'.tr();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loadedOnce) return LoadingIndicator(message: 'loading'.tr());
    if (_error != null && _fees.isEmpty) {
      return AppErrorWidget(message: _error!, onRetry: _load);
    }
    if (_fees.isEmpty) {
      return EmptyState(icon: Icons.receipt_long_outlined, title: 'no_fees'.tr());
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton.icon(
            onPressed: () => context.push('/fees/history/${widget.studentId}'),
            icon: const Icon(Icons.history, size: 18),
            label: Text('fee_history_full'.tr()),
          ),
        ),
        for (final fee in _fees)
          Card(
            child: ListTile(
              title: Text(Fmt.monthLabel(fee.month)),
              subtitle: Text('fee_row'.tr(namedArgs: {
                'due': Fmt.pkr(fee.amountDue),
                'paid': Fmt.pkr(fee.amountPaid),
              })),
              trailing: Text(
                _statusLabel(fee.status),
                style: TextStyle(
                    color: _statusColor(fee.status), fontWeight: FontWeight.w700),
              ),
            ),
          ),
        if (_hasMore)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Center(
              child: _loading
                  ? const CircularProgressIndicator()
                  : OutlinedButton(onPressed: _load, child: Text('load_earlier'.tr())),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Attendance tab: counters from the summary (no extra reads)
// ---------------------------------------------------------------------------
class _AttendanceTab extends StatelessWidget {
  final StudentSummaryModel? summary;
  final int workingDays;
  final String schoolId;
  final StudentModel student;
  final String className;
  const _AttendanceTab({
    required this.summary,
    required this.workingDays,
    required this.schoolId,
    required this.student,
    required this.className,
  });

  @override
  Widget build(BuildContext context) {
    final s = summary;
    if (s == null) return LoadingIndicator(message: 'loading'.tr());
    final percent = s.attendancePercent(workingDays);

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            _StatTile(
              label: 'attendance_label'.tr(),
              value: '${percent.toStringAsFixed(0)}%',
              color: percent < 75 ? AppColors.error : AppColors.success,
            ),
            _StatTile(label: 'absent_days'.tr(), value: '${s.absentDays}'),
            _StatTile(label: 'leave_days'.tr(), value: '${s.leaveDays}'),
          ],
        ),
        const SizedBox(height: 12),
        Text('recent_absences'.tr(),
            style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        if (s.recentAbsences.isEmpty)
          Text('no_absences'.tr(), style: const TextStyle(color: AppColors.textSecondary))
        else
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: s.recentAbsences
                .map((d) => Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(Fmt.isoDate(d)),
                    ))
                .toList(),
          ),
        StudentMonthCalendar(
          schoolId: schoolId,
          studentId: student.id,
          studentName: student.name,
          rollNumber: student.rollNumber,
          classId: student.classId,
          className: className,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Results tab: latest 5
// ---------------------------------------------------------------------------
class _ResultsTab extends StatefulWidget {
  final String schoolId;
  final String studentId;
  final StudentService service;
  const _ResultsTab({required this.schoolId, required this.studentId, required this.service});

  @override
  State<_ResultsTab> createState() => _ResultsTabState();
}

class _ResultsTabState extends State<_ResultsTab> {
  late Future<List<ResultModel>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.service.getStudentResults(widget.schoolId, widget.studentId);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ResultModel>>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return AppErrorWidget(
            message: AuthService.mapError(snap.error!).message,
            onRetry: () => setState(() {
              _future = widget.service.getStudentResults(widget.schoolId, widget.studentId);
            }),
          );
        }
        if (!snap.hasData) return LoadingIndicator(message: 'loading'.tr());
        final results = snap.data!;
        if (results.isEmpty) {
          return EmptyState(icon: Icons.assignment_outlined, title: 'no_results'.tr());
        }
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            for (final r in results)
              Card(
                child: ListTile(
                  title: Text(r.examName.isEmpty ? 'result_item'.tr() : r.examName),
                  subtitle: Text('result_row'.tr(namedArgs: {
                    'percent': r.percentage.toStringAsFixed(1),
                    'grade': r.grade,
                  })),
                  trailing: r.position == null
                      ? null
                      : Text('position_label'.tr(namedArgs: {'n': '${r.position}'})),
                ),
              ),
          ],
        );
      },
    );
  }
}
