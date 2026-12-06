import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/exam_model.dart';
import '../../models/result_model.dart';
import '../../models/student_summary_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/grading_service.dart';
import '../../services/result_service.dart';
import '../../services/student_service.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';

/// Marks entry for one exam: one row per student, one box per subject,
/// live total / percentage / grade. "Save draft" writes only the changed
/// rows (one batch, offline OK). "Submit marks" locks every row; only the
/// owner can unlock.
class MarksEntryScreen extends StatefulWidget {
  final String examId;
  const MarksEntryScreen({super.key, required this.examId});

  @override
  State<MarksEntryScreen> createState() => _MarksEntryScreenState();
}

class _MarksEntryScreenState extends State<MarksEntryScreen> {
  static const double _nameW = 170;
  static const double _cellW = 88;
  static const double _totalW = 70;
  static const double _pctW = 66;
  static const double _gradeW = 60;
  static const double _remarksW = 180;

  final _results = ResultService();
  final _students = StudentService();

  ExamModel? _exam;
  List<StudentSummaryModel> _roster = [];
  Map<String, ResultModel> _existing = {};
  List<GradeBand> _scale = [];

  final Map<String, Map<String, TextEditingController>> _cells = {};
  final Map<String, TextEditingController> _remarks = {};
  final Set<String> _dirty = {};

  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _disposeControllers();
    super.dispose();
  }

  void _disposeControllers() {
    for (final m in _cells.values) {
      for (final c in m.values) {
        c.dispose();
      }
    }
    for (final c in _remarks.values) {
      c.dispose();
    }
    _cells.clear();
    _remarks.clear();
  }

  static String _n(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // ------------------------------------------------------------------
  // Loading
  // ------------------------------------------------------------------
  Future<void> _load() async {
    final auth = context.read<AuthProvider>();
    final schoolId = auth.schoolId;
    if (schoolId == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final exam = await _results.getExam(schoolId, widget.examId);
      if (exam == null) {
        _error = 'exam_not_found'.tr();
      } else {
        final rosterFuture = _students.getClassSummaries(schoolId, exam.classId);
        final resultsFuture = _results.getResultsByExam(schoolId, exam.id);
        final roster = await rosterFuture;
        final results = await resultsFuture;

        _disposeControllers();
        _dirty.clear();
        _exam = exam;
        _roster = roster;
        _existing = {for (final r in results) r.studentId: r};
        _scale = GradingService.scaleFor(auth.school, examSystem: exam.gradingSystem);

        for (final s in roster) {
          final r = _existing[s.studentId];
          _cells[s.studentId] = {
            for (final subject in exam.subjects)
              subject.name: TextEditingController(
                text: r?.marks[subject.name] == null ? '' : _n(r!.marks[subject.name]!),
              ),
          };
          _remarks[s.studentId] = TextEditingController(text: r?.remarks ?? '');
        }
      }
    } catch (e) {
      _error = AuthService.mapError(e).message;
    }
    if (mounted) setState(() => _loading = false);
  }

  // ------------------------------------------------------------------
  // Row helpers
  // ------------------------------------------------------------------
  ({Map<String, double> marks, bool valid, bool complete}) _parse(String studentId) {
    final marks = <String, double>{};
    var valid = true;
    var complete = true;
    for (final s in _exam!.subjects) {
      final text = _cells[studentId]![s.name]!.text.trim();
      if (text.isEmpty) {
        complete = false;
        continue;
      }
      final v = double.tryParse(text);
      if (v == null || v < 0 || v > s.maxMarks) {
        valid = false;
        continue;
      }
      marks[s.name] = v;
    }
    return (marks: marks, valid: valid, complete: complete);
  }

  bool _rowLocked(String studentId) => _existing[studentId]?.isLocked == true;

  bool _anyLocked() => _roster.any((s) => _rowLocked(s.studentId));

  bool _canEditRow(AuthProvider auth, String studentId) =>
      auth.canManageClass(_exam!.classId) && !_exam!.published && !_rowLocked(studentId);

  // ------------------------------------------------------------------
  // Actions
  // ------------------------------------------------------------------
  MarksRow _rowFor(StudentSummaryModel s) => MarksRow(
        studentId: s.studentId,
        studentName: s.studentName,
        rollNumber: s.rollNumber,
        marks: _parse(s.studentId).marks,
        remarks: _remarks[s.studentId]?.text ?? '',
      );

  Future<void> _saveDraft(AuthProvider auth) async {
    if (_saving || _dirty.isEmpty) return;
    final rows = <MarksRow>[];
    for (final s in _roster) {
      if (!_dirty.contains(s.studentId) || !_canEditRow(auth, s.studentId)) continue;
      if (!_parse(s.studentId).valid) {
        _snack('marks_invalid'.tr());
        return;
      }
      rows.add(_rowFor(s));
    }
    if (rows.isEmpty) return;

    setState(() => _saving = true);
    try {
      final synced = await _results.saveMarks(
        schoolId: auth.schoolId!,
        exam: _exam!,
        scale: _scale,
        rows: rows,
        lock: false,
      );
      setState(_dirty.clear);
      _snack(synced ? 'marks_draft_saved'.tr() : 'saved_offline'.tr());
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _submit(AuthProvider auth) async {
    if (_saving) return;
    final editable =
        _roster.where((s) => _canEditRow(auth, s.studentId)).toList();
    if (editable.isEmpty) return;

    for (final s in editable) {
      final p = _parse(s.studentId);
      if (!p.valid) {
        _snack('marks_invalid'.tr());
        return;
      }
      if (!p.complete) {
        _snack('marks_incomplete'.tr(namedArgs: {'name': s.studentName}));
        return;
      }
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text('marks_submit_confirm'.tr(namedArgs: {'n': '${editable.length}'})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr())),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text('marks_submit'.tr())),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _saving = true);
    try {
      final synced = await _results.saveMarks(
        schoolId: auth.schoolId!,
        exam: _exam!,
        scale: _scale,
        rows: editable.map(_rowFor).toList(),
        lock: true,
      );
      _snack(synced ? 'marks_submitted'.tr() : 'saved_offline'.tr());
      await _load();
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _unlock(AuthProvider auth) async {
    setState(() => _saving = true);
    try {
      await _results.unlockMarks(auth.schoolId!, _exam!);
      _snack('marks_unlocked'.tr());
      await _load();
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ------------------------------------------------------------------
  // Build
  // ------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    if (_loading) {
      return Scaffold(
          appBar: AppBar(title: Text('exam_enter_marks'.tr())),
          body: LoadingIndicator(message: 'loading'.tr()));
    }
    if (_error != null || _exam == null) {
      return Scaffold(
        appBar: AppBar(title: Text('exam_enter_marks'.tr())),
        body: AppErrorWidget(message: _error ?? 'exam_not_found'.tr(), onRetry: _load),
      );
    }

    final exam = _exam!;
    final canWork = auth.canManageClass(exam.classId);
    final editableRows = canWork && !exam.published;
    final locked = _anyLocked();
    final width = _nameW +
        exam.subjects.length * _cellW +
        _totalW +
        _pctW +
        _gradeW +
        _remarksW +
        24;

    return Scaffold(
      appBar: AppBar(
        title: Text(exam.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'exam_result_sheet'.tr(),
            icon: const Icon(Icons.table_chart_outlined),
            onPressed: () => context.push('/exams/${exam.id}/results'),
          ),
        ],
      ),
      body: Column(
        children: [
          if (exam.published)
            _banner(Icons.public, 'marks_published_banner'.tr(), AppColors.success)
          else if (!canWork)
            _banner(Icons.visibility, 'marks_read_only'.tr(), AppColors.textSecondary)
          else if (locked)
            _banner(Icons.lock, 'marks_locked_banner'.tr(), AppColors.primary,
                action: auth.isOwner
                    ? TextButton(
                        onPressed: _saving ? null : () => _unlock(auth),
                        child: Text('att_unlock'.tr()))
                    : null),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'marks_max_total'.tr(namedArgs: {'n': _n(exam.totalMax)}),
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                ),
                if (_dirty.isNotEmpty)
                  Text('marks_unsaved'.tr(namedArgs: {'n': '${_dirty.length}'}),
                      style: const TextStyle(
                          color: AppColors.warning, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          Expanded(
            child: _roster.isEmpty
                ? EmptyState(icon: Icons.groups_outlined, title: 'att_no_students'.tr())
                : Scrollbar(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: width,
                        child: Column(
                          children: [
                            _headerRow(exam),
                            Expanded(
                              child: ListView.builder(
                                itemCount: _roster.length,
                                itemBuilder: (context, i) =>
                                    _studentRow(auth, exam, _roster[i], editableRows),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
          if (editableRows && _roster.isNotEmpty)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: (_saving || _dirty.isEmpty) ? null : () => _saveDraft(auth),
                        icon: const Icon(Icons.save_outlined),
                        label: Text('marks_save_draft'.tr()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _saving ? null : () => _submit(auth),
                        icon: _saving
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.lock_outline),
                        label: Text('marks_submit'.tr()),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _banner(IconData icon, String text, Color color, {Widget? action}) {
    return Container(
      width: double.infinity,
      color: color.withValues(alpha: 0.1),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
          if (action != null) action,
        ],
      ),
    );
  }

  Widget _headerCell(String text, double w, {String? sub}) => SizedBox(
        width: w,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
            if (sub != null)
              Text(sub,
                  style: const TextStyle(fontSize: 10, color: AppColors.textSecondary)),
          ],
        ),
      );

  Widget _headerRow(ExamModel exam) {
    return Container(
      color: AppColors.primary.withValues(alpha: 0.08),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      child: Row(
        children: [
          SizedBox(
              width: _nameW,
              child: Text('marks_student'.tr(),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
          for (final s in exam.subjects)
            _headerCell(s.name, _cellW, sub: '/${_n(s.maxMarks)}'),
          _headerCell('marks_total'.tr(), _totalW),
          _headerCell('%', _pctW),
          _headerCell('marks_grade'.tr(), _gradeW),
          SizedBox(
              width: _remarksW,
              child: Text('marks_remarks'.tr(),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
        ],
      ),
    );
  }

  Widget _studentRow(
      AuthProvider auth, ExamModel exam, StudentSummaryModel s, bool editableRows) {
    final id = s.studentId;
    final rowEditable = editableRows && !_rowLocked(id);
    final p = _parse(id);
    final computed =
        p.marks.isEmpty ? null : ResultService.compute(exam, p.marks, _scale);
    final failed = computed != null && !computed.passed;

    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.divider.withValues(alpha: 0.7))),
      ),
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
      child: Row(
        children: [
          SizedBox(
            width: _nameW,
            child: Text('${s.rollNumber}. ${s.studentName}',
                maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
          for (final subject in exam.subjects) _markCell(id, subject, rowEditable),
          SizedBox(
            width: _totalW,
            child: Text(computed == null ? '-' : _n(computed.total),
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          SizedBox(
            width: _pctW,
            child: Text(computed == null ? '-' : computed.percentage.toStringAsFixed(1),
                textAlign: TextAlign.center),
          ),
          SizedBox(
            width: _gradeW,
            child: Text(computed == null ? '-' : computed.grade,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: failed ? AppColors.error : AppColors.success)),
          ),
          SizedBox(
            width: _remarksW,
            child: TextField(
              controller: _remarks[id],
              enabled: rowEditable,
              onChanged: (_) => setState(() => _dirty.add(id)),
              decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _markCell(String studentId, ExamSubject subject, bool editable) {
    final controller = _cells[studentId]![subject.name]!;
    final text = controller.text.trim();
    final v = double.tryParse(text);
    final invalid = text.isNotEmpty && (v == null || v < 0 || v > subject.maxMarks);
    final belowPass = !invalid && v != null && v + 0.0001 < subject.passMarks;

    return SizedBox(
      width: _cellW,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: TextField(
          controller: controller,
          enabled: editable,
          textAlign: TextAlign.center,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          style: TextStyle(
              fontWeight: FontWeight.w600,
              color: belowPass ? AppColors.error : null),
          onChanged: (_) => setState(() => _dirty.add(studentId)),
          decoration: InputDecoration(
            isDense: true,
            border: OutlineInputBorder(
                borderSide: BorderSide(color: invalid ? AppColors.error : AppColors.divider)),
            enabledBorder: OutlineInputBorder(
                borderSide: BorderSide(
                    color: invalid ? AppColors.error : AppColors.divider,
                    width: invalid ? 2 : 1)),
          ),
        ),
      ),
    );
  }
}
