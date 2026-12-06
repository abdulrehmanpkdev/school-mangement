import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/firestore_paths.dart';
import '../utils/firestore_utils.dart';
import '../utils/format_utils.dart';
import '../utils/phone_utils.dart';
import 'auth_service.dart';

/// Free WhatsApp links (wa.me): the app opens WhatsApp with the message
/// typed in and a human presses Send. No API, no cost.
class WhatsAppService {
  const WhatsAppService();

  /// https://wa.me/92XXXXXXXXXX?text=...  (digits only, message URL-encoded)
  String buildWaMeLink(String phone, String message) {
    final normalized = PhoneUtils.normalizeMobile(phone);
    if (normalized == null) throw const AppAuthException('err_invalid_phone');
    return 'https://wa.me/${PhoneUtils.waDigits(normalized)}'
        '?text=${Uri.encodeComponent(message)}';
  }

  Future<void> openWhatsApp(String phone, String message) async {
    final uri = Uri.parse(buildWaMeLink(phone, message));
    bool opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened) throw const AppAuthException('err_whatsapp');
  }

  /// Bilingual (Urdu + English) fee reminder. Uses "institution" wording.
  String buildFeeReminderMessage({
    required String fatherName,
    required String studentName,
    required String className,
    required String monthLabel,
    required double balance,
    required DateTime dueDate,
    required String institution,
  }) {
    return 'fee_reminder_message'.tr(namedArgs: {
      'father': fatherName.isEmpty ? '' : fatherName,
      'student': studentName,
      'class': className,
      'month': monthLabel,
      'amount': Fmt.pkr(balance),
      'due': Fmt.date(dueDate),
      'institution': institution,
    });
  }

  /// Bilingual absent alert. "Today" wording only when [date] is today.
  String buildAbsentMessage({
    required String studentName,
    required DateTime date,
    required String institution,
  }) {
    final now = DateTime.now();
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;
    return (isToday ? 'absent_message' : 'absent_message_past').tr(namedArgs: {
      'student': studentName,
      'date': Fmt.date(date),
      'institution': institution,
    });
  }

  /// Writes {studentId, type, channel: 'whatsapp', sentBy, createdAt} to
  /// notifications_log (IDs only, never the message text).
  Future<void> logSend(
    String schoolId, {
    required String studentId,
    required String type,
    required String sentBy,
  }) async {
    final batch = FirebaseFirestore.instance.batch();
    batch.set(FirestorePaths.notificationsLog(schoolId).doc(), {
      'studentId': studentId,
      'type': type,
      'channel': 'whatsapp',
      'sentBy': sentBy,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await FirestoreUtils.commit(batch);
  }
}
