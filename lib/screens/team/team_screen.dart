import 'dart:ui' as ui;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../models/class_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/team_service.dart';
import '../../utils/phone_utils.dart';
import '../../utils/validators.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';
import '../../widgets/forms/phone_field.dart';

/// Owner-only: list teachers/staff, add accounts, assign classes,
/// deactivate, and send password-reset emails.
class TeamScreen extends StatefulWidget {
  const TeamScreen({super.key});

  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> {
  final _team = TeamService();
  final _auth = AuthService();

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addMember(String schoolId, String institutionName) async {
    List<ClassModel> classes = [];
    try {
      classes = await _team.loadClasses(schoolId);
    } catch (_) {
      // Adding a member must still work when classes cannot be loaded.
    }
    if (!mounted) return;

    final result = await showDialog<_NewMemberData>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddMemberDialog(
        classes: classes,
        schoolId: schoolId,
        authService: _auth,
      ),
    );
    if (result == null || !mounted) return;

    // Assign classes (updates class.teacherId too) after the account exists.
    if (result.credentials != null &&
        result.role == UserRole.teacher &&
        result.assignedClassIds.isNotEmpty) {
      try {
        final member = UserModel(
          uid: result.credentials!.uid,
          name: result.credentials!.name,
          role: UserRole.teacher,
          schoolId: schoolId,
          createdAt: DateTime.now(),
        );
        await _team.setAssignedClasses(
          schoolId: schoolId,
          member: member,
          newIds: result.assignedClassIds.toSet(),
          classes: classes,
        );
      } catch (e) {
        _snack(AuthService.mapError(e).message);
      }
    }

    if (result.credentials != null && mounted) {
      await showDialog<void>(
        context: context,
        builder: (_) => _CredentialsDialog(
          credentials: result.credentials!,
          institutionName: institutionName,
        ),
      );
    }
  }

