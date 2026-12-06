import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../models/parent_credential_model.dart';
import '../../models/student_list_item.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/parent_credential_service.dart';
import '../../services/parent_sync_coordinator.dart';
import '../../services/student_service.dart';
import '../../services/whatsapp_service.dart';
import '../../utils/phone_utils.dart';

// ---------------------------------------------------------------------------
// Small pieces
// ---------------------------------------------------------------------------
class ParentStatusChip extends StatelessWidget {
  final String status;
  const ParentStatusChip({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    late final Color color;
    late final String label;
    switch (status) {
      case ParentCredentialStatus.active:
        color = AppColors.success;
        label = 'pl_status_active'.tr();
        break;
      case ParentCredentialStatus.error:
        color = AppColors.error;
        label = 'pl_status_error'.tr();
        break;
      default:
        color = AppColors.warning;
        label = 'pl_status_pending'.tr();
    }
    return Chip(
      visualDensity: VisualDensity.compact,
      side: BorderSide.none,
      backgroundColor: color.withValues(alpha: 0.15),
      label: Text(label,
          style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w700)),
    );
  }
}

/// "Label  value  [copy]" row.
class CopyValueRow extends StatelessWidget {
  final String label;
  final String value;
  const CopyValueRow({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 86,
          child: Text(label,
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
        IconButton(
          tooltip: 'copy'.tr(),
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.copy, size: 18),
          onPressed: () => ParentLoginActions.copyText(context, value),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Actions shared by the student card and the class list
// ---------------------------------------------------------------------------
class ParentLoginActions {
  ParentLoginActions._();

  static final ParentCredentialService _service = ParentCredentialService();

  static void snack(BuildContext context, String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  static Future<void> copyText(BuildContext context, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    snack(context, 'copied'.tr());
  }

  static Future<void> copyMessage(
      BuildContext context, ParentCredentialModel c, String institution) async {
    final message = ParentCredentialService.buildShareMessage(
        credential: c, institution: institution);
    await copyText(context, message);
  }

  /// Opens WhatsApp with the login message (to the father when his number is
  /// known, otherwise WhatsApp's contact picker).
  static Future<void> sendWhatsApp(
    BuildContext context,
    ParentCredentialModel c,
    String institution, {
    String? phone,
  }) async {
    final message = ParentCredentialService.buildShareMessage(
        credential: c, institution: institution);
    try {
      if (phone != null && PhoneUtils.normalizeMobile(phone) != null) {
        await const WhatsAppService().openWhatsApp(phone, message);
      } else {
        final ok = await launchUrl(
          Uri.parse('https://wa.me/?text=${Uri.encodeComponent(message)}'),
          mode: LaunchMode.externalApplication,
        );
        if (!ok) throw const AppAuthException('err_whatsapp');
      }
    } catch (e) {
      snack(context, AuthService.mapError(e).message);
    }
  }

  static void showSyncResult(BuildContext context, ParentSyncResult? r) {
    if (r == null) return;
    if (r.offline) return snack(context, 'pl_sync_offline'.tr());
    if (r.unsupported) return snack(context, 'err_parent_windows'.tr());
    if (r.isEmpty) return snack(context, 'pl_sync_none'.tr());
    if (r.failed > 0) {
      return snack(
          context,
          'pl_sync_partial'
              .tr(namedArgs: {'ok': '${r.activated}', 'failed': '${r.failed}'}));
    }
    snack(context, 'pl_synced'.tr(namedArgs: {'count': '${r.activated}'}));
  }

  static Future<void> syncNow(BuildContext context) async {
    final result = await ParentSyncCoordinator.instance.syncNow();
    if (context.mounted) showSyncResult(context, result);
  }

  static Future<void> editCredentials(
      BuildContext context, ParentCredentialModel c, String updatedBy) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _EditDialog(credential: c, updatedBy: updatedBy, service: _service),
    );
    if (saved == true && context.mounted) snack(context, 'pl_changed'.tr());
  }

  static Future<void> newPassword(
      BuildContext context, ParentCredentialModel c, String updatedBy) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text('pl_new_password_confirm'.tr()),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr())),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text('pl_confirm'.tr())),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.regeneratePassword(
        schoolId: context.read<AuthProvider>().schoolId ?? '',
        studentId: c.studentId,
        updatedBy: updatedBy,
      );
      if (context.mounted) snack(context, 'pl_changed'.tr());
    } catch (e) {
      if (context.mounted) snack(context, AuthService.mapError(e).message);
    }
  }

  static Future<void> linkSibling(
      BuildContext context, ParentCredentialModel c, String updatedBy) async {
    final schoolId = context.read<AuthProvider>().schoolId;
    if (schoolId == null) return;
    final sibling = await showDialog<StudentListItem>(
      context: context,
      builder: (_) => _SiblingPicker(schoolId: schoolId, selfId: c.studentId),
    );
    if (sibling == null) return;
    try {
      await _service.linkSibling(
        schoolId: schoolId,
        studentId: c.studentId,
        siblingStudentId: sibling.id,
        updatedBy: updatedBy,
      );
      if (context.mounted) snack(context, 'pl_linked'.tr());
      ParentSyncCoordinator.instance.syncNow();
    } catch (e) {
      if (context.mounted) snack(context, AuthService.mapError(e).message);
    }
  }

  static Future<void> retry(BuildContext context, ParentCredentialModel c) async {
    final schoolId = context.read<AuthProvider>().schoolId;
    if (schoolId == null) return;
    try {
      await _service.retry(schoolId, c.studentId);
      if (context.mounted) await syncNow(context);
    } catch (e) {
      if (context.mounted) snack(context, AuthService.mapError(e).message);
    }
  }
}

