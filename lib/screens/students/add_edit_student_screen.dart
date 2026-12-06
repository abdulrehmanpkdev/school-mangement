import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/class_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/class_service.dart';
import '../../services/student_service.dart';
import '../../utils/format_utils.dart';
import '../../utils/validators.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';
import '../../widgets/forms/phone_field.dart';

/// Add (studentId == null) or edit a student. Owner only.
class AddEditStudentScreen extends StatefulWidget {
  final String? studentId;
  const AddEditStudentScreen({super.key, this.studentId});

  @override
  State<AddEditStudentScreen> createState() => _AddEditStudentScreenState();
}

class _AddEditStudentScreenState extends State<AddEditStudentScreen> {
  final _formKey = GlobalKey<FormState>();
  final _students = StudentService();
  final _classService = ClassService();

  final _name = TextEditingController();
  final _father = TextEditingController();
  final _roll = TextEditingController();
  final _fatherPhone = TextEditingController();
  final _motherPhone = TextEditingController();
  final _address = TextEditingController();
  final _fee = TextEditingController();

  List<ClassModel> _classes = [];
  String? _classId;
  DateTime? _dob;
  DateTime _admission = DateTime.now();
  bool _active = true;

  /// Roll numbers already used by ACTIVE students of the chosen class.
  Set<String> _usedRolls = {};
  bool _rollTouched = false;
  bool _feeTouched = false;

  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  String? _saveError;

