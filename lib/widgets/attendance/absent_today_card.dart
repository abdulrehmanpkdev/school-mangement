import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/student_service.dart';
import '../../services/whatsapp_service.dart';

class AbsentEntry {
  final String studentId;
  final String name;
  final String rollNumber;
  const AbsentEntry(this.studentId, this.name, this.rollNumber);
}

/// The students absent on a submitted sheet, each with a WhatsApp button
/// that opens a pre-filled message to the father (the human taps Send).
class AbsentTodayCard extends StatelessWidget {
  final List<AbsentEntry> absent;
  final DateTime date;

  const AbsentTodayCard({super.key, required this.absent, required this.date});

  Future<void> _notify(BuildContext context, AbsentEntry entry) async {
    final auth = context.read<AuthProvider>();
    final schoolId = auth.schoolId;
    final school = auth.school;
    if (schoolId == null || school == null) return;

    void snack(String m) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
      }
    }

    try {
      final student = await StudentService().getStudentById(schoolId, entry.studentId);
      if (student == null || student.fatherPhone.isEmpty) {
        snack('fee_no_phone'.tr());
        return;
      }
      const wa = WhatsAppService();
      await wa.openWhatsApp(
        student.fatherPhone,
        wa.buildAbsentMessage(
            studentName: student.name, date: date, institution: school.name),
      );
      await wa.logSend(
        schoolId,
        studentId: entry.studentId,
        type: 'absent_alert',
        sentBy: auth.firebaseUser?.uid ?? '',
      );
    } catch (e) {
      snack(AuthService.mapError(e).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (absent.isEmpty) return const SizedBox.shrink();
    return Card(
      color: AppColors.error.withValues(alpha: 0.05),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('att_absent_today'.tr(namedArgs: {'n': '${absent.length}'}),
                style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.error)),
            const SizedBox(height: 4),
            for (final a in absent)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(a.name),
                subtitle: Text('roll_short'.tr(namedArgs: {'roll': a.rollNumber})),
                trailing: IconButton(
                  tooltip: 'att_whatsapp_absent'.tr(),
                  icon: const Icon(Icons.chat, color: Color(0xFF25D366)),
                  onPressed: () => _notify(context, a),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
