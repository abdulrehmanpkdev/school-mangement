import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../widgets/common/loading_indicator.dart';
import 'owner_dashboard_screen.dart';
import 'teacher_dashboard_screen.dart';

/// Role-aware dashboard dispatcher:
///  - Owners get the full Owner Dashboard (counters, fees, attendance, recent payments, reports).
///  - Teachers & staff get the lighter Teacher Dashboard (their assigned classes, attendance status, quick actions).
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    if (auth.isLoading) {
      return const Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(child: LoadingIndicator()),
      );
    }

    if (auth.isOwner) {
      return const OwnerDashboardScreen();
    }

    // Teachers and staff get the lighter dashboard
    return const TeacherDashboardScreen();
  }
}
