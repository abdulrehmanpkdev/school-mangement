import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/forms/auth_scaffold.dart';

/// Shown when the user's /users document has isActive == false.
class AccountDisabledScreen extends StatelessWidget {
  const AccountDisabledScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthProvider>();
    return AuthScaffold(
      title: 'disabled_title'.tr(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.block, size: 64, color: AppColors.error),
          const SizedBox(height: 16),
          Text('disabled_title'.tr(),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text('disabled_body'.tr(), textAlign: TextAlign.center),
          const SizedBox(height: 20),
          OutlinedButton(
            onPressed: auth.signOut,
            child: Text('sign_out'.tr()),
          ),
        ],
      ),
    );
  }
}
