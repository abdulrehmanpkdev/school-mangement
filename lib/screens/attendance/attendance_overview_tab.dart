import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/attendance_model.dart';
import '../../models/class_model.dart';
import '../../models/student_summary_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/attendance_service.dart';
import '../../services/auth_service.dart';
import '../../services/class_service.dart';
import '../../services/pdf/attendance_pdf_service.dart';
import '../../services/student_service.dart';
import '../../utils/fee_utils.dart';
import '../../utils/format_utils.dart';
import '../../utils/pdf_share.dart';
import '../../widgets/attendance/attendance_style.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';

/// Overview: attendance % per student (from the summaries, no extra reads),
/// students below 75% highlighted, plus an on-demand month heatmap and a
/// class report PDF. Owner: all classes. Teacher: their classes.
class AttendanceOverviewTab extends StatefulWidget {
  const AttendanceOverviewTab({super.key});

  @override
  State<AttendanceOverviewTab> createState() => _AttendanceOverviewTabState();
}

class _AttendanceOverviewTabState extends State<AttendanceOverviewTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final _classes = ClassService();
  final _students = StudentService();
  final _attendance = AttendanceService();

  Stream<List<ClassModel>>? _classStream;
  String? _classId;
  Stream<List<StudentSummaryModel>>? _summaryStream;
  String? _summaryStreamFor;

  String _month = FeeUtils.monthKeyOf(DateTime.now());

  // Heatmap (all permitted classes, one month) loaded on demand.
  List<AttendanceModel>? _sheets;
  String? _sheetsMonth;
  bool _loadingSheets = false;
  String? _sheetsError;
  bool _exporting = false;

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _loadHeatmap(String schoolId) async {
    setState(() {
      _loadingSheets = true;
      _sheetsError = null;
    });
    try {
      final sheets = await _attendance.getAllClassesMonth(schoolId, _month);
      if (mounted) {
        setState(() {
          _sheets = sheets;
          _sheetsMonth = _month;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _sheetsError = AuthService.mapError(e).message);
    } finally {
      if (mounted) setState(() => _loadingSheets = false);
    }
  }

  Future<void> _exportClassReport(String schoolId, ClassModel cls) async {
    final school = context.read<AuthProvider>().school;
    if (school == null || _exporting) return;
    setState(() => _exporting = true);
    try {
      final students = await _attendance.getClassSummary(schoolId, cls.id);
      List<AttendanceModel> sheets;
      if (_sheets != null && _sheetsMonth == _month) {
        sheets = _sheets!.where((s) => s.classId == cls.id).toList();
      } else {
        sheets = await _attendance.getClassMonth(schoolId, cls.id, _month);
      }
      final bytes = await AttendancePdfService().generateClassMonthPDF(
        school: school,
        className: cls.name,
        monthLabel: Fmt.monthLabel(_month),
        students: students,
        sheets: sheets,
      );
      await PdfShare.share(
          bytes, 'attendance_${cls.name}_$_month.pdf'.replaceAll(' ', '_'));
    } catch (e) {
      _snack(e is AppAuthException ? e.message : 'fee_receipt_failed'.tr());
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final auth = context.watch<AuthProvider>();
    final schoolId = auth.schoolId;
    if (schoolId == null) return LoadingIndicator(message: 'loading'.tr());
    _classStream ??= _classes.watchClasses(schoolId);

    return StreamBuilder<List<ClassModel>>(
      stream: _classStream,
      builder: (context, snap) {
        if (snap.hasError) {
          return AppErrorWidget(message: AuthService.mapError(snap.error!).message);
        }
        if (!snap.hasData) return LoadingIndicator(message: 'loading'.tr());

        // Owner and staff see every class; a teacher only their own.
        final visible = snap.data!
            .where((c) => !auth.isTeacher || auth.assignedClassIds.contains(c.id))
            .toList();
        if (visible.isEmpty) {
          return EmptyState(
            icon: Icons.class_outlined,
            title: auth.isTeacher ? 'att_no_classes_assigned'.tr() : 'classes_empty'.tr(),
          );
        }
        final cls = visible.firstWhere((c) => c.id == _classId, orElse: () => visible.first);
        if (_summaryStreamFor != cls.id) {
          _summaryStreamFor = cls.id;
          _summaryStream = _students.watchClassSummaries(schoolId, cls.id);
        }

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              children: [
                SizedBox(
                  height: 46,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final c in visible)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: ChoiceChip(
                            label: Text(c.name),
                            selected: cls.id == c.id,
                            onSelected: (_) => setState(() => _classId = c.id),
                          ),
                        ),
                    ],
                  ),
                ),
                _percentSection(cls),
                const SizedBox(height: 16),
                _monthSection(schoolId, cls, visible),
              ],
            ),
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------------
  // Attendance % per student (year to date)
  // ------------------------------------------------------------------
  Widget _percentSection(ClassModel cls) {
    return StreamBuilder<List<StudentSummaryModel>>(
      stream: _summaryStream,
      builder: (context, snap) {
        if (snap.hasError) {
          return AppErrorWidget(message: AuthService.mapError(snap.error!).message);
        }
        if (!snap.hasData) {
          return Padding(
            padding: const EdgeInsets.all(24),
            child: LoadingIndicator(message: 'loading'.tr()),
          );
        }
        final rows = snap.data!
            .map((s) => (s: s, pct: s.attendancePercent(cls.workingDays)))
            .toList()
          ..sort((a, b) => a.pct.compareTo(b.pct));
        final below = rows.where((r) => r.pct < 75).length;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            Text('att_working_days'.tr(namedArgs: {'n': '${cls.workingDays}'}),
                style: const TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 4),
            Text(
              below == 0
                  ? 'att_all_good'.tr()
                  : 'att_overview_below'.tr(namedArgs: {'n': '$below'}),
              style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: below == 0 ? AppColors.success : AppColors.error),
            ),
            const SizedBox(height: 6),
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text('att_no_students'.tr()),
              ),
            for (final r in rows)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  title: Text(r.s.studentName),
                  subtitle: Text([
                    'roll_short'.tr(namedArgs: {'roll': r.s.rollNumber}),
                    'att_days'.tr(namedArgs: {
                      'a': '${r.s.absentDays}',
                      'l': '${r.s.leaveDays}',
                    }),
                  ].join('  ·  ')),
                  trailing: Chip(
                    visualDensity: VisualDensity.compact,
                    side: BorderSide.none,
                    backgroundColor: (r.pct < 75 ? AppColors.error : AppColors.success)
                        .withValues(alpha: 0.14),
                    label: Text('${r.pct.toStringAsFixed(0)}%',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: r.pct < 75 ? AppColors.error : AppColors.success)),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  // ------------------------------------------------------------------
  // Month heatmap + class report
  // ------------------------------------------------------------------
  Widget _monthSection(String schoolId, ClassModel cls, List<ClassModel> visible) {
    final current = FeeUtils.monthKeyOf(DateTime.now());
    final showSheets = _sheets != null && _sheetsMonth == _month;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('att_calendar_title'.tr(),
                style: const TextStyle(fontWeight: FontWeight.w700)),
            Text('att_calendar_note'.tr(),
                style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => setState(() => _month = FeeUtils.shiftMonth(_month, -1)),
                ),
                Text(Fmt.monthLabel(_month),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: _month.compareTo(current) >= 0
                      ? null
                      : () => setState(() => _month = FeeUtils.shiftMonth(_month, 1)),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton.icon(
                  onPressed: _loadingSheets ? null : () => _loadHeatmap(schoolId),
                  icon: _loadingSheets
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.grid_view),
                  label: Text('att_load_calendar'.tr()),
                ),
                OutlinedButton.icon(
                  onPressed: _exporting ? null : () => _exportClassReport(schoolId, cls),
                  icon: _exporting
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.picture_as_pdf),
                  label: Text('att_class_report'.tr()),
                ),
              ],
            ),
            if (_sheetsError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_sheetsError!, style: const TextStyle(color: AppColors.error)),
              ),
            if (showSheets) ...[
              const SizedBox(height: 12),
              _heatmap(visible),
            ],
          ],
        ),
      ),
    );
  }

  Widget _heatmap(List<ClassModel> visible) {
    final start = FeeUtils.monthStart(_month);
    final days = DateTime(start.year, start.month + 1, 0).day;
    final sheets = _sheets ?? const <AttendanceModel>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final c in visible) ...[
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 3),
            child: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          Wrap(
            spacing: 3,
            runSpacing: 3,
            children: [
              for (var d = 1; d <= days; d++) _cell(d, c.id, sheets),
            ],
          ),
        ],
      ],
    );
  }

  Widget _cell(int day, String classId, List<AttendanceModel> sheets) {
    final key = '$_month-${day.toString().padLeft(2, '0')}';
    AttendanceModel? sheet;
    for (final s in sheets) {
      if (s.classId == classId && s.date == key) {
        sheet = s;
        break;
      }
    }
    final message = sheet == null
        ? '${Fmt.isoDate(key)}: ${'att_no_sheet'.tr()}'
        : sheet.isHoliday
            ? 'att_holiday_day'.tr(namedArgs: {'date': Fmt.isoDate(key)})
            : 'att_day_detail'.tr(namedArgs: {
                'date': Fmt.isoDate(key),
                'p': '${sheet.presentCount}',
                'a': '${sheet.absentCount}',
                'l': '${sheet.leaveCount}',
              });
    return Tooltip(
      message: message,
      triggerMode: TooltipTriggerMode.tap,
      child: Container(
        width: 24,
        height: 24,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AttendanceStyle.heat(sheet),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text('$day',
            style: TextStyle(
                fontSize: 9,
                color: sheet == null ? AppColors.textSecondary : Colors.white)),
      ),
    );
  }
}
