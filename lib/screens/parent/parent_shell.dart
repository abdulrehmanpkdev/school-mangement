import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/common/responsive_scaffold.dart';

class ParentShell extends StatelessWidget {
  final String location;
  final Widget child;

  const ParentShell({super.key, required this.location, required this.child});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    final destinations = <_Destination>[
      _Destination('/parent/dashboard', Icons.dashboard_outlined, Icons.dashboard, 'nav_dashboard'.tr()),
      _Destination('/parent/attendance', Icons.how_to_reg_outlined, Icons.how_to_reg, 'nav_attendance'.tr()),
      _Destination('/parent/fees', Icons.payments_outlined, Icons.payments, 'nav_fees'.tr()),
      _Destination('/parent/results', Icons.assignment_outlined, Icons.assignment, 'nav_results'.tr()),
      _Destination('/parent/settings', Icons.settings_outlined, Icons.settings, 'nav_settings'.tr()),
    ];

    var selected = destinations.indexWhere((d) => location.startsWith(d.path));
    if (selected < 0) selected = 0;

    final isEnglish = context.locale.languageCode == 'en';

    return ResponsiveScaffold(
      title: auth.school?.name ?? 'app_name'.tr(),
      items: destinations
          .map((d) => NavItem(icon: d.icon, selectedIcon: d.selectedIcon, label: d.label))
          .toList(),
      currentIndex: selected,
      onDestinationSelected: (i) => context.go(destinations[i].path),
      actions: [
        IconButton(
          tooltip: 'language'.tr(),
          icon: const Icon(Icons.translate),
          onPressed: () => context.setLocale(Locale(isEnglish ? 'ur' : 'en')),
        ),
        IconButton(
          tooltip: 'sign_out'.tr(),
          icon: const Icon(Icons.logout),
          onPressed: auth.signOut,
        ),
      ],
      body: child,
    );
  }
}

class _Destination {
  final String path;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  const _Destination(this.path, this.icon, this.selectedIcon, this.label);
}