  Future<void> _editClasses(String schoolId, UserModel member) async {
    List<ClassModel> classes;
    try {
      classes = await _team.loadClasses(schoolId);
    } catch (e) {
      _snack(AuthService.mapError(e).message);
      return;
    }
    if (!mounted) return;
    if (classes.isEmpty) {
      _snack('team_no_classes'.tr());
      return;
    }

    final selected = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _ClassPickerDialog(
        classes: classes,
        initial: member.assignedClassIds.toSet(),
      ),
    );
    if (selected == null) return;
    try {
      await _team.setAssignedClasses(
        schoolId: schoolId,
        member: member,
        newIds: selected,
        classes: classes,
      );
      _snack('ok'.tr());
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    }
  }

  Future<void> _toggleActive(UserModel member) async {
    try {
      await _team.setActive(member.uid, !member.isActive);
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    }
  }

  Future<void> _sendReset(UserModel member) async {
    final email = member.email;
    if (email == null || email.isEmpty) return;
    try {
      await _team.sendPasswordReset(email);
      _snack('reset_sent'.tr());
    } catch (e) {
      _snack(AuthService.mapError(e).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final schoolId = auth.schoolId;
    final institutionName = auth.school?.name ?? '';

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: schoolId == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _addMember(schoolId, institutionName),
              icon: const Icon(Icons.person_add),
              label: Text('team_add'.tr()),
            ),
      body: schoolId == null
          ? const LoadingIndicator()
          : StreamBuilder<List<UserModel>>(
              stream: _team.watchMembers(schoolId),
              builder: (context, snap) {
                if (snap.hasError) {
                  return AppErrorWidget(message: 'err_unknown'.tr());
                }
                if (!snap.hasData) return const LoadingIndicator();
                final members = snap.data!;
                if (members.isEmpty) {
                  return EmptyState(
                    icon: Icons.groups_outlined,
                    title: 'team_no_members'.tr(),
                  );
                }
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                      itemCount: members.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final m = members[i];
                        return Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: m.isActive
                                  ? AppColors.primary
                                  : AppColors.textSecondary,
                              child: Text(
                                m.name.isNotEmpty ? m.name[0].toUpperCase() : '?',
                                style: const TextStyle(color: Colors.white),
                              ),
                            ),
                            title: Text(m.name),
                            subtitle: Text([
                              m.email ?? '',
                              m.role == UserRole.teacher
                                  ? 'role_teacher'.tr()
                                  : 'role_staff'.tr(),
                              if (!m.isActive) 'team_inactive'.tr(),
                            ].where((e) => e.isNotEmpty).join(' · ')),
                            trailing: PopupMenuButton<String>(
                              onSelected: (v) {
                                switch (v) {
                                  case 'classes':
                                    _editClasses(schoolId, m);
                                    break;
                                  case 'reset':
                                    _sendReset(m);
                                    break;
                                  case 'toggle':
                                    _toggleActive(m);
                                    break;
                                }
                              },
                              itemBuilder: (_) => [
                                if (m.role == UserRole.teacher)
                                  PopupMenuItem(
                                    value: 'classes',
                                    child: Text('team_edit_classes'.tr()),
                                  ),
                                PopupMenuItem(
                                  value: 'reset',
                                  child: Text('team_send_reset'.tr()),
                                ),
                                PopupMenuItem(
                                  value: 'toggle',
                                  child: Text(m.isActive
                                      ? 'team_deactivate'.tr()
                                      : 'team_activate'.tr()),
                                ),
                              ],
                            ),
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
// Add member dialog
// ---------------------------------------------------------------------------
class _NewMemberData {
  final TeamCredentials? credentials;
  final String role;
  final List<String> assignedClassIds;

  const _NewMemberData({
    required this.credentials,
    required this.role,
    required this.assignedClassIds,
  });
}

class _AddMemberDialog extends StatefulWidget {
  final List<ClassModel> classes;
  final String schoolId;
  final AuthService authService;

  const _AddMemberDialog({
    required this.classes,
    required this.schoolId,
    required this.authService,
  });

  @override
  State<_AddMemberDialog> createState() => _AddMemberDialogState();
}

class _AddMemberDialogState extends State<_AddMemberDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();

  String _role = UserRole.teacher;
  final Set<String> _classIds = {};
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final credentials = await widget.authService.createTeamMember(
        schoolId: widget.schoolId,
        name: _name.text,
        email: _email.text,
        role: _role,
        phone: _phone.text.trim().isEmpty ? null : _phone.text,
        // Class ids are applied by TeamScreen via setAssignedClasses so the
        // class documents' teacherId stays in sync.
      );
      if (!mounted) return;
      Navigator.pop(
        context,
        _NewMemberData(
          credentials: credentials,
          role: _role,
          assignedClassIds: _classIds.toList(),
        ),
      );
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
      title: Text('team_add'.tr()),
      content: SizedBox(
        width: 420,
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
                  decoration: InputDecoration(labelText: 'name'.tr()),
                  validator: Validators.requiredField,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  textDirection: ui.TextDirection.ltr,
                  decoration: InputDecoration(labelText: 'email'.tr()),
                  validator: Validators.email,
                ),
                const SizedBox(height: 10),
                PhoneField(
                  controller: _phone,
                  label: 'team_phone_optional'.tr(),
                  required: false,
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: _role,
                  decoration: InputDecoration(labelText: 'team_role'.tr()),
                  items: [
                    DropdownMenuItem(
                        value: UserRole.teacher, child: Text('role_teacher'.tr())),
                    DropdownMenuItem(
                        value: UserRole.staff, child: Text('role_staff'.tr())),
                  ],
                  onChanged: (v) => setState(() => _role = v ?? _role),
                ),
                if (_role == UserRole.teacher) ...[
                  const SizedBox(height: 14),
                  Text('team_classes'.tr(),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  if (widget.classes.isEmpty)
                    Text('team_no_classes'.tr(),
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.textSecondary))
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: widget.classes
                          .map((c) => FilterChip(
                                label: Text(c.name),
                                selected: _classIds.contains(c.id),
                                onSelected: (sel) => setState(() {
                                  sel ? _classIds.add(c.id) : _classIds.remove(c.id);
                                }),
                              ))
                          .toList(),
                    ),
                ],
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
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text('cancel'.tr()),
        ),
        ElevatedButton(
          onPressed: _busy ? null : _create,
          child: _busy
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : Text('save'.tr()),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Class picker dialog
// ---------------------------------------------------------------------------
class _ClassPickerDialog extends StatefulWidget {
  final List<ClassModel> classes;
  final Set<String> initial;

  const _ClassPickerDialog({required this.classes, required this.initial});

  @override
  State<_ClassPickerDialog> createState() => _ClassPickerDialogState();
}

class _ClassPickerDialogState extends State<_ClassPickerDialog> {
  late final Set<String> _selected = {...widget.initial};

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('team_classes'.tr()),
      content: SizedBox(
        width: 360,
        child: ListView(
          shrinkWrap: true,
          children: widget.classes
              .map((c) => CheckboxListTile(
                    value: _selected.contains(c.id),
                    title: Text(c.name),
                    onChanged: (v) => setState(() {
                      v == true ? _selected.add(c.id) : _selected.remove(c.id);
                    }),
                  ))
              .toList(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('cancel'.tr()),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, _selected),
          child: Text('save'.tr()),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Credentials shown ONCE (password is not stored anywhere)
// ---------------------------------------------------------------------------
class _CredentialsDialog extends StatelessWidget {
  final TeamCredentials credentials;
  final String institutionName;

  const _CredentialsDialog({
    required this.credentials,
    required this.institutionName,
  });

  String get _message => 'team_login_message'.tr(namedArgs: {
        'name': credentials.name,
        'institution': institutionName,
        'email': credentials.email,
        'password': credentials.password,
      });

  Future<void> _copy(BuildContext context, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('copied'.tr())));
    }
  }

  Future<void> _whatsApp() async {
    final phone = credentials.phone;
    final text = Uri.encodeComponent(_message);
    final base = (phone != null && phone.isNotEmpty)
        ? 'https://wa.me/${PhoneUtils.waDigits(phone)}'
        : 'https://wa.me/';
    await launchUrl(Uri.parse('$base?text=$text'),
        mode: LaunchMode.externalApplication);
  }

  Widget _row(BuildContext context, String label, String value) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary)),
              SelectableText(value,
                  textDirection: ui.TextDirection.ltr,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
        IconButton(
          tooltip: 'copy'.tr(),
          icon: const Icon(Icons.copy),
          onPressed: () => _copy(context, value),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('team_created_title'.tr()),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('team_created_note'.tr(),
                style: const TextStyle(color: AppColors.warning)),
            const SizedBox(height: 12),
            _row(context, 'email'.tr(), credentials.email),
            _row(context, 'password'.tr(), credentials.password),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () => _copy(context, _message),
          icon: const Icon(Icons.copy_all),
          label: Text('copy_all'.tr()),
        ),
        TextButton.icon(
          onPressed: _whatsApp,
          icon: const Icon(Icons.chat),
          label: Text('team_whatsapp'.tr()),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context),
          child: Text('close'.tr()),
        ),
      ],
    );
  }
}
