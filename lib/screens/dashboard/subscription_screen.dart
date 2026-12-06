import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/server_config.dart';
import '../../app/theme.dart';
import '../../providers/auth_provider.dart';
import '../../utils/format_utils.dart';

class SubscriptionScreen extends StatelessWidget {
  const SubscriptionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final school = auth.school;

    if (school == null) {
      return Scaffold(
        appBar: AppBar(title: Text('subscription_title'.tr())),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final isExpired = school.isExpired;
    final statusColor = isExpired ? AppColors.error : AppColors.success;
    final statusText = school.subscriptionStatus.tr();

    return Scaffold(
      appBar: AppBar(
        title: Text('subscription_title'.tr()),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        isExpired ? Icons.cancel : Icons.check_circle,
                        color: statusColor,
                        size: 32,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'subscription_status'.tr(),
                              style: const TextStyle(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            Text(
                              statusText.toUpperCase(),
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: statusColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.calendar_today),
              title: Text('active_until'.tr()),
              subtitle: Text(
                school.activeUntil != null
                    ? FormatUtils.date(school.activeUntil!)
                    : 'N/A',
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (isExpired) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'expired_message'.tr(),
                      style: const TextStyle(color: AppColors.error),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: () => _launchSupport(context),
                      icon: const Icon(Icons.chat),
                      label: Text('contact_support'.tr()),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _launchSupport(BuildContext context) async {
    final url = Uri.parse(kSupportWhatsapp);
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } else {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('err_whatsapp'.tr())),
        );
      }
    }
  }
}
