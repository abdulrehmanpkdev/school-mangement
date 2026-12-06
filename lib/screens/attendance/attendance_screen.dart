import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../providers/auth_provider.dart';
import 'attendance_mark_tab.dart';
import 'attendance_overview_tab.dart';

/// Attendance: "Mark" (owner / teacher) and "Overview" (everyone who can
/// see attendance). Staff are view-only, so they only get the overview.
class AttendanceScreen extends StatelessWidget {
  const AttendanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final canMark = auth.isOwner || auth.isTeacher;

    if (!canMark) {
      return const Scaffold(
        backgroundColor: Colors.transparent,
        body: AttendanceOverviewTab(),
      );
    }

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Column(
          children: [
            TabBar(
              labelColor: AppColors.primary,
              tabs: [
                Tab(text: 'att_tab_mark'.tr()),
                Tab(text: 'att_tab_overview'.tr()),
              ],
            ),
            const Expanded(
              child: TabBarView(
                children: [
                  AttendanceMarkTab(),
                  AttendanceOverviewTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
