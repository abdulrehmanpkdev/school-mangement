import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../screens/auth/account_disabled_screen.dart';
import '../screens/auth/login_screen.dart';
import '../screens/auth/parent_login_screen.dart';
import '../screens/auth/register_owner_screen.dart';
import '../screens/auth/setup_school_screen.dart';
import '../screens/auth/splash_screen.dart';
import '../screens/auth/subscription_expired_screen.dart';
import '../screens/attendance/attendance_screen.dart';
import '../screens/classes/class_list_screen.dart';
import '../screens/dashboard/dashboard_screen.dart';
import '../screens/dashboard/rollover_screen.dart';
import '../screens/dashboard/export_screen.dart';
import '../screens/dashboard/subscription_screen.dart';
import '../screens/dashboard/reports_screen.dart';
import '../screens/exams/exam_form_screen.dart';
import '../screens/exams/exam_list_screen.dart';
import '../screens/exams/grading_scale_screen.dart';
import '../screens/exams/marks_entry_screen.dart';
import '../screens/exams/result_sheet_screen.dart';
import '../screens/fees/fee_dashboard_screen.dart';
import '../screens/fees/fee_history_screen.dart';
import '../screens/fees/reminder_flow_screen.dart';
import '../screens/notifications/announcements_screen.dart';
import '../screens/notifications/notification_log_screen.dart';
import '../screens/parent_logins/parent_logins_screen.dart';
import '../screens/shell/home_shell.dart';
import '../screens/students/add_edit_student_screen.dart';
import '../screens/students/student_detail_screen.dart';
import '../screens/students/student_list_screen.dart';
import '../screens/parent/parent_dashboard_screen.dart';
import '../screens/parent/parent_shell.dart';
import '../screens/parent/attendance_screen.dart';
import '../screens/parent/fees_screen.dart';
import '../screens/parent/results_screen.dart';
import '../screens/parent/settings_screen.dart';
import '../screens/team/team_screen.dart';
import '../services/push_notification_service.dart';
import '../widgets/common/offline_banner.dart';
import '../widgets/notification_banner.dart';
import 'theme.dart';

/// Routes that need no sign-in.
const Set<String> _publicRoutes = {'/login', '/register', '/parent-login'};

