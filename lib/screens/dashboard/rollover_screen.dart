import 'package:easy_localization/easy_localization.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/academic_year.dart';
import '../../app/theme.dart';
import '../../app/firestore_paths.dart';
import '../../providers/auth_provider.dart';
import '../../services/student_service.dart';
import '../../models/student_model.dart';
import '../../models/student_summary_model.dart';
import '../../models/class_model.dart';
import '../../utils/format_utils.dart';
import '../students/promotion_screen.dart';

class AcademicYearRolloverScreen extends StatefulWidget {
  const AcademicYearRolloverScreen({super.key});

  @override
  State<AcademicYearRolloverScreen> createState() => _AcademicYearRolloverScreenState();
}

class _AcademicYearRolloverScreenState extends State<AcademicYearRolloverScreen> {
  int _step = 0;
  String? _nextYearLabel;
  bool _isProcessing = false;
  double _progress = 0;
  List<Map<String, dynamic>> _warnings = [];

  @override
  void initState() {
    super.initState();
    _loadWarnings();
  }

  Future<void> _loadWarnings() async {
    final auth = context.read<AuthProvider>();
    final warnings = <Map<String, dynamic>>[];

    // Check unpaid dues
    try {
      final feesSnap = await FirestorePaths.fees(auth.schoolId!)
          .where('balance', isGreaterThan: 0)
          .limit(1)
          .get();
      if (feesSnap.docs.isNotEmpty) {
        warnings.add({'type': 'dues', 'count': feesSnap.docs.length});
      }
    } catch (_) {}

    // Check unpublished exams
    try {
      final examsSnap = await FirebaseFirestore.instance
          .collection('exams')
          .where('schoolId', isEqualTo: auth.schoolId)
          .where('isPublished', isEqualTo: false)
          .limit(1)
          .get();
      if (examsSnap.docs.isNotEmpty) {
        warnings.add({'type': 'exams', 'count': examsSnap.docs.length});
      }
    } catch (_) {}

    setState(() => _warnings = warnings);
  }

