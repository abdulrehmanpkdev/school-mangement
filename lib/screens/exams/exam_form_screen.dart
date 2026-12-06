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
import '../../services/grading_service.dart';
import '../../services/result_service.dart';
import '../../utils/format_utils.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';

class _SubjectRow {
  final TextEditingController name;
  final TextEditingController max;
  final TextEditingController pass;
  _SubjectRow(String n, String m, String p)
      : name = TextEditingController(text: n),
        max = TextEditingController(text: m),
        pass = TextEditingController(text: p);

  void dispose() {
    name.dispose();
    max.dispose();
    pass.dispose();
  }
}

/// Create (examId == null) or edit an exam. Teachers can only use their own
/// classes. Once marks exist, the class and subjects are locked.
class ExamFormScreen extends StatefulWidget {
  final String? examId;
  const ExamFormScreen({super.key, this.examId});

  @override
  State<ExamFormScreen> createState() => _ExamFormScreenState();
}

class _ExamFormScreenState extends State<ExamFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _results = ResultService();
  final _name = TextEditingController();

  List<ClassModel> _classes = [];
  final List<_SubjectRow> _subjects = [];
  String _type = ExamType.term;
  DateTime _date = DateTime.now();
  String? _classId;
  String? _gradingOverride; // null = institution default

  ExamModel? _existing;
  bool _hasResults = false;
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  String? _saveError;

  bool get _isEdit => widget.examId != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    for (final s in _subjects) {
      s.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final auth = context.read<AuthProvider>();
    final schoolId = auth.schoolId;
    if (schoolId == null) return;
    try {
      final all = await ClassService().loadClasses(schoolId);
      _classes = all.where((c) => auth.canManageClass(c.id)).toList();

      if (_isEdit) {
        final exam = await _results.getExam(schoolId, widget.examId!);
        if (exam == null) {
          _loadError = 'exam_not_found'.tr();
        } else {
          _existing = exam;
          _name.text = exam.name;
          _type = exam.type;
          _date = exam.examDate;
          _classId = exam.classId;
          _gradingOverride = exam.gradingSystem;
          for (final s in exam.subjects) {
            _subjects.add(_SubjectRow(s.name, _n(s.maxMarks), _n(s.passMarks)));
          }
          _hasResults = await _results.hasResults(schoolId, exam.id);
        }
      } else if (_classes.isNotEmpty) {
        _classId = _classes.first.id;
      }
    } catch (e) {
      _loadError = AuthService.mapError(e).message;
    }
    if (mounted) setState(() => _loading = false);
  }

  static String _n(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  /// Default pass marks = the scale's pass percentage of the maximum.
  String _defaultPass(double max) {
    final school = context.read<AuthProvider>().school;
    final scale = GradingService.scaleFor(school, examSystem: _gradingOverride);
    return _n((GradingService.passPercent(scale) * max / 100).roundToDouble());
  }

  void _addSubject([String name = '']) {
    setState(() => _subjects.add(_SubjectRow(name, '100', _defaultPass(100))));
  }

  void _addCommon() {
    const common = ['English', 'Urdu', 'Mathematics', 'Science', 'Islamiat', 'Social Studies'];
    final existing = _subjects.map((s) => s.name.text.trim().toLowerCase()).toSet();
    setState(() {
      for (final n in common) {
        if (!existing.contains(n.toLowerCase())) {
          _subjects.add(_SubjectRow(n, '100', _defaultPass(100)));
        }
      }
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(DateTime.now().year - 3),
      lastDate: DateTime(DateTime.now().year + 2),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    if (_classId == null) {
      setState(() => _saveError = 'select_class'.tr());
      return;
    }
    if (_subjects.isEmpty) {
      setState(() => _saveError = 'exam_need_subject'.tr());
      return;
    }
    final names = _subjects.map((s) => s.name.text.trim().toLowerCase()).toList();
    if (names.toSet().length != names.length) {
      setState(() => _saveError = 'exam_subject_duplicate'.tr());
      return;
    }

    final auth = context.read<AuthProvider>();
    final schoolId = auth.schoolId;
    final school = auth.school;
    if (schoolId == null || school == null) return;

    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final subjects = _subjects
          .map((s) => ExamSubject(
                name: s.name.text.trim(),
                maxMarks: double.parse(s.max.text.trim()),
                passMarks: double.parse(s.pass.text.trim()),
              ))
          .toList();
      final year = AcademicYear.label(_date, school.academicYearStartMonth);

      if (_isEdit) {
        final old = _existing!;
        final renamed = old.name != _name.text.trim() ||
            old.examDate.year != _date.year ||
            old.examDate.month != _date.month ||
            old.examDate.day != _date.day;
        await _results.updateExam(
          schoolId: schoolId,
          exam: ExamModel(
            id: old.id,
            name: _name.text.trim(),
            type: _type,
            examDate: _date,
            classId: _hasResults ? old.classId : _classId!,
            academicYear: year,
            subjects: _hasResults ? old.subjects : subjects,
            gradingSystem: _gradingOverride,
            createdBy: old.createdBy,
          ),
          changeStructure: !_hasResults,
          propagateToResults: _hasResults && renamed && auth.isOwner,
        );
      } else {
        await _results.createExam(
          schoolId: schoolId,
          name: _name.text,
          type: _type,
          examDate: _date,
          classId: _classId!,
          academicYear: year,
          subjects: subjects,
          gradingSystem: _gradingOverride,
          createdBy: auth.firebaseUser?.uid ?? '',
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('exam_saved'.tr())));
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/exams');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saveError = AuthService.mapError(e).message;
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final title = _isEdit ? 'exam_edit'.tr() : 'exam_new'.tr();

    if (_loading) {
      return Scaffold(
          appBar: AppBar(title: Text(title)),
          body: LoadingIndicator(message: 'loading'.tr()));
    }
    if (_loadError != null) {
      return Scaffold(
          appBar: AppBar(title: Text(title)), body: AppErrorWidget(message: _loadError!));
    }

    // Marks exist: only the owner may rename / re-date (results are copied).
    final nameLocked = _hasResults && !auth.isOwner;
    final structureLocked = _hasResults;

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (structureLocked)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text('exam_structure_locked'.tr(),
                                style: const TextStyle(color: AppColors.warning)),
                          ),
                        TextFormField(
                          controller: _name,
                          enabled: !nameLocked,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(
                            labelText: 'exam_name'.tr(),
                            hintText: 'Mid Term 2026',
                            border: const OutlineInputBorder(),
                          ),
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? 'required_field'.tr() : null,
                        ),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          value: _type,
                          decoration: InputDecoration(
                            labelText: 'exam_type'.tr(),
                            border: const OutlineInputBorder(),
                          ),
                          items: ExamType.all
                              .map((t) => DropdownMenuItem(
                                  value: t, child: Text(ExamType.labelKey(t).tr())))
                              .toList(),
                          onChanged: (v) => setState(() => _type = v ?? _type),
                        ),
                        const SizedBox(height: 14),
                        InkWell(
                          onTap: nameLocked ? null : _pickDate,
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: 'exam_date'.tr(),
                              border: const OutlineInputBorder(),
                              suffixIcon: const Icon(Icons.calendar_today, size: 18),
                            ),
                            child: Text(Fmt.date(_date)),
                          ),
                        ),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          value: _classes.any((c) => c.id == _classId) ? _classId : null,
                          decoration: InputDecoration(
                            labelText: 'class_label'.tr(),
                            border: const OutlineInputBorder(),
                          ),
                          items: _classes
                              .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                              .toList(),
                          onChanged: structureLocked
                              ? null
                              : (v) => setState(() => _classId = v),
                          validator: (v) => v == null ? 'select_class'.tr() : null,
                        ),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String?>(
                          value: _gradingOverride,
                          decoration: InputDecoration(
                            labelText: 'exam_grading'.tr(),
                            border: const OutlineInputBorder(),
                          ),
                          items: [
                            DropdownMenuItem<String?>(
                                value: null, child: Text('exam_grading_default'.tr())),
                            DropdownMenuItem<String?>(
                                value: GradingService.matric,
                                child: Text('grading_matric'.tr())),
                            DropdownMenuItem<String?>(
                                value: GradingService.olevel,
                                child: Text('grading_olevel'.tr())),
                            DropdownMenuItem<String?>(
                                value: GradingService.custom,
                                child: Text('grading_custom'.tr())),
                          ],
                          onChanged: (v) => setState(() => _gradingOverride = v),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(
                              child: Text('exam_subjects'.tr(),
                                  style: const TextStyle(
                                      fontSize: 15, fontWeight: FontWeight.w700)),
                            ),
                            if (!structureLocked) ...[
                              TextButton(
                                  onPressed: _addCommon, child: Text('exam_add_common'.tr())),
                              TextButton.icon(
                                onPressed: _addSubject,
                                icon: const Icon(Icons.add, size: 18),
                                label: Text('exam_add_subject'.tr()),
                              ),
                            ],
                          ],
                        ),
                        for (var i = 0; i < _subjects.length; i++) _subjectRow(i, structureLocked),
                        if (_saveError != null) ...[
                          const SizedBox(height: 12),
                          Text(_saveError!,
                              style: const TextStyle(color: AppColors.error),
                              textAlign: TextAlign.center),
                        ],
                        const SizedBox(height: 20),
                        ElevatedButton(
                          onPressed: _saving ? null : _save,
                          child: _saving
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white))
                              : Text('save'.tr()),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _subjectRow(int i, bool locked) {
    final s = _subjects[i];
    String? numberRule(String? v) {
      final n = double.tryParse((v ?? '').trim());
      return (n == null || n < 0) ? 'err_invalid_amount'.tr() : null;
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: TextFormField(
              controller: s.name,
              enabled: !locked,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'exam_subject_name'.tr(),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'required_field'.tr() : null,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: TextFormField(
              controller: s.max,
              enabled: !locked,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'exam_max'.tr(),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
              validator: (v) {
                final rule = numberRule(v);
                if (rule != null) return rule;
                return double.parse(v!.trim()) <= 0 ? 'err_invalid_amount'.tr() : null;
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: TextFormField(
              controller: s.pass,
              enabled: !locked,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'exam_pass'.tr(),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
              validator: (v) {
                final rule = numberRule(v);
                if (rule != null) return rule;
                final max = double.tryParse(s.max.text.trim()) ?? 0;
                return double.parse(v!.trim()) > max ? 'exam_pass_too_high'.tr() : null;
              },
            ),
          ),
          if (!locked)
            IconButton(
              icon: const Icon(Icons.delete_outline, color: AppColors.error),
              onPressed: () => setState(() {
                _subjects.removeAt(i).dispose();
              }),
            ),
        ],
      ),
    );
  }
}
