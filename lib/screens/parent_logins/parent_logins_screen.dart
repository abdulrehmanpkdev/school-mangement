import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../models/class_model.dart';
import '../../models/parent_credential_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/class_service.dart';
import '../../services/parent_credential_service.dart';
import '../../services/parent_sync_coordinator.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/error_widget.dart';
import '../../widgets/common/loading_indicator.dart';
import '../../widgets/students/parent_login_widgets.dart';

/// Parent logins of ONE class at a time: Parent ID and password with a Copy
/// button beside each, status chips and a "Sync parent logins" button.
/// Owner and teacher only.
class ParentLoginsScreen extends StatefulWidget {
  const ParentLoginsScreen({super.key});

  @override
  State<ParentLoginsScreen> createState() => _ParentLoginsScreenState();
}

class _ParentLoginsScreenState extends State<ParentLoginsScreen> {
  final _classes = ClassService();
  final _service = ParentCredentialService();
  final _searchCtrl = TextEditingController();

  Stream<List<ClassModel>>? _classStream;
  String? _selected;
  Stream<List<ParentCredentialModel>>? _credStream;
  String? _credStreamFor;
  String _filter = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String? _resolve(List<ClassModel> classes, AuthProvider auth) {
    final chosen = _selected;
    if (chosen != null && classes.any((c) => c.id == chosen)) return chosen;
    if (classes.isEmpty) return null;
    if (auth.isTeacher) {
      for (final c in classes) {
        if (auth.assignedClassIds.contains(c.id)) return c.id;
      }
    }
    return classes.first.id;
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final schoolId = auth.schoolId;
    if (schoolId == null) return LoadingIndicator(message: 'loading'.tr());
    _classStream ??= _classes.watchClasses(schoolId);
    final institution = auth.school?.name ?? '';
    final updatedBy = auth.firebaseUser?.uid ?? '';

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: StreamBuilder<List<ClassModel>>(
        stream: _classStream,
        builder: (context, snap) {
          if (snap.hasError) {
            return AppErrorWidget(message: AuthService.mapError(snap.error!).message);
          }
          if (!snap.hasData) return LoadingIndicator(message: 'loading'.tr());
          final classes = snap.data!;
          final selected = _resolve(classes, auth);
          if (selected == null) {
            return EmptyState(icon: Icons.class_outlined, title: 'classes_empty'.tr());
          }
          if (_credStreamFor != selected) {
            _credStreamFor = selected;
            _credStream = _service.watchForClass(schoolId, selected);
          }

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (v) => setState(() => _filter = v.trim().toLowerCase()),
                        decoration: InputDecoration(
                          hintText: 'pl_search'.tr(),
                          prefixIcon: const Icon(Icons.search),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ValueListenableBuilder<bool>(
                      valueListenable: ParentSyncCoordinator.instance.syncing,
                      builder: (context, syncing, _) => FilledButton.tonalIcon(
                        onPressed: syncing ? null : () => ParentLoginActions.syncNow(context),
                        icon: syncing
                            ? const SizedBox(
                                height: 16,
                                width: 16,
                                child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.sync),
                        label: Text('pl_sync_button'.tr()),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final c in classes)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: ChoiceChip(
                          label: Text(c.name),
                          selected: selected == c.id,
                          onSelected: (_) => setState(() => _selected = c.id),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: StreamBuilder<List<ParentCredentialModel>>(
                  stream: _credStream,
                  builder: (context, credSnap) {
                    if (credSnap.hasError) {
                      return AppErrorWidget(
                          message: AuthService.mapError(credSnap.error!).message);
                    }
                    if (!credSnap.hasData) {
                      return LoadingIndicator(message: 'loading'.tr());
                    }
                    final all = credSnap.data!;
                    final list = _filter.isEmpty
                        ? all
                        : all
                            .where((c) =>
                                c.studentName.toLowerCase().contains(_filter) ||
                                c.parentLoginId.toLowerCase().contains(_filter))
                            .toList();
                    if (list.isEmpty) {
                      return EmptyState(
                          icon: Icons.key_off_outlined, title: 'pl_none'.tr());
                    }
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 760),
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                          itemCount: list.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 6),
                          itemBuilder: (context, i) => _LoginTile(
                            credential: list[i],
                            institution: institution,
                            updatedBy: updatedBy,
                          ),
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

class _LoginTile extends StatelessWidget {
  final ParentCredentialModel credential;
  final String institution;
  final String updatedBy;
  const _LoginTile({
    required this.credential,
    required this.institution,
    required this.updatedBy,
  });

  @override
  Widget build(BuildContext context) {
    final c = credential;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${c.studentName}  ·  ${'roll_short'.tr(namedArgs: {'roll': c.rollNumber})}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ParentStatusChip(status: c.status),
                PopupMenuButton<String>(
                  onSelected: (v) {
                    switch (v) {
                      case 'message':
                        ParentLoginActions.copyMessage(context, c, institution);
                        break;
                      case 'whatsapp':
                        ParentLoginActions.sendWhatsApp(context, c, institution);
                        break;
                      case 'edit':
                        ParentLoginActions.editCredentials(context, c, updatedBy);
                        break;
                      case 'password':
                        ParentLoginActions.newPassword(context, c, updatedBy);
                        break;
                      case 'retry':
                        ParentLoginActions.retry(context, c);
                        break;
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'message', child: Text('pl_copy_message'.tr())),
                    PopupMenuItem(value: 'whatsapp', child: Text('pl_send_whatsapp'.tr())),
                    PopupMenuItem(value: 'edit', child: Text('pl_edit'.tr())),
                    PopupMenuItem(value: 'password', child: Text('pl_new_password'.tr())),
                    if (c.status == ParentCredentialStatus.error)
                      PopupMenuItem(value: 'retry', child: Text('retry'.tr())),
                  ],
                ),
              ],
            ),
            CopyValueRow(label: 'parent_id'.tr(), value: c.parentLoginId),
            CopyValueRow(label: 'password'.tr(), value: c.password),
            if (c.status == ParentCredentialStatus.error)
              Text((c.errorMessage ?? 'err_unknown').tr(),
                  style: const TextStyle(color: AppColors.error, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
