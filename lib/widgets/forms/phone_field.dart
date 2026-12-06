import 'dart:ui' as ui;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utils/phone_utils.dart';

/// Pakistani phone input with the format hint (+92 3XX XXXXXXX) required on
/// every phone field. Validates; the caller normalizes with PhoneUtils.
class PhoneField extends StatelessWidget {
  final TextEditingController controller;
  final String? label;
  final bool required;

  /// true = mobile numbers only; false = mobile or landline.
  final bool mobileOnly;

  const PhoneField({
    super.key,
    required this.controller,
    this.label,
    this.required = true,
    this.mobileOnly = true,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.phone,
      textDirection: ui.TextDirection.ltr,
      decoration: InputDecoration(
        labelText: label ?? 'phone'.tr(),
        hintText: PhoneUtils.hint,
        prefixIcon: const Icon(Icons.phone_outlined),
        border: const OutlineInputBorder(),
      ),
      validator: (value) {
        if (value == null || value.trim().isEmpty) {
          return required ? 'required_field'.tr() : null;
        }
        final normalized = mobileOnly
            ? PhoneUtils.normalizeMobile(value)
            : PhoneUtils.normalizeAny(value);
        return normalized == null ? 'err_invalid_phone'.tr() : null;
      },
    );
  }
}
