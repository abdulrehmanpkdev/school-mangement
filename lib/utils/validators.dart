import 'package:easy_localization/easy_localization.dart';

class Validators {
  Validators._();

  static final RegExp _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  static String? requiredField(String? v) =>
      (v == null || v.trim().isEmpty) ? 'required_field'.tr() : null;

  static String? email(String? v) {
    if (v == null || v.trim().isEmpty) return 'required_field'.tr();
    return _email.hasMatch(v.trim()) ? null : 'err_invalid_email'.tr();
  }

  static String? password(String? v) {
    if (v == null || v.isEmpty) return 'required_field'.tr();
    return v.length < 6 ? 'err_password_short'.tr() : null;
  }
}
