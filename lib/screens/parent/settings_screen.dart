import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/parent_service.dart';

class ParentSettingsScreen extends StatelessWidget {
  const ParentSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final isEnglish = context.locale.languageCode == 'en';
    final pushEnabled = auth.profile?.pushEnabled ?? true;

    return Scaffold(
      appBar: AppBar(
        title: Text('nav_settings'.tr()),
      ),
      body: ListView(
        children: [
          SwitchListTile(
            title: Text('notifications'.tr()),
            subtitle: Text('notifications_hint'.tr()),
            value: pushEnabled,
            onChanged: (val) {
              ParentService.instance.updateNotificationPreference(auth.firebaseUser!.uid, val);
            },
          ),
          const Divider(),
          ListTile(
            title: Text('language'.tr()),
            subtitle: Text(isEnglish ? 'English' : 'Urdu'),
            trailing: const Icon(Icons.translate),
            onTap: () => context.setLocale(Locale(isEnglish ? 'ur' : 'en')),
          ),
          const Divider(),
          ListTile(
            title: Text('sign_out'.tr()),
            trailing: const Icon(Icons.logout, color: AppColors.error),
            onTap: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text('sign_out'.tr()),
                  content: Text('sign_out_confirm'.tr()),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr())),
                    TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('sign_out'.tr())),
                  ],
                ),
              );
              if (confirm == true) auth.signOut();
            },
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'password_note'.tr(),
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
                ),
                const SizedBox(height: 24),
                Center(
                  child: Text(
                    'App Version: 1.0.0',
                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
