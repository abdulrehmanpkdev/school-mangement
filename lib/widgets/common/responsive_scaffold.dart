import 'package:flutter/material.dart';
import '../../app/theme.dart';

class NavItem {
  final IconData icon;
  final IconData? selectedIcon;
  final String label;
  const NavItem({required this.icon, this.selectedIcon, required this.label});
}

/// Renders a desktop side-nav rail on wide windows (>= kDesktopBreakpoint,
/// e.g. the Windows desktop build) and a mobile bottom nav bar on narrow
/// screens (Android phones). Used for both the owner/teacher shell and the
/// separate parent shell (Module 10 builds its own instance with different
/// items — never mixed with the owner/teacher nav).
class ResponsiveScaffold extends StatelessWidget {
  final String title;
  final List<NavItem> items;
  final int currentIndex;
  final ValueChanged<int> onDestinationSelected;
  final Widget body;
  final List<Widget>? actions;
  final Widget? floatingActionButton;

  const ResponsiveScaffold({
    super.key,
    required this.title,
    required this.items,
    required this.currentIndex,
    required this.onDestinationSelected,
    required this.body,
    this.actions,
    this.floatingActionButton,
  });

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= kDesktopBreakpoint;

    if (isDesktop) {
      return Scaffold(
        body: Row(
          children: [
            SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: MediaQuery.sizeOf(context).height,
                ),
                child: IntrinsicHeight(
                  child: NavigationRail(
                    backgroundColor: AppColors.surface,
                    selectedIndex: currentIndex,
                    onDestinationSelected: onDestinationSelected,
                    labelType: NavigationRailLabelType.all,
                    leading: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Column(
                        children: [
                          const Icon(Icons.school, color: AppColors.primary, size: 32),
                          const SizedBox(height: 8),
                          Text(title,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                              textAlign: TextAlign.center),
                        ],
                      ),
                    ),
                    destinations: items
                        .map((e) => NavigationRailDestination(
                              icon: Icon(e.icon),
                              selectedIcon: Icon(e.selectedIcon ?? e.icon),
                              label: Text(e.label),
                            ))
                        .toList(),
                  ),
                ),
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: Column(
                children: [
                  Container(
                    height: 56,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    alignment: Alignment.centerLeft,
                    decoration: const BoxDecoration(
                      color: AppColors.surface,
                      border: Border(bottom: BorderSide(color: AppColors.divider)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(items[currentIndex].label,
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                        ),
                        if (actions != null) ...actions!,
                      ],
                    ),
                  ),
                  Expanded(child: body),
                ],
              ),
            ),
          ],
        ),
        floatingActionButton: floatingActionButton,
      );
    }

    // Mobile layout (Android)
    return Scaffold(
      appBar: AppBar(
        title: Text(items[currentIndex].label),
        actions: actions,
      ),
      body: body,
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: NavigationBar(
        selectedIndex: currentIndex,
        onDestinationSelected: onDestinationSelected,
        destinations: items
            .map((e) => NavigationDestination(
                  icon: Icon(e.icon),
                  selectedIcon: Icon(e.selectedIcon ?? e.icon),
                  label: e.label,
                ))
            .toList(),
      ),
    );
  }
}
