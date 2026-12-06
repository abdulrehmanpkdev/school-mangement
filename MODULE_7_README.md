# Module 7 - Notification Layer

## Overview
Complete notification system with two free channels:
1. **FCM Push Notifications** - Sent through PushSenderClient (Module 4A, Vercel)
2. **WhatsApp Links** - wa.me links opened with url_launcher and share_plus for PDFs

## Files Created

### Services
- `lib/services/message_templates.dart` - Bilingual (Urdu + English) message builders

### Screens
- `lib/screens/notifications/whatsapp_queue_screen.dart` - Reusable tap-through queue for WhatsApp
- `lib/screens/notifications/announcements_screen.dart` - Send announcements to multiple classes
- `lib/screens/notifications/notification_log_screen.dart` - View notification history

### Widgets
- `lib/widgets/notification_banner.dart` - In-app foreground notification banner

### Enhanced Services
- `lib/services/push_notification_service.dart` - Extended with deep-linking support
- `lib/services/whatsapp_service.dart` - Already had logSend() method
- `lib/models/class_model.dart` - Updated with schoolId, displayOrder, and studentCount fields

## Features

### 1. Message Templates
All messages are **bilingual** (Urdu + English) and **institution-neutral**:

```dart
MessageTemplates.feeReminder(
  studentName: 'Ali Ahmed',
  fatherName: 'Ahmed Khan',
  monthLabel: 'Oct 2026',
  amount: 5000,
  institutionName: 'ABC School',
  institutionPhone: '+92 51 1234567',
)
```

Available templates:
- `feeReminder()` - Fee payment reminder
- `absentAlert()` - Student absence notification
- `resultPublished()` - Exam result announcement
- `announcement()` - Custom announcements
- `parentLoginInfo()` - Login credentials for parent app

### 2. WhatsApp Queue Screen
**Important Limitation**: WhatsApp requires one human tap per message. This is NOT silent bulk sending - it's a fast tap-through queue.

Usage:
```dart
Navigator.push(context, MaterialPageRoute(
  builder: (context) => WhatsAppQueueScreen(
    title: 'Fee Reminders',
    items: queueItems,
    schoolId: schoolId,
    sentBy: userId,
    notificationType: 'fee_reminder',
  ),
));
```

Features:
- Progress tracking (e.g., "3 of 27")
- [Open WhatsApp] button - opens WhatsApp with pre-filled message
- [Mark Done & Next] - logs the send and moves to next recipient
- [Skip] - skips current recipient
- Automatic logging to notifications_log

### 3. Announcements Screen
Owner-only feature to send announcements to selected classes.

Features:
- Select one, multiple, or all classes
- Custom title and body
- **Send Push to Parents** - Calls PushSenderClient (disabled when offline)
- **Open WhatsApp Queue** - Opens tap-through queue
- Offline detection with clear messaging

Integration:
```dart
AnnouncementsScreen(
  schoolId: user.schoolId,
  institutionName: school.name,
  institutionPhone: school.phone,
)
```

### 4. Push Notification Deep Linking
Notifications automatically deep-link to relevant screens:

| Notification Type | Deep Link Destination |
|------------------|----------------------|
| `fee_reminder` | `/parent/fees` |
| `absent_alert` | `/parent/attendance` |
| `result_published` | `/parent/results` |
| `announcement` | `/parent` |

**Note**: Staff devices should ignore parent-type links.

### 5. Foreground Notification Banner
Shows in-app banner when notifications arrive while app is active:

```dart
// In your main app initialization:
PushNotificationService().initialize(
  onForegroundMessage: (message) {
    NotificationBanner.show(
      context,
      message: message,
      onTap: () {
        final deepLink = PushNotificationService.parseDeepLink(message);
        if (deepLink != null) {
          // Navigate to deepLink.route
        }
      },
    );
  },
  onMessageOpenedApp: (message) {
    // Handle notification tap when app was in background
    final deepLink = PushNotificationService.parseDeepLink(message);
    if (deepLink != null) {
      // Navigate to deepLink.route
    }
  },
);
```

### 6. Notification Log
Owner-only view of all sent notifications (last 50, with "load more"):

Features:
- **Push entries**: Show type, recipient count, and time
- **WhatsApp entries**: Show student name, type, and time
- **No message text**: Logs contain only metadata (IDs, types, timestamps)
- Auto-refreshes with pull-down
- Relative time display ("2h ago", "3d ago")

## Integration Guide

### Step 1: Add to Navigation
Add these routes to your owner navigation:

```dart
ListTile(
  leading: Icon(Icons.campaign),
  title: Text('Send Announcement'),
  onTap: () => Navigator.push(context, MaterialPageRoute(
    builder: (context) => AnnouncementsScreen(
      schoolId: schoolId,
      institutionName: institutionName,
      institutionPhone: institutionPhone,
    ),
  )),
),
ListTile(
  leading: Icon(Icons.history),
  title: Text('Notification Log'),
  onTap: () => Navigator.push(context, MaterialPageRoute(
    builder: (context) => NotificationLogScreen(schoolId: schoolId),
  )),
),
```

### Step 2: Initialize Push Service in main.dart

```dart
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  
  // Register background handler
  if (PushNotificationService.isSupported) {
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }
  
  runApp(MyApp());
}

class MyApp extends StatefulWidget {
  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  
  @override
  void initState() {
    super.initState();
    _initPushNotifications();
  }
  
  void _initPushNotifications() {
    PushNotificationService().initialize(
      onForegroundMessage: (message) {
        final context = _navigatorKey.currentContext;
        if (context != null) {
          NotificationBanner.show(
            context,
            message: message,
            onTap: () => _handleNotificationTap(message),
          );
        }
      },
      onMessageOpenedApp: _handleNotificationTap,
    );
  }
  
  void _handleNotificationTap(RemoteMessage message) {
    final deepLink = PushNotificationService.parseDeepLink(message);
    if (deepLink != null) {
      _navigatorKey.currentState?.pushNamed(
        deepLink.route,
        arguments: {'studentId': deepLink.studentId},
      );
    }
  }
  
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      // ... rest of your app
    );
  }
}
```

