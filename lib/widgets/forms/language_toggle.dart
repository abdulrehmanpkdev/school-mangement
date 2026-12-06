import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Switches between English and Urdu (Urdu is right-to-left automatically).
class LanguageToggle extends StatelessWidget {
  const LanguageToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.locale.languageCode == 'en';
    return TextButton.icon(
      style: TextButton.styleFrom(foregroundColor: Colors.white),
      onPressed: () => context.setLocale(Locale(isEnglish ? 'ur' : 'en')),
      icon: const Icon(Icons.translate, size: 18),
      label: Text(isEnglish ? 'اردو' : 'English'),
    );
  }
}
