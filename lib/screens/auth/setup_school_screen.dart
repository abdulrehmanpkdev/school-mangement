import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../models/school_model.dart';
import '../../services/auth_service.dart';
import '../../utils/validators.dart';
import '../../widgets/forms/auth_scaffold.dart';
import '../../widgets/forms/phone_field.dart';

/// Shown once to a new owner. Needs internet (it claims a unique Parent ID
/// prefix on the server). When it succeeds the profile document appears and
/// the router moves the owner to the dashboard by itself.
class SetupSchoolScreen extends StatefulWidget {
  const SetupSchoolScreen({super.key});

  @override
  State<SetupSchoolScreen> createState() => _SetupSchoolScreenState();
}

class _SetupSchoolScreenState extends State<SetupSchoolScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _city = TextEditingController();
  final _phone = TextEditingController();
  late final TextEditingController _ownerName;
  final _auth = AuthService();

  String _type = InstitutionType.school;
  int _yearStart = 4; // April
  String _grading = 'matric';
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ownerName = TextEditingController(
      text: FirebaseAuth.instance.currentUser?.displayName ?? '',
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _city.dispose();
    _phone.dispose();
    _ownerName.dispose();
    super.dispose();
  }

  String _typeLabel(String type) {
    switch (type) {
      case InstitutionType.college:
        return 'type_college'.tr();
      case InstitutionType.academy:
        return 'type_academy'.tr();
      default:
        return 'type_school'.tr();
    }
  }

  Future<void> _submit() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _auth.setupInstitution(
        InstitutionSetupData(
          name: _name.text,
          institutionType: _type,
          address: _address.text,
          city: _city.text,
          phone: _phone.text,
          ownerName: _ownerName.text,
          academicYearStartMonth: _yearStart,
          gradingSystem: _grading,
        ),
      );
      // Success: AuthProvider sees the new profile and the router redirects.
    } catch (e) {
      if (mounted) {
        final err = AuthService.mapError(e);
        setState(() => _error = err.messageKey == 'err_network'
            ? 'err_offline_setup'.tr()
            : err.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'setup_title'.tr(),
      maxWidth: 560,
      actions: [
        IconButton(
          tooltip: 'sign_out'.tr(),
          icon: const Icon(Icons.logout),
          onPressed: _busy ? null : () => _auth.signOut(),
        ),
      ],
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('setup_intro'.tr(),
                style: const TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'inst_name'.tr(),
                prefixIcon: const Icon(Icons.apartment),
                border: const OutlineInputBorder(),
              ),
              validator: Validators.requiredField,
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              value: _type,
              decoration: InputDecoration(
                labelText: 'inst_type'.tr(),
                border: const OutlineInputBorder(),
              ),
              items: InstitutionType.all
                  .map((t) =>
                      DropdownMenuItem(value: t, child: Text(_typeLabel(t))))
                  .toList(),
              onChanged: (v) => setState(() => _type = v ?? _type),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _address,
              decoration: InputDecoration(
                labelText: 'address'.tr(),
                prefixIcon: const Icon(Icons.location_on_outlined),
                border: const OutlineInputBorder(),
              ),
              validator: Validators.requiredField,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _city,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'city'.tr(),
                prefixIcon: const Icon(Icons.location_city),
                border: const OutlineInputBorder(),
              ),
              validator: Validators.requiredField,
            ),
            const SizedBox(height: 14),
            PhoneField(controller: _phone, mobileOnly: false),
            const SizedBox(height: 14),
            TextFormField(
              controller: _ownerName,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'owner_name'.tr(),
                prefixIcon: const Icon(Icons.person_outline),
                border: const OutlineInputBorder(),
              ),
              validator: Validators.requiredField,
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<int>(
              value: _yearStart,
              decoration: InputDecoration(
                labelText: 'year_start'.tr(),
                border: const OutlineInputBorder(),
              ),
              items: [
                DropdownMenuItem(value: 1, child: Text('month_jan'.tr())),
                DropdownMenuItem(value: 4, child: Text('month_apr'.tr())),
              ],
              onChanged: (v) => setState(() => _yearStart = v ?? _yearStart),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              value: _grading,
              decoration: InputDecoration(
                labelText: 'grading_system'.tr(),
                border: const OutlineInputBorder(),
              ),
              items: [
                DropdownMenuItem(
                    value: 'matric', child: Text('grading_matric'.tr())),
                DropdownMenuItem(
                    value: 'olevel', child: Text('grading_olevel'.tr())),
                DropdownMenuItem(
                    value: 'custom', child: Text('grading_custom'.tr())),
              ],
              onChanged: (v) => setState(() => _grading = v ?? _grading),
            ),
            if (_grading == 'custom') ...[
              const SizedBox(height: 6),
              Text('grading_custom_note'.tr(),
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary)),
            ],
            const SizedBox(height: 20),
            if (_error != null) ...[
              Text(_error!,
                  style: const TextStyle(color: AppColors.error),
                  textAlign: TextAlign.center),
              const SizedBox(height: 8),
            ],
            ElevatedButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : Text('setup_button'.tr()),
            ),
          ],
        ),
      ),
    );
  }
}