/// Builds the router with the role / subscription guard. The guard lives in
/// [GoRouter.redirect], so a parent can never open owner/teacher screens by
/// deep link (and vice versa); hiding buttons alone would not be enough.
GoRouter createRouter(AuthProvider auth) {
  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: auth,
    redirect: (context, state) {
      final loc = state.matchedLocation;

      switch (auth.status) {
        case AuthStatus.initializing:
        case AuthStatus.error:
          return loc == '/splash' ? null : '/splash';
        case AuthStatus.signedOut:
          return _publicRoutes.contains(loc) ? null : '/login';
        case AuthStatus.needsSetup:
          return loc == '/setup-school' ? null : '/setup-school';
        case AuthStatus.ready:
          break;
      }

      if (auth.accountDisabled) {
        return loc == '/account-disabled' ? null : '/account-disabled';
      }
      if (auth.subscriptionExpired) {
        return loc == '/subscription-expired' ? null : '/subscription-expired';
      }

      // Parents live ONLY under /parent.
      if (auth.isParent) {
        return (loc.startsWith('/parent') && loc != '/parent-login')
            ? null
            : '/parent/dashboard';
      }

      // Owner / teacher / staff.
      const leaveWhenReady = {
        '/splash',
        '/login',
        '/register',
        '/parent-login',
        '/setup-school',
        '/account-disabled',
        '/subscription-expired',
      };
      if (loc.startsWith('/parent') || leaveWhenReady.contains(loc)) {
        return '/dashboard';
      }
      if (loc == '/team' && !auth.isOwner) return '/dashboard';
      if (loc == '/parent-logins' && !(auth.isOwner || auth.isTeacher)) {
        return '/dashboard';
      }
      // Announcements and notification log: owner only.
      if ((loc == '/announcements' || loc == '/notification-log' || loc == '/reports') && !auth.isOwner) {
        return '/dashboard';
      }
      // Exam setup and marks entry: owner / teacher only; grading scale: owner only.
      final isExamSetup = loc == '/exams/new' ||
          (loc.startsWith('/exams/') && (loc.endsWith('/edit') || loc.endsWith('/marks')));
      if (!(auth.isOwner || auth.isTeacher) && isExamSetup) return '/exams';
      if (loc == '/exams/grading' && !auth.isOwner) return '/exams';
      // Module 11: Rollover, export, subscription are owner only.
      if ((loc == '/rollover' || loc == '/export' || loc == '/subscription') && !auth.isOwner) {
        return '/dashboard';
      }
      // Fee reminders: owner / teacher only (staff are view-only).
      if (loc.startsWith('/fees/reminders') && !(auth.isOwner || auth.isTeacher)) {
        return '/fees';
      }
      // Adding / editing students is owner-only.
      if (!auth.isOwner &&
          (loc == '/students/add' || (loc.startsWith('/students/') && loc.endsWith('/edit')))) {
        return '/students';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, __) => const SplashScreen()),
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
      GoRoute(path: '/register', builder: (_, __) => const RegisterOwnerScreen()),
      GoRoute(path: '/parent-login', builder: (_, __) => const ParentLoginScreen()),
      GoRoute(path: '/setup-school', builder: (_, __) => const SetupSchoolScreen()),
      // Owner / teacher / staff screens that keep the side / bottom navigation.
      ShellRoute(
        builder: (context, state, child) =>
            HomeShell(location: state.matchedLocation, child: child),
        routes: [
          GoRoute(path: '/dashboard', builder: (_, __) => const DashboardScreen()),
          GoRoute(path: '/students', builder: (_, __) => const StudentListScreen()),
          GoRoute(path: '/fees', builder: (_, __) => const FeeDashboardScreen()),
          GoRoute(path: '/attendance', builder: (_, __) => const AttendanceScreen()),
          GoRoute(path: '/exams', builder: (_, __) => const ExamListScreen()),
          GoRoute(path: '/classes', builder: (_, __) => const ClassListScreen()),
          GoRoute(
            path: '/parent-logins',
            builder: (_, __) => const ParentLoginsScreen(),
          ),
          GoRoute(path: '/team', builder: (_, __) => const TeamScreen()),
        ],
      ),
      // Notification screens (owner only)
      GoRoute(
        path: '/announcements',
        builder: (context, __) {
          final auth = context.read<AuthProvider>();
          return AnnouncementsScreen(
            schoolId: auth.schoolId ?? '',
            institutionName: auth.school?.name ?? '',
            institutionPhone: auth.school?.phone ?? '',
          );
        },
      ),
      GoRoute(
        path: '/notification-log',
        builder: (context, __) {
          final auth = context.read<AuthProvider>();
          return NotificationLogScreen(schoolId: auth.schoolId ?? '');
        },
      ),
      GoRoute(
        path: '/reports',
        builder: (_, __) => const ReportsScreen(),
      ),
      GoRoute(
        path: '/rollover',
        builder: (_, __) => const AcademicYearRolloverScreen(),
      ),
      GoRoute(
        path: '/export',
        builder: (_, __) => const DataExportScreen(),
      ),
      GoRoute(
        path: '/subscription',
        builder: (_, __) => const SubscriptionScreen(),
      ),
      // Full-screen pages opened on top of the shell. '/students/add' must be
      // declared before '/students/:id'.
      GoRoute(
        path: '/students/add',
        builder: (_, __) => const AddEditStudentScreen(),
      ),
      // '/exams/new' and '/exams/grading' must be declared before '/exams/:id/...'.
      GoRoute(path: '/exams/new', builder: (_, __) => const ExamFormScreen()),
      GoRoute(path: '/exams/grading', builder: (_, __) => const GradingScaleScreen()),
      GoRoute(
        path: '/exams/:id/edit',
        builder: (_, state) => ExamFormScreen(examId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/exams/:id/marks',
        builder: (_, state) => MarksEntryScreen(examId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/exams/:id/results',
        builder: (_, state) => ResultSheetScreen(examId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/fees/history/:id',
        builder: (_, state) => FeeHistoryScreen(
          studentId: state.pathParameters['id']!,
          unpaidOnly: state.uri.queryParameters['unpaid'] == '1',
        ),
      ),
      GoRoute(
        path: '/fees/reminders/:month',
        builder: (_, state) =>
            ReminderFlowScreen(month: state.pathParameters['month']!),
      ),
      GoRoute(
        path: '/students/:id',
        builder: (_, state) => StudentDetailScreen(studentId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/students/:id/edit',
        builder: (_, state) =>
            AddEditStudentScreen(studentId: state.pathParameters['id']!),
      ),
      ShellRoute(
        builder: (context, state, child) =>
            ParentShell(location: state.matchedLocation, child: child),
        routes: [
          GoRoute(path: '/parent/dashboard', builder: (_, __) => const ParentDashboardScreen()),
          GoRoute(path: '/parent/attendance', builder: (_, __) => const ParentAttendanceScreen()),
          GoRoute(path: '/parent/fees', builder: (_, __) => const ParentFeesScreen()),
          GoRoute(path: '/parent/results', builder: (_, __) => const ParentResultsScreen()),
          GoRoute(path: '/parent/settings', builder: (_, __) => const ParentSettingsScreen()),
        ],
      ),
      GoRoute(
        path: '/subscription-expired',
        builder: (_, __) => const SubscriptionExpiredScreen(),
      ),
      GoRoute(
        path: '/account-disabled',
        builder: (_, __) => const AccountDisabledScreen(),
      ),
    ],
  );
}

class SchoolManagementApp extends StatefulWidget {
  const SchoolManagementApp({super.key});

  @override
  State<SchoolManagementApp> createState() => _SchoolManagementAppState();
}

class _SchoolManagementAppState extends State<SchoolManagementApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = createRouter(context.read<AuthProvider>());
    _initPushNotifications();
  }

  /// Initialize push notifications with foreground banner and deep-linking.
  /// Module 7: Shows in-app banner for foreground messages and navigates to
  /// the appropriate screen when notifications are tapped.
  void _initPushNotifications() {
    if (!PushNotificationService.isSupported) return;

    try {
      PushNotificationService().initialize(
        onForegroundMessage: (message) {
          // Show in-app banner when notification arrives while app is active
          NotificationBanner.show(
            context,
            message: message,
            onTap: () => _handleNotificationTap(message),
          );
        },
        onMessageOpenedApp: _handleNotificationTap,
      );
    } catch (e) {
      debugPrint('Push notification init failed: $e');
    }
  }

  /// Handle notification tap and deep-link to the appropriate screen.
  /// Only processes parent-type notifications; staff devices ignore them.
  void _handleNotificationTap(RemoteMessage message) {
    final auth = context.read<AuthProvider>();

    // Staff/owner/teacher devices should ignore parent notifications
    if (!auth.isParent) {
      debugPrint('Ignoring parent notification on staff device');
      return;
    }

    final deepLink = PushNotificationService.parseDeepLink(message);
    if (deepLink != null) {
      // Navigate to the deep-linked route
      _router.go(deepLink.route);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Institution Manager',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      routerConfig: _router,
      localizationsDelegates: context.localizationDelegates,
      supportedLocales: context.supportedLocales,
      locale: context.locale,
      builder: (context, child) {
        // Wraps every screen with the app-wide offline banner.
        return OfflineBanner(child: child ?? const SizedBox.shrink());
      },
    );
  }
}
