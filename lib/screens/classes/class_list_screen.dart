import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/class_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/class_service.dart';
import '../../utils/format_utils.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';

/// Class list. Everyone can view; only the owner can add / edit / delete.
class ClassListScreen extends StatefulWidget {
  const ClassListScreen({super.key});

  @override
  State<ClassListScreen> createState() => _ClassListScreenState();
}

class _ClassListScreenState extends State<ClassListScreen> {
  final _service = ClassService();
  Stream<List<ClassModel>>? _stream;

  /// uid -> teacher name (owner only: reading /users is an owner right).
  Map<String, String> _teacherNames = {};
  bool _teachersLoaded = false;

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _loadTeachers(String schoolId) async {
    _teachersLoaded = true;
    try {
      final teachers = await _service.loadTeachers(schoolId);
      if (mounted) {
        setState(() => _teacherNames = {for (final t in teachers) t.uid: t.name});
      }
    } catch (_) {
      // Names are optional decoration.
    }
  }

  Future<void> _openDialog(String schoolId, {ClassModel? existing}) async {
    List<UserModel> teachers = [];
    try {
      teachers = await _service.loadTeachers(schoolId);
    } catch (_) {
      // The class can still be saved without a teacher list.
    }
    if (!mounted) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ClassDialog(
        schoolId: schoolId,
        existing: existing,
        teachers: teachers,
        service: _service,
      ),
    );
    if (saved == true) _snack('class_saved'.tr());
  }

  Future<void> _delete(String schoolId, ClassModel cls) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text('class_delete_confirm'.tr(namedArgs: {'name': cls.name})),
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
      await _service.deleteClass(schoolId, cls);
      _snack('class_deleted'.tr());
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final schoolId = auth.schoolId;
    if (schoolId == null) return LoadingIndicator(message: 'loading'.tr());
    _stream ??= _service.watchClasses(schoolId);
    if (auth.isOwner && !_teachersLoaded) _loadTeachers(schoolId);

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: auth.isOwner
          ? FloatingActionButton.extended(
              onPressed: () => _openDialog(schoolId),
              icon: const Icon(Icons.add),
              label: Text('class_add'.tr()),
            )
          : null,
      body: StreamBuilder<List<ClassModel>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) {
            return AppErrorWidget(message: AuthService.mapError(snap.error!).message);
          }
          if (!snap.hasData) return LoadingIndicator(message: 'loading'.tr());
          final classes = snap.data!;
          if (classes.isEmpty) {
            return EmptyState(
              icon: Icons.class_outlined,
              title: 'classes_empty'.tr(),
              subtitle: auth.isOwner ? 'classes_empty_hint'.tr() : null,
            );
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                itemCount: classes.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (context, i) {
                  final c = classes[i];
                  final teacher = c.teacherId == null ? null : _teacherNames[c.teacherId];
                  return Card(
                    margin: EdgeInsets.zero,
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: AppColors.primary,
                        child: Icon(Icons.class_, color: Colors.white),
                      ),
                      title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text([
                        'class_fee'.tr(namedArgs: {'amount': Fmt.pkr(c.monthlyFee)}),
                        if (teacher != null)
                          'teacher_label'.tr(namedArgs: {'name': teacher}),
                      ].join('  ·  ')),
                      trailing: auth.isOwner
                          ? PopupMenuButton<String>(
                              onSelected: (v) {
                                if (v == 'edit') _openDialog(schoolId, existing: c);
                                if (v == 'delete') _delete(schoolId, c);
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem(value: 'edit', child: Text('edit'.tr())),
                                PopupMenuItem(value: 'delete', child: Text('delete'.tr())),
                              ],
                            )
                          : null,
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Add / edit dialog
// ---------------------------------------------------------------------------
class _ClassDialog extends StatefulWidget {
  final String schoolId;
  final ClassModel? existing;
  final List<UserModel> teachers;
  final ClassService service;

  const _ClassDialog({
    required this.schoolId,
    required this.existing,
    required this.teachers,
    required this.service,
  });

  @override
  State<_ClassDialog> createState() => _ClassDialogState();
}

class _ClassDialogState extends State<_ClassDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name =
      TextEditingController(text: widget.existing?.name ?? '');
  late final TextEditingController _fee = TextEditingController(
      text: widget.existing == null ? '' : widget.existing!.monthlyFee.toStringAsFixed(0));
  String? _teacherId;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final t = widget.existing?.teacherId;
    if (t != null && widget.teachers.any((u) => u.uid == t)) _teacherId = t;
  }

  @override
  void dispose() {
    _name.dispose();
    _fee.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.saveClass(
        schoolId: widget.schoolId,
        existing: widget.existing,
        name: _name.text,
        teacherId: _teacherId,
        monthlyFee: double.parse(_fee.text.replaceAll(',', '').trim()),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = AuthService.mapError(e).message;
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? 'class_add'.tr() : 'class_edit'.tr()),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(labelText: 'class_name'.tr()),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'required_field'.tr() : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  value: _teacherId,
                  decoration: InputDecoration(labelText: 'class_teacher'.tr()),
                  items: [
                    DropdownMenuItem<String?>(
                        value: null, child: Text('class_no_teacher'.tr())),
                    ...widget.teachers.map(
                        (t) => DropdownMenuItem<String?>(value: t.uid, child: Text(t.name))),
                  ],
                  onChanged: (v) => setState(() => _teacherId = v),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _fee,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'monthly_fee'.tr(),
                    prefixText: 'PKR ',
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return 'required_field'.tr();
                    final n = double.tryParse(v.replaceAll(',', '').trim());
                    return (n == null || n < 0) ? 'err_invalid_amount'.tr() : null;
                  },
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: AppColors.error)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: Text('cancel'.tr()),
        ),
        ElevatedButton(
          onPressed: _busy ? null : _save,
          child: _busy
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Text('save'.tr()),
        ),
      ],
    );
  }
}
