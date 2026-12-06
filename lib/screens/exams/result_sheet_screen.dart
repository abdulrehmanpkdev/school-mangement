import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/class_model.dart';
import '../../models/exam_model.dart';
import '../../models/result_model.dart';
import '../../models/student_model.dart';
import '../../models/student_summary_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/class_service.dart';
import '../../services/pdf/result_pdf_service.dart';
import '../../services/result_service.dart';
import '../../services/student_service.dart';
import '../../utils/pdf_share.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';

/// Result sheet of one exam (one query by examId): table sorted by
/// position, fails in red, statistics, finalize & publish, report cards
/// and PDF export.
class ResultSheetScreen extends StatefulWidget {
  final String examId;
  const ResultSheetScreen({super.key, required this.examId});

  @override
  State<ResultSheetScreen> createState() => _ResultSheetScreenState();
}

class _ResultSheetScreenState extends State<ResultSheetScreen> {
  final _service = ResultService();
  final _students = StudentService();

  ExamModel? _exam;
  ClassModel? _class;
  List<ResultModel> _results = [];
  Map<String, StudentSummaryModel> _summaries = {};
  int _rosterSize = 0;

  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  static String _n(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  Future<void> _load() async {
    final schoolId = context.read<AuthProvider>().schoolId;
    if (schoolId == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final exam = await _service.getExam(schoolId, widget.examId);
      if (exam == null) {
        _error = 'exam_not_found'.tr();
      } else {
        final resultsFuture = _service.getResultsByExam(schoolId, exam.id);
        final rosterFuture = _students.getClassSummaries(schoolId, exam.classId);
        final classesFuture = ClassService().loadClasses(schoolId);
        final results = await resultsFuture;
        final roster = await rosterFuture;
        final classes = await classesFuture;

        results.sort((a, b) {
          final pa = a.position;
          final pb = b.position;
          if (pa != null && pb != null && pa != pb) return pa.compareTo(pb);
          if (pa != null && pb == null) return -1;
          if (pa == null && pb != null) return 1;
          final x = int.tryParse(a.rollNumber);
          final y = int.tryParse(b.rollNumber);
          if (x != null && y != null) return x.compareTo(y);
          return a.rollNumber.compareTo(b.rollNumber);
        });
        _exam = exam;
        _results = results;
        _rosterSize = roster.length;
        _summaries = {for (final s in roster) s.studentId: s};
        for (final c in classes) {
          if (c.id == exam.classId) _class = c;
        }
      }
    } catch (e) {
      _error = AuthService.mapError(e).message;
    }
    if (mounted) setState(() => _loading = false);
  }

  // ------------------------------------------------------------------
  // Actions
  // ------------------------------------------------------------------
  Future<void> _finalize(AuthProvider auth) async {
    final exam = _exam!;
    final missing = (_rosterSize - _results.length).clamp(0, 9999);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('result_publish'.tr()),
        content: Text([
          'result_publish_confirm'.tr(namedArgs: {'n': '${_results.length}'}),
          if (missing > 0) 'result_publish_missing'.tr(namedArgs: {'n': '$missing'}),
        ].join('\n\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr())),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text('result_publish'.tr())),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _busy = true);
    try {
      final outcome = await _service.finalizeAndPublish(
        schoolId: auth.schoolId!,
        exam: exam,
        results: _results,
      );
      final parts = <String>[
        outcome.synced ? 'result_published_done'.tr() : 'saved_offline'.tr(),
        if (outcome.pushSent) 'result_push_sent'.tr(),
        if (outcome.pushPending) 'result_push_pending'.tr(),
      ];
      _snack(parts.join('  '));
      if (outcome.pushErrorKey != null) _snack(outcome.pushErrorKey!.tr());
      await _load();
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unpublish(AuthProvider auth) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text('result_unpublish_confirm'.tr()),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr())),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('result_unpublish'.tr()),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await _service.unpublish(auth.schoolId!, _exam!);
      _snack('result_unpublished'.tr());
      await _load();
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportSheet(AuthProvider auth) async {
    final school = auth.school;
    if (school == null || _exam == null) return;
    setState(() => _busy = true);
    try {
      final bytes = await _service.generateResultSheetPDF(
        exam: _exam!,
        institution: school,
        className: _class?.name ?? '',
        results: _results,
      );
      await PdfShare.share(bytes, 'result_sheet_${_exam!.name}.pdf'.replaceAll(' ', '_'));
    } catch (_) {
      _snack('fee_receipt_failed'.tr());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reportCard(AuthProvider auth, ResultModel r) async {
    final school = auth.school;
    final schoolId = auth.schoolId;
    if (school == null || schoolId == null || _exam == null) return;
    setState(() => _busy = true);
    try {
      final StudentModel? student = await _students.getStudentById(schoolId, r.studentId);
      final bytes = await _service.generateReportCardPDF(
        result: r,
        exam: _exam!,
        institution: school,
        className: _class?.name ?? '',
        fatherName: student?.fatherName ?? '',
        summary: _summaries[r.studentId],
        workingDays: _class?.workingDays ?? 0,
        classSize: _results.length,
      );
      await PdfShare.share(
          bytes, 'report_card_${r.rollNumber}_${r.studentName}.pdf'.replaceAll(' ', '_'),
          message: '${school.name} - ${r.studentName} (${_exam!.name})');
    } catch (e) {
      _snack(e is AppAuthException ? e.message : 'fee_receipt_failed'.tr());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _allReportCards(AuthProvider auth) async {
    final school = auth.school;
    final schoolId = auth.schoolId;
    final exam = _exam;
    if (school == null || schoolId == null || exam == null || _results.isEmpty) return;
    setState(() => _busy = true);
    try {
      final students = await _students.getClassStudents(schoolId, exam.classId);
      final fathers = {for (final s in students) s.id: s.fatherName};
      final byRoll = [..._results]..sort((a, b) {
          final x = int.tryParse(a.rollNumber);
          final y = int.tryParse(b.rollNumber);
          if (x != null && y != null) return x.compareTo(y);
          return a.rollNumber.compareTo(b.rollNumber);
        });
      final cards = [
        for (final r in byRoll)
          ReportCardData(
            result: r,
            exam: exam,
            school: school,
            className: _class?.name ?? '',
            fatherName: fathers[r.studentId] ?? '',
            attendancePercent: _summaries[r.studentId]
                ?.attendancePercent(_class?.workingDays ?? 0),
            classSize: _results.length,
          ),
      ];
      final bytes = await _service.generateReportCardsPDF(cards);
      await PdfShare.share(bytes, 'report_cards_${exam.name}.pdf'.replaceAll(' ', '_'));
    } catch (e) {
      _snack(e is AppAuthException ? e.message : 'fee_receipt_failed'.tr());
    } finally {
      if (mounted) setState(() => _busy = false);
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
          appBar: AppBar(title: Text('exam_result_sheet'.tr())),
          body: LoadingIndicator(message: 'loading'.tr()));
    }
    if (_error != null || _exam == null) {
      return Scaffold(
        appBar: AppBar(title: Text('exam_result_sheet'.tr())),
        body: AppErrorWidget(message: _error ?? 'exam_not_found'.tr(), onRetry: _load),
      );
    }

    final exam = _exam!;
    final canWork = auth.canManageClass(exam.classId);
    final allLocked = _results.isNotEmpty && _results.every((r) => r.isLocked);

    return Scaffold(
      appBar: AppBar(
        title: Text(exam.name, overflow: TextOverflow.ellipsis),
        actions: [
          if (_busy)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
            ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'sheet') _exportSheet(auth);
              if (v == 'cards') _allReportCards(auth);
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'sheet', child: Text('result_export_sheet'.tr())),
              PopupMenuItem(value: 'cards', child: Text('result_all_cards'.tr())),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          _statusBanner(auth, exam, canWork, allLocked),
          if (_results.isNotEmpty) _stats(),
          Expanded(
            child: _results.isEmpty
                ? EmptyState(
                    icon: Icons.assignment_outlined,
                    title: 'result_none'.tr(),
                    subtitle: canWork ? 'result_none_hint'.tr() : null,
                  )
                : _table(auth, exam),
          ),
        ],
      ),
    );
  }

  Widget _statusBanner(AuthProvider auth, ExamModel exam, bool canWork, bool allLocked) {
    late final Color color;
    late final String text;
    Widget? action;

    if (exam.published) {
      color = AppColors.success;
      text = 'result_status_published'.tr();
      if (auth.isOwner) {
        action = TextButton(
            onPressed: _busy ? null : () => _unpublish(auth),
            child: Text('result_unpublish'.tr()));
      }
    } else if (allLocked) {
      color = AppColors.primary;
      text = 'result_status_ready'.tr();
      if (canWork) {
        action = ElevatedButton.icon(
          onPressed: _busy ? null : () => _finalize(auth),
          icon: const Icon(Icons.publish),
          label: Text('result_publish'.tr()),
        );
      }
    } else {
      color = AppColors.warning;
      text = 'result_status_draft'
          .tr(namedArgs: {'n': '${_results.length}', 'total': '$_rosterSize'});
      if (canWork) {
        action = OutlinedButton(
          onPressed: () => context.push('/exams/${exam.id}/marks'),
          child: Text('exam_enter_marks'.tr()),
        );
      }
    }

    return Container(
      width: double.infinity,
      color: color.withValues(alpha: 0.1),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600))),
          if (action != null) action,
        ],
      ),
    );
  }

  Widget _stats() {
    final passed = _results.where((r) => r.passed).length;
    Widget tile(String label, String value, [Color? color]) => Expanded(
          child: Card(
            margin: const EdgeInsets.symmetric(horizontal: 3),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: [
                  Text(label,
                      style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                  const SizedBox(height: 2),
                  Text(value,
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w800, color: color)),
                ],
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(9, 8, 9, 0),
      child: Row(
        children: [
          tile('result_stat_students'.tr(), '${_results.length}'),
          tile('result_stat_passed'.tr(), '$passed', AppColors.success),
          tile('result_stat_failed'.tr(), '${_results.length - passed}',
              _results.length - passed > 0 ? AppColors.error : null),
          tile('result_stat_avg'.tr(),
              '${ResultService.average(_results).toStringAsFixed(1)}%'),
        ],
      ),
    );
  }

  Widget _table(AuthProvider auth, ExamModel exam) {
    return Scrollbar(
      child: SingleChildScrollView(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 44,
            dataRowMinHeight: 40,
            dataRowMaxHeight: 48,
            columnSpacing: 18,
            columns: [
              DataColumn(label: Text('result_col_pos'.tr())),
              DataColumn(label: Text('result_col_roll'.tr())),
              DataColumn(label: Text('result_col_name'.tr())),
              for (final s in exam.subjects)
                DataColumn(label: Text(s.name), numeric: true),
              DataColumn(label: Text('marks_total'.tr()), numeric: true),
              const DataColumn(label: Text('%'), numeric: true),
              DataColumn(label: Text('marks_grade'.tr())),
              const DataColumn(label: Text('')),
            ],
            rows: [
              for (final r in _results)
                DataRow(
                  cells: [
                    DataCell(Text(r.position?.toString() ?? '-')),
                    DataCell(Text(r.rollNumber)),
                    DataCell(Text(r.studentName,
                        style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: r.passed ? null : AppColors.error))),
                    for (final s in exam.subjects)
                      DataCell(Text(
                        _n(r.marks[s.name] ?? 0),
                        style: TextStyle(
                            color: (r.marks[s.name] ?? 0) + 0.0001 < s.passMarks
                                ? AppColors.error
                                : null),
                      )),
                    DataCell(Text('${_n(r.total)}/${_n(r.totalMax)}')),
                    DataCell(Text(r.percentage.toStringAsFixed(1))),
                    DataCell(Text(r.grade,
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: r.passed ? AppColors.success : AppColors.error))),
                    DataCell(IconButton(
                      tooltip: 'result_report_card'.tr(),
                      icon: const Icon(Icons.picture_as_pdf, size: 20),
                      onPressed: _busy ? null : () => _reportCard(auth, r),
                    )),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