  bool get _isEdit => widget.studentId != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_name, _father, _roll, _fatherPhone, _motherPhone, _address, _fee]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final schoolId = context.read<AuthProvider>().schoolId;
    if (schoolId == null) return;
    try {
      _classes = await _classService.loadClasses(schoolId);

      if (_isEdit) {
        final student = await _students.getStudentById(schoolId, widget.studentId!);
        if (student == null) {
          _loadError = 'student_not_found'.tr();
        } else {
          _name.text = student.name;
          _father.text = student.fatherName;
          _roll.text = student.rollNumber;
          _fatherPhone.text = student.fatherPhone;
          _motherPhone.text = student.motherPhone ?? '';
          _address.text = student.address;
          _fee.text = student.monthlyFee.toStringAsFixed(0);
          _dob = student.dob;
          _admission = student.admissionDate;
          _active = student.active;
          _classId = _classes.any((c) => c.id == student.classId) ? student.classId : null;
          _rollTouched = true;
          _feeTouched = true;
          if (_classId != null) await _loadRolls(schoolId, _classId!);
        }
      }
    } catch (e) {
      _loadError = AuthService.mapError(e).message;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadRolls(String schoolId, String classId) async {
    try {
      final list = await _students.getClassSummaries(schoolId, classId);
      final used = <String>{};
      var maxRoll = 0;
      for (final s in list) {
        // In edit mode our own roll number is not a duplicate.
        if (_isEdit && s.studentId == widget.studentId) continue;
        used.add(s.rollNumber);
        final n = int.tryParse(s.rollNumber);
        if (n != null && n > maxRoll) maxRoll = n;
      }
      _usedRolls = used;
      if (!_isEdit && !_rollTouched) _roll.text = '${maxRoll + 1}';
    } catch (_) {
      // Offline with nothing cached: suggestions are optional.
      _usedRolls = {};
    }
  }

  Future<void> _onClassChanged(String? classId) async {
    if (classId == null) return;
    final schoolId = context.read<AuthProvider>().schoolId;
    setState(() => _classId = classId);
    final cls = _classes.firstWhere((c) => c.id == classId);
    if (!_feeTouched || _fee.text.trim().isEmpty) {
      _fee.text = cls.monthlyFee.toStringAsFixed(0);
    }
    if (schoolId != null) {
      await _loadRolls(schoolId, classId);
      if (mounted) setState(() {});
    }
  }

  Future<void> _pickDate({required bool dob}) async {
    final now = DateTime.now();
    final initial = dob ? (_dob ?? DateTime(now.year - 8)) : _admission;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1990),
      lastDate: dob ? now : DateTime(now.year + 1),
    );
    if (picked == null) return;
    setState(() {
      if (dob) {
        _dob = picked;
      } else {
        _admission = picked;
      }
    });
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    if (_classId == null) {
      setState(() => _saveError = 'select_class'.tr());
      return;
    }
    final auth = context.read<AuthProvider>();
    final schoolId = auth.schoolId;
    if (schoolId == null) return;

    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final fee = double.parse(_fee.text.replaceAll(',', '').trim());
      final StudentWriteResult result;
      if (_isEdit) {
        result = await _students.updateStudent(
          schoolId: schoolId,
          studentId: widget.studentId!,
          name: _name.text,
          fatherName: _father.text,
          classId: _classId!,
          rollNumber: _roll.text,
          dob: _dob,
          fatherPhone: _fatherPhone.text,
          motherPhone: _motherPhone.text,
          address: _address.text,
          monthlyFee: fee,
          admissionDate: _admission,
        );
      } else {
        result = await _students.addStudent(
          schoolId: schoolId,
          parentIdPrefix: auth.school?.parentIdPrefix ?? '',
          updatedBy: auth.firebaseUser?.uid ?? '',
          name: _name.text,
          fatherName: _father.text,
          classId: _classId!,
          rollNumber: _roll.text,
          dob: _dob,
          fatherPhone: _fatherPhone.text,
          motherPhone: _motherPhone.text,
          address: _address.text,
          monthlyFee: fee,
          admissionDate: _admission,
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(result.synced ? 'student_saved'.tr() : 'saved_offline'.tr()),
      ));
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/students');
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

  Widget _dateField({
    required String label,
    required DateTime? value,
    required bool dob,
  }) {
    return InkWell(
      onTap: _saving ? null : () => _pickDate(dob: dob),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          suffixIcon: const Icon(Icons.calendar_today, size: 18),
        ),
        child: Text(value == null ? 'pick_date'.tr() : Fmt.date(value)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = _isEdit ? 'student_edit'.tr() : 'student_add'.tr();

    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: LoadingIndicator(message: 'loading'.tr()),
      );
    }
    if (_loadError != null) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: AppErrorWidget(message: _loadError!),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_classes.isEmpty) ...[
                          Text('no_classes_yet'.tr(),
                              style: const TextStyle(color: AppColors.warning)),
                          const SizedBox(height: 12),
                        ],
                        TextFormField(
                          controller: _name,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(
                            labelText: 'student_name'.tr(),
                            border: const OutlineInputBorder(),
                          ),
                          validator: Validators.requiredField,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _father,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(
                            labelText: 'father_name'.tr(),
                            border: const OutlineInputBorder(),
                          ),
                          validator: Validators.requiredField,
                        ),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          value: _classId,
                          decoration: InputDecoration(
                            labelText: 'class_label'.tr(),
                            border: const OutlineInputBorder(),
                          ),
                          items: _classes
                              .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                              .toList(),
                          onChanged: _saving ? null : _onClassChanged,
                          validator: (v) => v == null ? 'select_class'.tr() : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _roll,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => _rollTouched = true,
                          decoration: InputDecoration(
                            labelText: 'roll_number'.tr(),
                            border: const OutlineInputBorder(),
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) return 'required_field'.tr();
                            if (_usedRolls.contains(v.trim())) return 'roll_duplicate'.tr();
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),
                        _dateField(label: 'dob'.tr(), value: _dob, dob: true),
                        const SizedBox(height: 14),
                        PhoneField(controller: _fatherPhone, label: 'father_phone'.tr()),
                        const SizedBox(height: 14),
                        PhoneField(
                          controller: _motherPhone,
                          label: 'mother_phone'.tr(),
                          required: false,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _address,
                          maxLines: 2,
                          decoration: InputDecoration(
                            labelText: 'address_optional'.tr(),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _fee,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => _feeTouched = true,
                          decoration: InputDecoration(
                            labelText: 'monthly_fee'.tr(),
                            prefixText: 'PKR ',
                            border: const OutlineInputBorder(),
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) return 'required_field'.tr();
                            final n = double.tryParse(v.replaceAll(',', '').trim());
                            return (n == null || n < 0) ? 'err_invalid_amount'.tr() : null;
                          },
                        ),
                        const SizedBox(height: 14),
                        _dateField(
                          label: 'admission_date'.tr(),
                          value: _admission,
                          dob: false,
                        ),
                        if (_isEdit) ...[
                          const SizedBox(height: 6),
                          // Active/inactive is changed from the detail screen
                          // (it also updates the counters).
                          Row(
                            children: [
                              Icon(_active ? Icons.check_circle : Icons.block,
                                  size: 18,
                                  color: _active ? AppColors.success : AppColors.textSecondary),
                              const SizedBox(width: 8),
                              Text(_active ? 'active_label'.tr() : 'inactive_label'.tr()),
                            ],
                          ),
                        ],
                        if (_saveError != null) ...[
                          const SizedBox(height: 12),
                          Text(_saveError!,
                              style: const TextStyle(color: AppColors.error),
                              textAlign: TextAlign.center),
                        ],
                        const SizedBox(height: 20),
                        ElevatedButton(
                          onPressed: (_saving || _classes.isEmpty) ? null : _save,
                          child: _saving
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white),
                                )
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
}
