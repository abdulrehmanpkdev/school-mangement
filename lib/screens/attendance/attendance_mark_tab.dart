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
import '../../services/student_service.dart';
import '../../utils/format_utils.dart';
import '../../widgets/attendance/absent_today_card.dart';
import '../../widgets/attendance/attendance_style.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';

/// Mark attendance for one class and day. Teachers: their own classes,
/// today only. Owner: every class, the last 7 days.
class AttendanceMarkTab extends StatefulWidget {
  const AttendanceMarkTab({super.key});

  @override
  State<AttendanceMarkTab> createState() => _AttendanceMarkTabState();
}

class _AttendanceMarkTabState extends State<AttendanceMarkTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final _attendance = AttendanceService();
  final _students = StudentService();
  final _classes = ClassService();

  Stream<List<ClassModel>>? _classStream;
  String? _classId;
  DateTime _date = _dateOnly(DateTime.now());

  String _loadedFor = '';
  bool _loading = false;
  String? _error;
  List<StudentSummaryModel> _roster = [];
  AttendanceModel? _existing;
  Map<String, String> _records = {};
  bool _submitting = false;

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  bool get _editable => _existing == null || !_existing!.isLocked;

  // ------------------------------------------------------------------
  // Loading
  // ------------------------------------------------------------------
  void _scheduleLoad(String schoolId, String classId) {
    final key = '$classId|${AttendanceModel.dateKeyOf(_date)}';
    if (_loadedFor == key) return;
    _loadedFor = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load(schoolId, classId);
    });
  }

  Future<void> _load(String schoolId, String classId) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rosterFuture = _students.getClassSummaries(schoolId, classId);
      final existingFuture = _attendance.getAttendanceByDate(schoolId, classId, _date);
      final roster = await rosterFuture;
      final existing = await existingFuture;
      if (!mounted) return;
      setState(() {
        _roster = roster;
        _existing = existing;
        _records = {
          for (final s in roster)
            s.studentId: existing?.records[s.studentId] ?? AttendanceStatus.present,
        };
      });
    } catch (e) {
      if (mounted) setState(() => _error = AuthService.mapError(e).message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _reload(String schoolId, String classId) {
    _loadedFor = '';
    _scheduleLoad(schoolId, classId);
  }

  // ------------------------------------------------------------------
  // Actions
  // ------------------------------------------------------------------
  void _markAllPresent() => setState(() {
        _records = {for (final s in _roster) s.studentId: AttendanceStatus.present};
      });

  Future<void> _markHoliday() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text('att_holiday_confirm'.tr(namedArgs: {'date': Fmt.date(_date)})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr())),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text('att_mark_holiday'.tr())),
        ],
      ),
    );
    if (ok == true) {
      setState(() {
        _records = {for (final s in _roster) s.studentId: AttendanceStatus.holiday};
      });
    }
  }

  int _count(String status) => _records.values.where((v) => v == status).length;

  Future<void> _submit(String schoolId, String classId, String uid) async {
    if (_submitting || _roster.isEmpty) return;
    final present = _count(AttendanceStatus.present);
    final absent = _count(AttendanceStatus.absent);
    final leave = _count(AttendanceStatus.leave);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text('att_submit_confirm'.tr(namedArgs: {
          'p': '$present',
          'a': '$absent',
          'l': '$leave',
        })),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr())),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text('att_submit'.tr())),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _submitting = true);
    try {
      // Keep entries of students who are no longer active (history is not lost).
      final merged = {...?_existing?.records, ..._records};
      final result = await _attendance.markAttendance(
        schoolId: schoolId,
        classId: classId,
        date: _date,
        records: merged,
        markedBy: uid,
      );
      if (!mounted) return;
      setState(() => _existing = result.doc);

      final parts = <String>[
        result.synced ? 'att_submitted'.tr() : 'saved_offline'.tr(),
      ];
      if (result.pushSent) {
        parts.add('att_push_sent'.tr(namedArgs: {'n': '${result.notifyCount}'}));
      } else if (result.pushPending) {
        parts.add('att_push_pending'.tr());
      }
      _snack(parts.join('  '));
      if (result.pushErrorKey != null) _snack(result.pushErrorKey!.tr());
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _unlock(String schoolId, String classId) async {
    try {
      await _attendance.unlockDay(schoolId, classId, _date);
      _snack('att_unlocked'.tr());
      _reload(schoolId, classId);
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    }
  }

  Future<void> _pickDate() async {
    final today = _dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: today.subtract(const Duration(days: 6)),
      lastDate: today,
    );
    if (picked != null) setState(() => _date = _dateOnly(picked));
  }

  // ------------------------------------------------------------------
  // Build
  // ------------------------------------------------------------------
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

        final visible = snap.data!
            .where((c) => auth.isOwner || auth.assignedClassIds.contains(c.id))
            .toList();
        if (visible.isEmpty) {
          return EmptyState(
            icon: Icons.class_outlined,
            title: auth.isOwner ? 'classes_empty'.tr() : 'att_no_classes_assigned'.tr(),
          );
        }
        final classId =
            visible.any((c) => c.id == _classId) ? _classId! : visible.first.id;
        _scheduleLoad(schoolId, classId);

        return Column(
          children: [
            _classChips(visible, classId),
            _dateBar(auth.isOwner),
            Expanded(child: _body(auth, schoolId, classId)),
          ],
        );
      },
    );
  }

  Widget _classChips(List<ClassModel> classes, String selected) {
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        children: [
          for (final c in classes)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ChoiceChip(
                label: Text(c.name),
                selected: selected == c.id,
                onSelected: (_) => setState(() => _classId = c.id),
              ),
            ),
        ],
      ),
    );
  }

  Widget _dateBar(bool isOwner) {
    final today = _dateOnly(DateTime.now());
    final isToday = _date == today;
    final oldest = today.subtract(const Duration(days: 6));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            onPressed: (isOwner && _date.isAfter(oldest))
                ? () => setState(() => _date = _date.subtract(const Duration(days: 1)))
                : null,
          ),
          InkWell(
            onTap: isOwner ? _pickDate : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                children: [
                  Text(Fmt.date(_date),
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  if (isToday)
                    Text('att_today'.tr(),
                        style: const TextStyle(fontSize: 11, color: AppColors.primary)),
                ],
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            onPressed: (isOwner && _date.isBefore(today))
                ? () => setState(() => _date = _date.add(const Duration(days: 1)))
                : null,
          ),
        ],
      ),
    );
  }

  Widget _body(AuthProvider auth, String schoolId, String classId) {
    if (_loading) return LoadingIndicator(message: 'loading'.tr());
    if (_error != null) {
      return AppErrorWidget(message: _error!, onRetry: () => _reload(schoolId, classId));
    }
    if (_roster.isEmpty) {
      return EmptyState(icon: Icons.groups_outlined, title: 'att_no_students'.tr());
    }

    final editable = _editable;
    final locked = _existing?.isLocked == true;
    final absentEntries = _existing == null
        ? <AbsentEntry>[]
        : [
            for (final s in _roster)
              if (_existing!.records[s.studentId] == AttendanceStatus.absent)
                AbsentEntry(s.studentId, s.studentName, s.rollNumber),
          ];

    return Column(
      children: [
        if (locked)
          Container(
            width: double.infinity,
            color: AppColors.primary.withValues(alpha: 0.08),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.lock, size: 18, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(child: Text('att_locked_banner'.tr())),
                if (auth.isOwner)
                  TextButton(
                    onPressed: () => _unlock(schoolId, classId),
                    child: Text('att_unlock'.tr()),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Text(
            'att_counts'.tr(namedArgs: {
              'p': '${_count(AttendanceStatus.present)}',
              'a': '${_count(AttendanceStatus.absent)}',
              'l': '${_count(AttendanceStatus.leave)}',
            }),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        if (editable)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _markAllPresent,
                  icon: const Icon(Icons.done_all),
                  label: Text('att_mark_all_present'.tr()),
                ),
                OutlinedButton.icon(
                  onPressed: _markHoliday,
                  icon: const Icon(Icons.beach_access),
                  label: Text('att_mark_holiday'.tr()),
                ),
              ],
            ),
          ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                children: [
                  if (absentEntries.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AbsentTodayCard(absent: absentEntries, date: _date),
                    ),
                  for (final s in _roster)
                    _StudentRow(
                      student: s,
                      status: _records[s.studentId] ?? AttendanceStatus.present,
                      editable: editable,
                      onChanged: (v) => setState(() => _records[s.studentId] = v),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (editable)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _submitting
                      ? null
                      : () => _submit(schoolId, classId, auth.firebaseUser?.uid ?? ''),
                  icon: _submitting
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.check),
                  label: Text('att_submit'.tr()),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _StudentRow extends StatelessWidget {
  final StudentSummaryModel student;
  final String status;
  final bool editable;
  final ValueChanged<String> onChanged;

  const _StudentRow({
    required this.student,
    required this.status,
    required this.editable,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    Widget choice(String value) {
      final selected = status == value;
      final color = AttendanceStyle.color(value);
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: ChoiceChip(
            label: SizedBox(
              width: double.infinity,
              child: Text(AttendanceStyle.label(value),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: selected ? Colors.white : color)),
            ),
            selected: selected,
            showCheckmark: false,
            selectedColor: color,
            side: BorderSide(color: color),
            onSelected: editable ? (_) => onChanged(value) : null,
          ),
        ),
      );
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: AppColors.primary.withValues(alpha: 0.12),
                  child: Text(student.rollNumber,
                      style: const TextStyle(fontSize: 11, color: AppColors.primary)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(student.studentName,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis),
                ),
                if (status == AttendanceStatus.holiday)
                  Text(AttendanceStyle.label(status),
                      style: TextStyle(
                          color: AttendanceStyle.color(status), fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                choice(AttendanceStatus.present),
                choice(AttendanceStatus.absent),
                choice(AttendanceStatus.leave),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