// ---------------------------------------------------------------------------
// Edit dialog (ID + password)
// ---------------------------------------------------------------------------
class _EditDialog extends StatefulWidget {
  final ParentCredentialModel credential;
  final String updatedBy;
  final ParentCredentialService service;
  const _EditDialog(
      {required this.credential, required this.updatedBy, required this.service});

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _id =
      TextEditingController(text: widget.credential.parentLoginId);
  late final TextEditingController _password =
      TextEditingController(text: widget.credential.password);
  bool _busy = false;
  String? _error;

  bool get _active => widget.credential.status == ParentCredentialStatus.active;

  @override
  void dispose() {
    _id.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    final schoolId = context.read<AuthProvider>().schoolId;
    if (schoolId == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final c = widget.credential;
      // Password first: an ID change signs in with the stored password.
      if (_password.text != c.password) {
        await widget.service.changePassword(
          schoolId: schoolId,
          studentId: c.studentId,
          newPassword: _password.text,
          updatedBy: widget.updatedBy,
        );
      }
      if (_id.text.trim().toUpperCase() != c.parentLoginId.toUpperCase()) {
        await widget.service.changeParentId(
          schoolId: schoolId,
          studentId: c.studentId,
          newParentId: _id.text,
          updatedBy: widget.updatedBy,
        );
      }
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
    final prefix = widget.credential.parentLoginId.substring(0, 3);
    return AlertDialog(
      title: Text('pl_edit_title'.tr()),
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
                  controller: _id,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: 'parent_id'.tr(),
                    helperText: 'pl_id_hint'.tr(namedArgs: {'prefix': prefix}),
                  ),
                  validator: (v) {
                    final value = (v ?? '').trim().toUpperCase();
                    return RegExp('^$prefix[A-Z0-9]{3,12}\$').hasMatch(value)
                        ? null
                        : 'err_parent_id_format'.tr();
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _password,
                  decoration: InputDecoration(labelText: 'password'.tr()),
                  validator: (v) =>
                      (v == null || v.length < 6) ? 'err_password_short'.tr() : null,
                ),
                if (_active) ...[
                  const SizedBox(height: 12),
                  Text('pl_active_note'.tr(),
                      style: const TextStyle(fontSize: 12, color: AppColors.warning)),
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
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: Text('cancel'.tr()),
        ),
        ElevatedButton(
          onPressed: _busy ? null : _save,
          child: _busy
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text('save'.tr()),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Sibling picker
// ---------------------------------------------------------------------------
class _SiblingPicker extends StatefulWidget {
  final String schoolId;
  final String selfId;
  const _SiblingPicker({required this.schoolId, required this.selfId});

  @override
  State<_SiblingPicker> createState() => _SiblingPickerState();
}

class _SiblingPickerState extends State<_SiblingPicker> {
  final _search = TextEditingController();
  final _students = StudentService();
  List<StudentListItem> _results = [];
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final q = _search.text.trim();
    if (q.length < 2) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final found = await _students.searchSummaries(widget.schoolId, q);
      if (!mounted) return;
      setState(() => _results = found
          .where((s) => s.studentId != widget.selfId)
          .map(StudentListItem.fromSummary)
          .toList());
    } catch (e) {
      if (mounted) setState(() => _error = AuthService.mapError(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('pl_pick_sibling'.tr()),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _search,
              textCapitalization: TextCapitalization.words,
              onSubmitted: (_) => _run(),
              decoration: InputDecoration(
                hintText: 'pl_search_sibling'.tr(),
                suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _run),
              ),
            ),
            const SizedBox(height: 8),
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: AppColors.error)),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: _results
                    .map((s) => ListTile(
                          dense: true,
                          title: Text(s.name),
                          subtitle: Text('roll_short'.tr(namedArgs: {'roll': s.rollNumber})),
                          onTap: () => Navigator.pop(context, s),
                        ))
                    .toList(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text('cancel'.tr())),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// The card shown on the student detail screen
// ---------------------------------------------------------------------------
class ParentLoginCard extends StatelessWidget {
  final String schoolId;
  final String studentId;
  final String institution;
  final String? fatherPhone;

  const ParentLoginCard({
    super.key,
    required this.schoolId,
    required this.studentId,
    required this.institution,
    this.fatherPhone,
  });

  @override
  Widget build(BuildContext context) {
    final updatedBy = context.read<AuthProvider>().firebaseUser?.uid ?? '';

    return StreamBuilder<ParentCredentialModel?>(
      stream: ParentCredentialService().watchForStudent(schoolId, studentId),
      builder: (context, snap) {
        if (snap.hasError) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(AuthService.mapError(snap.error!).message),
            ),
          );
        }
        final c = snap.data;
        if (c == null) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text('pl_none'.tr()),
            ),
          );
        }

