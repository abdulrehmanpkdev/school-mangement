import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/student_summary_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/parent_service.dart';
import '../../utils/format_utils.dart';

class ParentAttendanceScreen extends StatefulWidget {
  const ParentAttendanceScreen({super.key});

  @override
  State<ParentAttendanceScreen> createState() => _ParentAttendanceScreenState();
}

class _ParentAttendanceScreenState extends State<ParentAttendanceScreen> {
  String? _selectedStudentId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.read<AuthProvider>();
    if (_selectedStudentId == null && auth.linkedStudentIds.isNotEmpty) {
      _selectedStudentId = auth.linkedStudentIds.first;
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return Scaffold(
      appBar: AppBar(title: Text('nav_attendance'.tr())),
      body: auth.linkedStudentIds.isEmpty
          ? Center(child: Text('no_students_linked'.tr()))
          : StreamBuilder<StudentSummaryModel?>(
              stream: ParentService.instance.watchSummary(auth.schoolId!, _selectedStudentId ?? auth.linkedStudentIds.first),
              builder: (context, snapshot) {
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                final summary = snapshot.data!;

                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(summary.studentName, style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 16),
                    ListTile(title: Text('absent_days'.tr()), trailing: Text('${summary.absentDays}')),
                    ListTile(title: Text('leave_days'.tr()), trailing: Text('${summary.leaveDays}')),
                    const Divider(),
                    Text('recent_absences'.tr(), style: Theme.of(context).textTheme.titleMedium),
                    ...summary.recentAbsences.map((date) => ListTile(
                      title: Text(FormatUtils.date(FormatUtils.parseDate(date))),
                    )),
                  ],
                );
              },
            ),
    );
  }
}
