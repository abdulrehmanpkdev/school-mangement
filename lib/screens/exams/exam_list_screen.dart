import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../app/academic_year.dart';
import '../../app/theme.dart';
import '../../models/class_model.dart';
import '../../models/exam_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/class_service.dart';
import '../../services/result_service.dart';
import '../../utils/academic_year_utils.dart';
import '../../utils/format_utils.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';

/// Exams of one academic year, optionally one class. Owner / teacher can
/// create and enter marks; staff can only open the result sheets.
class ExamListScreen extends StatefulWidget {
  const ExamListScreen({super.key});

  @override
  State<ExamListScreen> createState() => _ExamListScreenState();
}

class _ExamListScreenState extends State<ExamListScreen> {
  final _results = ResultService();
  final _classes = ClassService();

  Stream<List<ClassModel>>? _classStream;
  Stream<List<ExamModel>>? _examStream;
  String? _streamKey;

  String? _classId; // null = all classes
  String? _year; // academic year label (null = current)

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _delete(String schoolId, ExamModel exam) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text('exam_delete_confirm'.tr(namedArgs: {'name': exam.name})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr())),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('delete'.tr()),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _results.deleteExam(schoolId, exam);
      _snack('exam_deleted'.tr());
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final schoolId = auth.schoolId;
    final school = auth.school;
    if (schoolId == null || school == null) {
      return LoadingIndicator(message: 'loading'.tr());
    }
    final startMonth = school.academicYearStartMonth;
    final year = _year ?? AcademicYear.current(school);
    final canCreate = auth.isOwner || auth.isTeacher;

    _classStream ??= _classes.watchClasses(schoolId);
    final key = '$year|${_classId ?? ''}';
    if (_streamKey != key || _examStream == null) {
      _streamKey = key;
      _examStream = _results.watchExams(schoolId, classId: _classId, academicYear: year);
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              onPressed: () => context.push('/exams/new'),
              icon: const Icon(Icons.add),
              label: Text('exam_new'.tr()),
            )
          : null,
      body: StreamBuilder<List<ClassModel>>(
        stream: _classStream,
        builder: (context, classSnap) {
          if (classSnap.hasError) {
            return AppErrorWidget(message: AuthService.mapError(classSnap.error!).message);
          }
          if (!classSnap.hasData) return LoadingIndicator(message: 'loading'.tr());

          // A teacher only works with their own classes.
          final visible = classSnap.data!
              .where((c) => !auth.isTeacher || auth.assignedClassIds.contains(c.id))
              .toList();
          final names = {for (final c in classSnap.data!) c.id: c.name};
          final visibleIds = visible.map((c) => c.id).toSet();

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => setState(
                          () => _year = AcademicYearUtils.previousLabel(year, startMonth)),
                    ),
                    Text('fee_year'.tr(namedArgs: {'label': year}),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    IconButton(
                      icon: const Icon(Icons.chevron_right),
                      onPressed: year == AcademicYear.current(school)
                          ? null
                          : () => setState(
                              () => _year = AcademicYear.next(year, startMonth)),
                    ),
                    if (auth.isOwner)
                      TextButton.icon(
                        onPressed: () => context.push('/exams/grading'),
                        icon: const Icon(Icons.grade_outlined, size: 18),
                        label: Text('grading_scale_title'.tr()),
                      ),
                  ],
                ),
              ),
              SizedBox(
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
                    for (final c in visible)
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
              ),
              Expanded(
                child: StreamBuilder<List<ExamModel>>(
                  stream: _examStream,
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return AppErrorWidget(
                          message: AuthService.mapError(snap.error!).message);
                    }
                    if (!snap.hasData) return LoadingIndicator(message: 'loading'.tr());
                    final exams = snap.data!
                        .where((e) => !auth.isTeacher || visibleIds.contains(e.classId))
                        .toList();
                    if (exams.isEmpty) {
                      return EmptyState(
                        icon: Icons.assignment_outlined,
                        title: 'exam_none'.tr(),
                        subtitle: canCreate ? 'exam_none_hint'.tr() : null,
                      );
                    }
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 780),
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                          itemCount: exams.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 6),
                          itemBuilder: (context, i) {
                            final e = exams[i];
                            final canWork = auth.canManageClass(e.classId);
                            return _ExamCard(
                              exam: e,
                              className: names[e.classId] ?? '',
                              canEnterMarks: canWork,
                              canEdit: canWork && !e.published,
                              canDelete: auth.isOwner && !e.published,
                              onDelete: () => _delete(schoolId, e),
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ExamCard extends StatelessWidget {
  final ExamModel exam;
  final String className;
  final bool canEnterMarks;
  final bool canEdit;
  final bool canDelete;
  final VoidCallback onDelete;

  const _ExamCard({
    required this.exam,
    required this.className,
    required this.canEnterMarks,
    required this.canEdit,
    required this.canDelete,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final color = exam.published ? AppColors.success : AppColors.warning;
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        onTap: () => context.push('/exams/${exam.id}/results'),
        title: Text(exam.name, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text([
          className,
          ExamType.labelKey(exam.type).tr(),
          Fmt.date(exam.examDate),
          'exam_subjects_count'.tr(namedArgs: {'n': '${exam.subjects.length}'}),
        ].where((e) => e.isNotEmpty).join('  ·  ')),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Chip(
              visualDensity: VisualDensity.compact,
              side: BorderSide.none,
              backgroundColor: color.withValues(alpha: 0.15),
              label: Text(
                exam.published ? 'exam_published'.tr() : 'exam_draft'.tr(),
                style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w700),
              ),
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                switch (v) {
                  case 'marks':
                    context.push('/exams/${exam.id}/marks');
                    break;
                  case 'results':
                    context.push('/exams/${exam.id}/results');
                    break;
                  case 'edit':
                    context.push('/exams/${exam.id}/edit');
                    break;
                  case 'delete':
                    onDelete();
                    break;
                }
              },
              itemBuilder: (_) => [
                if (canEnterMarks)
                  PopupMenuItem(value: 'marks', child: Text('exam_enter_marks'.tr())),
                PopupMenuItem(value: 'results', child: Text('exam_result_sheet'.tr())),
                if (canEdit) PopupMenuItem(value: 'edit', child: Text('edit'.tr())),
                if (canDelete) PopupMenuItem(value: 'delete', child: Text('delete'.tr())),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
