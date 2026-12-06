import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';

/// Handles FCM (Firebase Cloud Messaging) — the free push channel used to
/// alert parents (absent alerts, fee reminders, results published).
///
/// PLATFORM NOTE: firebase_messaging has no Windows implementation. Every
/// method here is a safe no-op on Windows/web, so the same code runs on all
/// builds. Only Android and iOS (the Parent app) actually receive pushes.
///
/// The *sending* side runs on a trusted server, never inside the app (a
/// service-account key must not ship in a client). The sender is chosen in
/// Module 4A (Vercel). This class only handles the client side: permission, token
/// registration in /users/{uid}.fcmToken, and reacting to messages.
///
/// MODULE 7 ADDITIONS: Foreground banner widget and deep-linking based on
/// notification payload {type, studentId}.
class PushNotificationService {
  /// True only on Android and iOS.
  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  // Lazy: never touches the plugin on unsupported platforms.
  FirebaseMessaging get _messaging => FirebaseMessaging.instance;
  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  /// Called once from main.dart after Firebase.initializeApp().
  Future<void> initialize({
    void Function(RemoteMessage message)? onForegroundMessage,
    void Function(RemoteMessage message)? onMessageOpenedApp,
  }) async {
    if (!isSupported) return;

    try {
      // 1. Permission (iOS / Android 13+).
      await _messaging.requestPermission(alert: true, badge: true, sound: true);

      // 2. Current token, saved if a user is already signed in.
      final token = await _messaging.getToken();
      if (token != null) await _saveTokenIfSignedIn(token);

      // 3. Tokens rotate occasionally.
      _messaging.onTokenRefresh.listen(_saveTokenIfSignedIn);

      // 4. Foreground messages.
      FirebaseMessaging.onMessage.listen((message) {
        if (kDebugMode) {
          debugPrint('FCM foreground message: ${message.notification?.title}');
        }
        onForegroundMessage?.call(message);
      });

      // 5. Notification tapped while app was backgrounded.
      FirebaseMessaging.onMessageOpenedApp.listen((message) {
        onMessageOpenedApp?.call(message);
      });

      // 6. App launched from a notification tap (terminated state).
      final initialMessage = await _messaging.getInitialMessage();
      if (initialMessage != null) onMessageOpenedApp?.call(initialMessage);
    } catch (e) {
      // Push is a convenience; it must never stop the app from starting.
      if (kDebugMode) debugPrint('Push initialization failed: $e');
    }
  }

  /// Extracts the deep-link route from a notification's data payload.
  /// Returns null if the notification type is not for parent role or data is
  /// missing. Staff devices should ignore parent-type links.
  ///
  /// Payload format: {type: 'fee_reminder' | 'absent_alert' | 'result_published' | 'announcement', studentId: '...'}
  /// Deep-link mapping:
  ///   fee_reminder -> /parent/fees
  ///   absent_alert -> /parent/attendance
  ///   result_published -> /parent/results
  ///   announcement -> /parent
  static PushDeepLink? parseDeepLink(RemoteMessage message) {
    final data = message.data;
    final type = data['type'] as String?;
    final studentId = data['studentId'] as String?;

    if (type == null) return null;

    String? route;
    switch (type) {
      case 'fee_reminder':
        route = '/parent/fees';
        break;
      case 'absent_alert':
        route = '/parent/attendance';
        break;
      case 'result_published':
        route = '/parent/results';
        break;
      case 'announcement':
        route = '/parent';
        break;
      default:
        return null;
    }

    return PushDeepLink(
      type: type,
      route: route,
      studentId: studentId,
    );
  }

  Future<void> _saveTokenIfSignedIn(String token) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      await _firestore.collection('users').doc(uid).set(
        {'fcmToken': token},
        SetOptions(merge: true),
      );
    } catch (e) {
      if (kDebugMode) debugPrint('Failed to save FCM token: $e');
    }
  }

  /// Call right after a successful login (any role).
  Future<void> registerTokenForCurrentUser() async {
    if (!isSupported) return;
    try {
      final token = await _messaging.getToken();
      if (token != null) await _saveTokenIfSignedIn(token);
    } catch (e) {
      if (kDebugMode) debugPrint('registerTokenForCurrentUser failed: $e');
    }
  }
}

/// Deep-link information extracted from a push notification.
class PushDeepLink {
  final String type;
  final String route;
  final String? studentId;

  const PushDeepLink({
    required this.type,
    required this.route,
    this.studentId,
  });
}

/// Must be a top-level function. Runs in a separate isolate on Android/iOS,
/// so Firebase is initialized again here. Register it in main.dart (guarded
/// by PushNotificationService.isSupported).
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  if (kDebugMode) {
    debugPrint('FCM background message: ${message.messageId}');
  }
}
