import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/support_config.dart';
import '../../app/theme.dart';
import '../../providers/auth_provider.dart';
import '../../utils/phone_utils.dart';
import '../../widgets/forms/auth_scaffold.dart';

/// Full-screen lock for an expired subscription (all roles).
/// NOTE: this is a client-side check (acceptable for v1). The developer sets
/// subscriptionStatus in the Firebase console; Firestore rules do not
/// enforce it.
class SubscriptionExpiredScreen extends StatelessWidget {
  const SubscriptionExpiredScreen({super.key});

  Future<void> _contactSupport() async {
    final digits = PhoneUtils.waDigits(kSupportWhatsAppNumber);
    final uri = Uri.parse('https://wa.me/$digits');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthProvider>();
    return AuthScaffold(
      title: 'expired_title'.tr(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.lock_clock, size: 64, color: AppColors.warning),
          const SizedBox(height: 16),
          Text('expired_title'.tr(),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text('expired_body'.tr(), textAlign: TextAlign.center),
          const SizedBox(height: 20),
          if (kSupportWhatsAppNumber.isNotEmpty)
            ElevatedButton.icon(
              onPressed: _contactSupport,
              icon: const Icon(Icons.chat),
              label: Text('expired_contact'.tr()),
            ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: auth.signOut,
            child: Text('sign_out'.tr()),
          ),
        ],
      ),
    );
  }
}