        return Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.key, color: AppColors.primary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('parent_login_card_title'.tr(),
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    ParentStatusChip(status: c.status),
                    PopupMenuButton<String>(
                      onSelected: (v) {
                        switch (v) {
                          case 'message':
                            ParentLoginActions.copyMessage(context, c, institution);
                            break;
                          case 'whatsapp':
                            ParentLoginActions.sendWhatsApp(context, c, institution,
                                phone: fatherPhone);
                            break;
                          case 'edit':
                            ParentLoginActions.editCredentials(context, c, updatedBy);
                            break;
                          case 'password':
                            ParentLoginActions.newPassword(context, c, updatedBy);
                            break;
                          case 'sibling':
                            ParentLoginActions.linkSibling(context, c, updatedBy);
                            break;
                          case 'sync':
                            ParentLoginActions.syncNow(context);
                            break;
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'message', child: Text('pl_copy_message'.tr())),
                        PopupMenuItem(value: 'whatsapp', child: Text('pl_send_whatsapp'.tr())),
                        PopupMenuItem(value: 'edit', child: Text('pl_edit'.tr())),
                        PopupMenuItem(value: 'password', child: Text('pl_new_password'.tr())),
                        if (c.status != ParentCredentialStatus.active)
                          PopupMenuItem(value: 'sibling', child: Text('pl_link_sibling'.tr())),
                        if (c.status == ParentCredentialStatus.pending)
                          PopupMenuItem(value: 'sync', child: Text('pl_sync_now'.tr())),
                      ],
                    ),
                  ],
                ),
                CopyValueRow(label: 'parent_id'.tr(), value: c.parentLoginId),
                CopyValueRow(label: 'password'.tr(), value: c.password),
                if (c.status == ParentCredentialStatus.error)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, right: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text((c.errorMessage ?? 'err_unknown').tr(),
                              style: const TextStyle(color: AppColors.error, fontSize: 12)),
                        ),
                        TextButton(
                          onPressed: () => ParentLoginActions.retry(context, c),
                          child: Text('retry'.tr()),
                        ),
                      ],
                    ),
                  ),
                if (c.shareWithStudentId != null && c.shareWithStudentId!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('pl_sibling_waiting'.tr(),
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.textSecondary)),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
