import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/parent_sync_coordinator.dart';
import '../../services/push_queue_service.dart';
import '../../widgets/common/responsive_scaffold.dart';

/// Navigation shell for owner / teacher / staff: side rail on wide windows
/// (Windows), bottom bar on phones (extra tabs go under "More"). Parents
/// never see this shell (they have their own in Module 10).
///
/// For owner and teacher it also keeps two background jobs running:
///  - pending parent logins syncing (Module 4A)
///  - retrying absent-alert pushes that were queued while offline (Module 5)
class HomeShell extends StatefulWidget {
  final String location;
  final Widget child;

  const HomeShell({super.key, required this.location, required this.child});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const int _maxBottomItems = 5;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.read<AuthProvider>();
    final schoolId = auth.schoolId;
    final uid = auth.firebaseUser?.uid;
    if (schoolId != null && uid != null && (auth.isOwner || auth.isTeacher)) {
      ParentSyncCoordinator.instance.start(schoolId: schoolId, uid: uid);
      PushQueueService.instance.start(
        schoolId: schoolId,
        isOwner: auth.isOwner,
        assignedClassIds: auth.assignedClassIds,
      );
    } else {
      ParentSyncCoordinator.instance.stop();
      PushQueueService.instance.stop();
    }
  }

  @override
  void dispose() {
    ParentSyncCoordinator.instance.stop();
    PushQueueService.instance.stop();
    super.dispose();
  }

  void _openMore(List<_Destination> rest) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final d in rest)
              ListTile(
                leading: Icon(d.icon, color: AppColors.primary),
                title: Text(d.label),
                onTap: () {
                  Navigator.pop(ctx);
                  context.go(d.path);
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    final destinations = <_Destination>[
      _Destination('/dashboard', Icons.dashboard_outlined, Icons.dashboard, 'nav_dashboard'.tr()),
      _Destination('/students', Icons.groups_outlined, Icons.groups, 'nav_students'.tr()),
      _Destination('/fees', Icons.payments_outlined, Icons.payments, 'nav_fees'.tr()),
      _Destination('/attendance', Icons.how_to_reg_outlined, Icons.how_to_reg, 'nav_attendance'.tr()),
      _Destination('/exams', Icons.assignment_outlined, Icons.assignment, 'nav_exams'.tr()),
      _Destination('/classes', Icons.class_outlined, Icons.class_, 'nav_classes'.tr()),
      if (auth.isOwner || auth.isTeacher)
        _Destination('/parent-logins', Icons.key_outlined, Icons.key, 'nav_parent_logins'.tr()),
      if (auth.isOwner) ...[
        _Destination('/announcements', Icons.campaign_outlined, Icons.campaign, 'nav_announcements'.tr()),
        _Destination('/notification-log', Icons.history_outlined, Icons.history, 'nav_notification_log'.tr()),
        _Destination('/team', Icons.badge_outlined, Icons.badge, 'nav_team'.tr()),
      ],
    ];

    var selected = destinations.indexWhere((d) => widget.location.startsWith(d.path));
    if (selected < 0) selected = 0;

    final isWide = MediaQuery.of(context).size.width >= kDesktopBreakpoint;
    final useMore = !isWide && destinations.length > _maxBottomItems;

    late final List<NavItem> items;
    late final int currentIndex;
    late final ValueChanged<int> onSelected;

    if (!useMore) {
      items = destinations
          .map((d) => NavItem(icon: d.icon, selectedIcon: d.selectedIcon, label: d.label))
          .toList();
      currentIndex = selected;
      onSelected = (i) => context.go(destinations[i].path);
    } else {
      // Phones: first 4 tabs + "More" for the rest.
      final primary = destinations.take(_maxBottomItems - 1).toList();
      final rest = destinations.skip(_maxBottomItems - 1).toList();
      items = [
        ...primary
            .map((d) => NavItem(icon: d.icon, selectedIcon: d.selectedIcon, label: d.label)),
        NavItem(
            icon: Icons.more_horiz, selectedIcon: Icons.more_horiz, label: 'nav_more'.tr()),
      ];
      currentIndex = selected < primary.length ? selected : primary.length;
      onSelected = (i) {
        if (i < primary.length) {
          context.go(primary[i].path);
        } else {
          _openMore(rest);
        }
      };
    }

    final isEnglish = context.locale.languageCode == 'en';

    return ResponsiveScaffold(
      title: auth.school?.name ?? 'app_name'.tr(),
      items: items,
      currentIndex: currentIndex,
      onDestinationSelected: onSelected,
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
      body: widget.child,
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