  Future<void> _performRollover() async {
    final auth = context.read<AuthProvider>();
    final schoolId = auth.schoolId!;

    setState(() {
      _isProcessing = true;
      _progress = 0;
    });

    try {
      // Step 1: Reset class workingDays
      final classesSnap = await FirestorePaths.classes(schoolId).get();
      final batch1 = FirebaseFirestore.instance.batch();
      for (final doc in classesSnap.docs) {
        batch1.update(doc.reference, {'workingDays': 0});
      }
      await batch1.commit();

      // Step 2: Reset student summary counters (chunked at 150 per batch)
      const batchSize = 150;
      DocumentSnapshot? lastDoc;
      int processed = 0;
      int total = 0;

      // First pass to get total count
      final summariesSnap = await FirestorePaths.studentSummaries(schoolId)
          .where('isActive', isEqualTo: true)
          .get();
      total = summariesSnap.docs.length;

      while (true) {
        QuerySnapshot query;
        if (lastDoc != null) {
          query = await FirestorePaths.studentSummaries(schoolId)
              .where('isActive', isEqualTo: true)
              .startAfterDocument(lastDoc)
              .limit(batchSize)
              .get();
        } else {
          query = await FirestorePaths.studentSummaries(schoolId)
              .where('isActive', isEqualTo: true)
              .limit(batchSize)
              .get();
        }

        if (query.docs.isEmpty) break;
        lastDoc = query.docs.last;

        final batch2 = FirebaseFirestore.instance.batch();
        for (final doc in query.docs) {
          batch2.update(doc.reference, {
            'absentDays': 0,
            'leaveDays': 0,
            'recentAbsences': FieldValue.arrayRemove([]),
          });
        }
        await batch2.commit();
        processed += query.docs.length;

        setState(() => _progress = processed / total);
      }

      // Step 3: Update academic year on school document
      if (_nextYearLabel != null) {
        await FirebaseFirestore.instance
            .collection('schools')
            .doc(schoolId)
            .update({'currentYearLabel': _nextYearLabel});
      }

      // Clear next year field
      _nextYearLabel = null;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('rollover_complete'.tr())),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('error'.tr()), backgroundColor: Colors.red),
        );
        setState(() => _isProcessing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final currentYear = auth.school != null
        ? AcademicYear.current(auth.school!, DateTime.now())
        : '';
    final nextYear = AcademicYear.next(currentYear, auth.school?.academicYearStartMonth ?? 4);

    return WillPopScope(
      onWillPop: () async => !_isProcessing,
      child: Scaffold(
        appBar: AppBar(title: Text('rollover_title'.tr())),
        body: _isProcessing
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    LinearProgressIndicator(value: _progress),
                    const SizedBox(height: 8),
                    Text('${_progress.toStringAsFixed(0)}%',
                        style: const TextStyle(fontSize: 16)),
                  ],
                ),
              )
            : Stepper(
                currentStep: _step,
                onStepContinue: () {
                  if (_step == 2) _performRollover();
                  else setState(() => _step++);
                },
                onStepCancel: () {
                  if (_step > 0) setState(() => _step--);
                },
                steps: [
                  Step(
                    title: Text('rollover_step1_title'.tr()),
                    content: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 16),
                        Text('rollover_current_year'.tr(args: [currentYear])),
                        const SizedBox(height: 8),
                        ..._warnings.map((w) => Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              const Icon(Icons.warning, color: Colors.orange, size: 16),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(w['type'] == 'dues'
                                    ? 'warning_unpaid_dues'.tr(args: [w['count'].toString()])
                                    : 'warning_unpublished_exams'.tr(args: [w['count'].toString()]),
                                ),
                              ),
                            ],
                          ),
                        )),
                        if (_warnings.isEmpty)
                          Text('no_warnings'.tr(), style: const TextStyle(color: AppColors.success)),
                      ],
                    ),
                    isActive: _step >= 0,
                  ),
                  Step(
                    title: Text('rollover_step2_title'.tr()),
                    content: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('rollover_next_year_label'.tr()),
                        const SizedBox(height: 16),
                        TextField(
                          decoration: InputDecoration(
                            hintText: nextYear,
                            suffixIcon: IconButton(
                              icon: const Icon(Icons.refresh),
                              onPressed: () {
                                setState(() => _nextYearLabel = nextYear);
                              },
                            ),
                          ),
                          onChanged: (val) => _nextYearLabel = val,
                        ),
                        const SizedBox(height: 16),
                        Text('rollover_warning_note'.tr(),
                            style: const TextStyle(color: Colors.orange)),
                      ],
                    ),
                    isActive: _step >= 1,
                  ),
                  Step(
                    title: Text('rollover_step3_title'.tr()),
                    content: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('rollover_confirm_question'.tr()),
                        const SizedBox(height: 16),
                        Text(
                          '''${'rollover_reset_info'.tr()}

- ${'classes_working_days'.tr()}
- ${'student_absent_leave_days'.tr()}
- ${'student_recent_absences'.tr()}

${'not_touched'.tr()}:
- ${'fees_and_results'.tr()}''',
                        ),
                      ],
                    ),
                    isActive: _step >= 2,
                  ),
                ],
              ),
        bottomNavigationBar: !_isProcessing
            ? BottomAppBar(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: _step > 0
                          ? () => setState(() => _step--)
                          : null,
                      child: Text('cancel'.tr()),
                    ),
                    ElevatedButton(
                      onPressed: _step < 2
                          ? () => setState(() => _step++)
                          : () => _performRollover(),
                      child: Text(_step == 2 ? 'confirm'.tr() : 'continue'.tr()),
                    ),
                  ],
                ),
              )
            : null,
      ),
    );
  }
}