### Step 3: Integrate WhatsApp Queue in Existing Screens

**Fee Reminders** (extend existing fee reminder screen):
```dart
final queueItems = students.map((student) {
  final message = MessageTemplates.feeReminder(
    studentName: student.name,
    fatherName: student.fatherName,
    monthLabel: monthLabel,
    amount: student.feesDue,
    institutionName: institutionName,
    institutionPhone: institutionPhone,
  );
  
  return WhatsAppQueueItem(
    studentId: student.id,
    studentName: student.name,
    className: student.className,
    phone: student.parentMobile,
    message: message,
  );
}).toList();

Navigator.push(context, MaterialPageRoute(
  builder: (context) => WhatsAppQueueScreen(
    title: 'Fee Reminders',
    items: queueItems,
    schoolId: schoolId,
    sentBy: currentUser.uid,
    notificationType: 'fee_reminder',
  ),
));
```

**Absent Follow-ups**:
```dart
final queueItems = absentStudents.map((student) {
  final message = MessageTemplates.absentAlert(
    studentName: student.name,
    date: absentDate,
    institutionName: institutionName,
    institutionPhone: institutionPhone,
  );
  
  return WhatsAppQueueItem(
    studentId: student.id,
    studentName: student.name,
    className: student.className,
    phone: student.parentMobile,
    message: message,
  );
}).toList();

Navigator.push(context, MaterialPageRoute(
  builder: (context) => WhatsAppQueueScreen(
    title: 'Absent Alerts',
    items: queueItems,
    schoolId: schoolId,
    sentBy: currentUser.uid,
    notificationType: 'absent_alert',
  ),
));
```

### Step 4: Reuse PushQueueService
Module 5's `PushQueueService` already handles retrying pending pushes for:
- Absent alerts (from Module 5)
- Exam results (from Module 6)

No additional changes needed - announcements use `PushSenderClient` directly.

## Firestore Structure

### notifications_log Collection
```
/schools/{schoolId}/notifications_log/{logId}
{
  "type": "fee_reminder" | "absent_alert" | "result_published" | "announcement",
  "channel": "push" | "whatsapp",
  "studentId": "...",
  "count": 10,  // Only for push notifications with multiple recipients
  "sentBy": "...",  // User ID of sender
  "createdAt": Timestamp
}
```

**Important**: Message text is NEVER stored in the log - only metadata.

## Dependencies Required

Ensure these are in `pubspec.yaml`:

```yaml
dependencies:
  firebase_core: ^3.1.0
  firebase_auth: ^5.1.0
  firebase_messaging: ^15.0.0
  cloud_firestore: ^5.0.0
  url_launcher: ^6.3.0
  share_plus: ^10.0.0
  connectivity_plus: ^6.0.0
  http: ^1.2.0
```

## Important Limitations

### WhatsApp Limitation
⚠️ **WhatsApp does NOT support silent bulk sending**. The wa.me protocol opens WhatsApp with a pre-filled message, but a human must tap "Send" for each message. The queue screen is designed to make this fast, but it's not automated.

This limitation must be clearly documented in user-facing help text.

### Push Notification Limitations
- Requires internet connection
- Android/iOS only (no Windows/Web support)
- Requires PushSenderClient server (Module 4A) to be deployed
- Parents must have the Parent app installed and grant notification permissions
- FCM token must be registered in `/users/{uid}.fcmToken`

## Testing Checklist

- [ ] Send announcement to single class via push
- [ ] Send announcement to multiple classes via push
- [ ] Send announcement to all classes via push
- [ ] Open WhatsApp queue and test tap-through flow
- [ ] Test skip functionality in WhatsApp queue
- [ ] Test offline detection (push button should be disabled)
- [ ] Verify notifications appear in log
- [ ] Test foreground notification banner
- [ ] Test notification tap deep-linking (parent routes)
- [ ] Verify staff devices ignore parent notification links
- [ ] Test "Load More" in notification log
- [ ] Verify message templates are bilingual (Urdu + English)
- [ ] Test with missing phone numbers (should be skipped)
- [ ] Test with invalid phone numbers (should be skipped)

## Security Considerations

1. **Owner-only screens**: Announcements and Notification Log are owner-only
2. **Teacher permissions**: Teachers can use WhatsApp queue for their classes
3. **Parent permissions**: Parents receive notifications but cannot send
4. **No message text in logs**: Prevents privacy issues with stored messages
5. **Server-side validation**: PushSenderClient validates user permissions server-side

## Next Steps

To fully integrate Module 7:

1. Add navigation items for AnnouncementsScreen and NotificationLogScreen
2. Initialize push notifications in main.dart with deep-linking handler
3. Add WhatsApp queue buttons to existing fee and attendance screens
4. Test notification flow end-to-end
5. Update user documentation with WhatsApp limitation
6. Deploy and configure Vercel push server (if not already done in Module 4A)

## Related Modules

- **Module 4A**: PushSenderClient and Vercel server
- **Module 4B**: WhatsAppService basic implementation
- **Module 5**: PushQueueService for retry logic
- **Module 6**: Exam results push notifications

---

**Module 7 Complete** ✅

All notification features implemented with two free channels (FCM + WhatsApp), bilingual templates, and comprehensive logging.
