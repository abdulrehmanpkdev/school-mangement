import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/data_export_service.dart';
import '../../services/student_service.dart';
import '../../services/class_service.dart';
import '../../models/class_model.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:csv/csv.dart';
import 'dart:convert';

class DataExportScreen extends StatefulWidget {
  const DataExportScreen({super.key});

  @override
  State<DataExportScreen> createState() => _DataExportScreenState();
}

class _DataExportScreenState extends State<DataExportScreen> {
  String? _selectedClassId;
  DateTimeRange? _dateRange;
  bool _isExporting = false;
  double _progress = 0;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return Scaffold(
      appBar: AppBar(title: Text('export_title'.tr())),
      body: Column(
        children: [
          ListTile(
            title: Text('export_students'.tr()),
            subtitle: Text('export_students_hint'.tr()),
            trailing: const Icon(Icons.download),
            onTap: () => _showStudentExportDialog(auth),
          ),
          const Divider(),
          ListTile(
            title: Text('export_fees'.tr()),
            subtitle: Text('export_fees_hint'.tr()),
            trailing: const Icon(Icons.download),
            onTap: () => _showFeeExportDialog(auth),
          ),
          const Divider(),
          ListTile(
            title: Text('export_attendance'.tr()),
            subtitle: Text('export_attendance_hint'.tr()),
            trailing: const Icon(Icons.download),
            onTap: () => _showAttendanceExportDialog(auth),
          ),
          if (_isExporting) ...[
            Padding(
              padding: const EdgeInsets.all(16),
              child: LinearProgressIndicator(value: _progress),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showStudentExportDialog(AuthProvider auth) async {
    final classesSnap = await ClassService().loadClasses(auth.schoolId!);
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('export_students'.tr()),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              hint: Text('select_class'.tr()),
              value: _selectedClassId,
              items: [
                DropdownMenuItem(value: '', child: Text('all_classes'.tr())),
                ...classesSnap.map((cls) => DropdownMenuItem(
                  value: cls.id,
                  child: Text(cls.name),
                )),
              ],
              onChanged: (val) => setState(() => _selectedClassId = val),
            ),
            const SizedBox(height: 8),
            Text('expected_reads_warning'.tr(args: ['~${classesSnap.length * 2}'])),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('cancel'.tr())),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _exportStudents(auth);
            },
            child: Text('export'.tr()),
          ),
        ],
      ),
    );
  }

  Future<void> _exportStudents(AuthProvider auth) async {
    setState(() => _isExporting = true);
    try {
      final students = <Map<String, dynamic>>[];
      DocumentSnapshot? lastDoc;

      while (true) {
        Query query = StudentService.queryStudents(auth.schoolId!)
            .orderBy('name')
            .limit(50);
        if (lastDoc != null) query = query.startAfterDocument(lastDoc);

        final snap = await query.get();
        for (final doc in snap.docs) {
          final data = doc.data() as Map<String, dynamic>;
          students.add({
            'id': doc.id,
            'name': data['name'],
            'father_name': data['fatherName'],
            'class': data['classId'],
            'roll': data['rollNumber'],
            'fee': data['monthlyFee'],
          });
        }

        if (snap.docs.length < 50) break;
        lastDoc = snap.docs.last;
        setState(() => _progress = students.length / (students.length + 50));
      }

      final csv = const ListToCsvConverter().convert(students.map((e) => e.values.toList()).toList());
      await _saveFile(csv, 'students.csv');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('export_error'.tr())),
        );
      }
    } finally {
      setState(() {
        _isExporting = false;
        _progress = 0;
      });
    }
  }

  Future<void> _showFeeExportDialog(AuthProvider auth) async {
    if (!mounted) return;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked == null) return;
    setState(() => _dateRange = picked);
    // Proceed with export
  }

  Future<void> _exportFees(AuthProvider auth) async {
    // Implementation for fee export
  }

  Future<void> _showAttendanceExportDialog(AuthProvider auth) async {
    // Implementation for attendance export
  }

  Future<void> _exportAttendance(AuthProvider auth) async {
    // Implementation for attendance export
  }

  Future<void> _saveFile(String csv, String filename) async {
    // Use share_plus on mobile or save_to_documents on Windows
    // Placeholder for actual file save logic
    debugPrint('Saving $filename');
    debugPrint(csv);
  }
}
