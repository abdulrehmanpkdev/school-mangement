import '../utils/format_utils.dart';
import '../utils/phone_utils.dart';

/// Bilingual (Urdu + English) message templates for WhatsApp and push
/// notifications. All messages are institution-neutral and use Pakistani
/// phone formatting.
class MessageTemplates {
  MessageTemplates._();

  /// Fee reminder: "السلام علیکم [Father] صاحب، [Student] کی [Month] کی فیس
  /// PKR [Amount] ابھی تک جمع نہیں ہوئی۔ براہ کرم جلد جمع کرائیں۔
  /// [Institution] — [Phone]"
  /// Followed by English version.
  static String feeReminder({
    required String studentName,
    required String fatherName,
    required String monthLabel,
    required double amount,
    required String institutionName,
    required String institutionPhone,
  }) {
    final pkrAmount = Fmt.pkr(amount);
    final phone = PhoneUtils.normalizeAny(institutionPhone) ?? institutionPhone;

    final urdu = fatherName.isEmpty
        ? 'السلام علیکم، $studentName کی $monthLabel کی فیس $pkrAmount ابھی تک جمع نہیں ہوئی۔ براہ کرم جلد جمع کرائیں۔'
        : 'السلام علیکم $fatherName صاحب، $studentName کی $monthLabel کی فیس $pkrAmount ابھی تک جمع نہیں ہوئی۔ براہ کرم جلد جمع کرائیں۔';

    final english = fatherName.isEmpty
        ? 'Dear Parent, fee for $studentName for $monthLabel ($pkrAmount) is pending. Please submit soon.'
        : 'Dear $fatherName, fee for $studentName for $monthLabel ($pkrAmount) is pending. Please submit soon.';

    return '$urdu\n\n$english\n\n$institutionName — $phone';
  }

  /// Absent alert: "السلام علیکم، [Student] آج [Date] کو غیر حاضر ہے۔
  /// [Institution] — [Phone]"
  /// Uses "آج" (today) when date is today, otherwise includes the date.
  static String absentAlert({
    required String studentName,
    required DateTime date,
    required String institutionName,
    required String institutionPhone,
  }) {
    final now = DateTime.now();
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;
    final phone = PhoneUtils.normalizeAny(institutionPhone) ?? institutionPhone;

    final String urdu;
    final String english;

    if (isToday) {
      urdu = 'السلام علیکم، $studentName آج غیر حاضر ہے۔';
      english = 'Dear Parent, $studentName is absent today.';
    } else {
      final dateStr = Fmt.date(date);
      urdu = 'السلام علیکم، $studentName تاریخ $dateStr کو غیر حاضر تھے۔';
      english = 'Dear Parent, $studentName was absent on $dateStr.';
    }

    return '$urdu\n\n$english\n\n$institutionName — $phone';
  }

  /// Result published: "السلام علیکم، [Student] کا [Exam] کا نتیجہ شائع ہو گیا
  /// ہے۔ براہ کرم پیرنٹ ایپ دیکھیں۔ [Institution] — [Phone]"
  static String resultPublished({
    required String studentName,
    required String examName,
    required String institutionName,
    required String institutionPhone,
  }) {
    final phone = PhoneUtils.normalizeAny(institutionPhone) ?? institutionPhone;

    final urdu = 'السلام علیکم، $studentName کا $examName کا نتیجہ شائع ہو گیا ہے۔ براہ کرم پیرنٹ ایپ دیکھیں۔';
    final english = 'Dear Parent, result for $studentName\'s $examName has been published. Please check the Parent app.';

    return '$urdu\n\n$english\n\n$institutionName — $phone';
  }

  /// Announcement: "[Title]\n\n[Body]\n\n[Institution] — [Phone]"
  /// Title and body are provided by the user in their preferred language.
  static String announcement({
    required String title,
    required String body,
    required String institutionName,
    required String institutionPhone,
  }) {
    final phone = PhoneUtils.normalizeAny(institutionPhone) ?? institutionPhone;
    return '$title\n\n$body\n\n$institutionName — $phone';
  }

  /// Parent login info: "السلام علیکم، [Student] کے والد محترم، آپ کی پیرنٹ
  /// لاگ ان تفصیلات:\nID: [ParentID]\nPassword: [Password]\n\nایپ ڈاؤن لوڈ:\n[AppLink]\n\n
  /// Dear Parent of [Student], your login details:\nID: [ParentID]\nPassword: [Password]\n\n
  /// Download app: [AppLink]\n\n[Institution] — [Phone]"
  static String parentLoginInfo({
    required String studentName,
    required String parentId,
    required String password,
    required String appLink,
    required String institutionName,
    required String institutionPhone,
  }) {
    final phone = PhoneUtils.normalizeAny(institutionPhone) ?? institutionPhone;

    final urdu = 'السلام علیکم، $studentName کے والد محترم، آپ کی پیرنٹ لاگ ان تفصیلات:\n'
        'ID: $parentId\n'
        'Password: $password\n\n'
        'ایپ ڈاؤن لوڈ:\n$appLink';

    final english = 'Dear Parent of $studentName, your login details:\n'
        'ID: $parentId\n'
        'Password: $password\n\n'
        'Download app:\n$appLink';

    return '$urdu\n\n$english\n\n$institutionName — $phone';
  }
}
