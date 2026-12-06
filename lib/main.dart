import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import 'app/app.dart';
import 'firebase_options.dart';
import 'providers/auth_provider.dart';
import 'providers/school_provider.dart';
import 'services/push_notification_service.dart';

bool get _isWindowsDesktop =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await EasyLocalization.ensureInitialized();

  // 1. Firebase: one options file for Android, Windows and web.
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // 2. Firestore offline persistence. MUST run before any other Firestore
  // call. Reads/writes queue locally and sync when connectivity returns.
  // webExperimentalForceLongPolling only affects the web build (Chrome/Edge):
  // it avoids the WebChannel connection being blocked by VPNs, antivirus or
  // some ISPs, which otherwise leaves the app waiting forever on the splash.
  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    webExperimentalForceLongPolling: true,
  );

  // 3. Background FCM handler (Android/iOS only; no Windows/web support).
  if (PushNotificationService.isSupported) {
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }

  // 4. Windows desktop window setup. Never runs on Android/iOS/web.
  if (_isWindowsDesktop) {
    await windowManager.ensureInitialized();
    const windowOptions = WindowOptions(
      minimumSize: Size(1100, 700),
      size: Size(1280, 800),
      center: true,
      titleBarStyle: TitleBarStyle.normal,
    );
    windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }

  runApp(
    EasyLocalization(
      supportedLocales: const [Locale('en'), Locale('ur')],
      path: 'assets/translations',
      fallbackLocale: const Locale('en'),
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => SchoolProvider()),
          // AuthProvider owns the auth + profile + institution listeners and
          // mirrors the institution into SchoolProvider.
          ChangeNotifierProvider(
            create: (ctx) =>
                AuthProvider(schoolProvider: ctx.read<SchoolProvider>()),
          ),
        ],
        child: const SchoolManagementApp(),
      ),
    ),
  );
}