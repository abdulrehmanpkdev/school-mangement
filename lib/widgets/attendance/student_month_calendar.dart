import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/attendance_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/attendance_service.dart';
import '../../services/auth_service.dart';
import '../../services/pdf/attendance_pdf_service.dart';
import '../../utils/fee_utils.dart';
import '../../utils/format_utils.dart';
import '../../utils/pdf_share.dart';
import 'attendance_style.dart';

/// On-demand full-month calendar of ONE student (reads that class's sheets
/// for the month: at most about 26 reads) plus a month PDF.
class StudentMonthCalendar extends StatefulWidget {
  final String schoolId;
  final String studentId;
  final String studentName;
  final String rollNumber;
  final String classId;
  final String className;

  const StudentMonthCalendar({
    super.key,
    required this.schoolId,
    required this.studentId,
    required this.studentName,
    required this.rollNumber,
    required this.classId,
    required this.className,
  });

  @override
  State<StudentMonthCalendar> createState() => _StudentMonthCalendarState();
}

class _StudentMonthCalendarState extends State<StudentMonthCalendar> {
  final _service = AttendanceService();
  String _month = FeeUtils.monthKeyOf(DateTime.now());
  List<AttendanceModel>? _sheets;
  bool _loading = false;
  String? _error;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final sheets =
          await _service.getClassMonth(widget.schoolId, widget.classId, _month);
      if (mounted) setState(() => _sheets = sheets);
    } catch (e) {
      if (mounted) setState(() => _error = AuthService.mapError(e).message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pdf() async {
    final school = context.read<AuthProvider>().school;
    final sheets = _sheets;
    if (school == null || sheets == null) return;
    try {
      final bytes = await AttendancePdfService().generateStudentMonthPDF(
        school: school,
        studentName: widget.studentName,
        rollNumber: widget.rollNumber,
        className: widget.className,
        studentId: widget.studentId,
        monthLabel: Fmt.monthLabel(_month),
        sheets: sheets,
      );
      await PdfShare.share(
          bytes, 'attendance_${widget.rollNumber}_$_month.pdf'.replaceAll(' ', '_'));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('fee_receipt_failed'.tr())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final start = FeeUtils.monthStart(_month);
    final days = DateTime(start.year, start.month + 1, 0).day;
    final byDay = <int, AttendanceModel>{};
    for (final s in _sheets ?? const <AttendanceModel>[]) {
      final d = int.tryParse(s.date.substring(8, 10));
      if (d != null) byDay[d] = s;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text('att_student_calendar'.tr(),
            style: const TextStyle(fontWeight: FontWeight.w700)),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              icon: const Icon(Icons.chevron_left),
              onPressed: () => setState(() {
                _month = FeeUtils.shiftMonth(_month, -1);
                _sheets = null;
              }),
            ),
            Text(Fmt.monthLabel(_month),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            IconButton(
              icon: const Icon(Icons.chevron_right),
              onPressed: _month.compareTo(FeeUtils.monthKeyOf(DateTime.now())) >= 0
                  ? null
                  : () => setState(() {
                        _month = FeeUtils.shiftMonth(_month, 1);
                        _sheets = null;
                      }),
            ),
          ],
        ),
        Center(
          child: Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _loading ? null : _load,
                icon: _loading
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.calendar_month),
                label: Text('att_load_calendar'.tr()),
              ),
              if (_sheets != null)
                OutlinedButton.icon(
                  onPressed: _pdf,
                  icon: const Icon(Icons.picture_as_pdf),
                  label: Text('att_student_report'.tr()),
                ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error!, style: const TextStyle(color: AppColors.error)),
          ),
        if (_sheets != null) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (var d = 1; d <= days; d++)
                _cell(d, byDay[d]?.records[widget.studentId], byDay[d] != null),
            ],
          ),
        ],
      ],
    );
  }

  Widget _cell(int day, String? status, bool hasSheet) {
    final color = hasSheet ? AttendanceStyle.color(status) : AppColors.divider;
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: color.withValues(alpha: hasSheet ? 0.18 : 0.4),
        border: Border.all(color: color, width: 1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text('$day', style: const TextStyle(fontSize: 9, color: AppColors.textSecondary)),
          Text(hasSheet ? AttendanceStyle.letter(status) : '',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }
}
