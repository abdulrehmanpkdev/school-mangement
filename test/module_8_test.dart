import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sms_system/models/class_model.dart';
import 'package:sms_system/models/fee_model.dart';
import 'package:sms_system/models/school_model.dart';
import 'package:sms_system/models/stats_monthly_model.dart';
import 'package:sms_system/models/student_summary_model.dart';
import 'package:sms_system/services/report_service.dart';
import 'package:sms_system/screens/dashboard/dashboard_screen.dart';
import 'package:sms_system/screens/dashboard/owner_dashboard_screen.dart';
import 'package:sms_system/screens/dashboard/teacher_dashboard_screen.dart';
import 'package:sms_system/screens/dashboard/reports_screen.dart';
import 'package:sms_system/services/pdf/report_pdf_service.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en', null);
  });

  group('Module 8 - ReportService Tests', () {
    test('monthlyTrend returns mapped trends', () {
      final months = [
        const StatsMonthlyModel(monthKey: '2026-01', expected: 10000, collected: 8000),
        const StatsMonthlyModel(monthKey: '2026-02', expected: 12000, collected: 11000),
      ];

      final trend = ReportService.monthlyTrend(months);
      expect(trend.length, 2);
      expect(trend[0].monthKey, '2026-01');
      expect(trend[0].expected, 10000);
      expect(trend[0].collected, 8000);
    });

    test('paymentMethodBreakdown calculates percentages', () {
      final months = [
        const StatsMonthlyModel(
          monthKey: '2026-01',
          byMethod: {'cash': 5000, 'jazzcash': 5000},
        ),
      ];

      final breakdown = ReportService.paymentMethodBreakdown(months);
      expect(breakdown['cash'], 50.0);
      expect(breakdown['jazzcash'], 50.0);
    });

    test('agingBuckets groups unpaid fees', () {
      final unpaid = [
        const FeeModel(
          id: '1',
          studentId: 'st1',
          studentName: 'Ali',
          classId: 'c1',
          month: '2026-10',
          amountDue: 5000,
          balance: 5000,
          amountPaid: 0,
          status: FeeStatus.unpaid,
        ),
      ];

      final buckets = ReportService.agingBuckets(unpaid);
      expect(buckets.containsKey('0-30 days'), isTrue);
      expect(buckets.containsKey('30-60 days'), isTrue);
      expect(buckets.containsKey('60+ days'), isTrue);
    });

    test('classAttendanceAverage computes attendance % per class', () {
      final summaries = [
        const StudentSummaryModel(
          studentId: 's1',
          classId: 'c1',
          studentName: 'Ali',
          absentDays: 2,
          leaveDays: 0,
        ),
        const StudentSummaryModel(
          studentId: 's2',
          classId: 'c1',
          studentName: 'Sara',
          absentDays: 0,
          leaveDays: 0,
        ),
      ];

      final classes = [
        ClassModel(id: 'c1', schoolId: 'sch1', name: 'Class 1', workingDays: 20),
      ];

      final averages = ReportService.classAttendanceAverage(
        summaries: summaries,
        classes: classes,
      );

      expect(averages.containsKey('c1'), isTrue);
      // s1: (20 - 2) / 20 = 90%; s2: 100% -> avg = 95%
      expect(averages['c1'], 95.0);
    });

    test('belowThreshold identifies students under threshold', () {
      final summaries = [
        const StudentSummaryModel(
          studentId: 's1',
          classId: 'c1',
          studentName: 'Ali',
          absentDays: 10, // (20-10)/20 = 50%
          leaveDays: 0,
        ),
        const StudentSummaryModel(
          studentId: 's2',
          classId: 'c1',
          studentName: 'Sara',
          absentDays: 1, // (20-1)/20 = 95%
          leaveDays: 0,
        ),
      ];

      final classes = [
        ClassModel(id: 'c1', schoolId: 'sch1', name: 'Class 1', workingDays: 20),
      ];

      final low = ReportService.belowThreshold(
        threshold: 75,
        summaries: summaries,
        classes: classes,
      );

      expect(low.length, 1);
      expect(low[0].value.studentName, 'Ali');
    });

    test('classStudentCounts groups student summaries by class', () {
      final summaries = [
        const StudentSummaryModel(studentId: 's1', classId: 'c1', studentName: 'Ali'),
        const StudentSummaryModel(studentId: 's2', classId: 'c1', studentName: 'Sara'),
        const StudentSummaryModel(studentId: 's3', classId: 'c2', studentName: 'Zain'),
      ];

      final counts = ReportService.classStudentCounts(summaries: summaries);
      expect(counts['c1'], 2);
      expect(counts['c2'], 1);
    });
  });

  group('Module 8 - ReportPdfService Tests', () {
    final school = SchoolModel(
      id: 'sch1',
      name: 'Al-Hadi Public School',
      institutionType: 'School',
      address: 'Main Road',
      city: 'Islamabad',
      phone: '+92 300 1234567',
      ownerName: 'Mr. Khan',
      academicYearStartMonth: 4,
      createdAt: DateTime.now(),
    );

    final months = [
      const StatsMonthlyModel(
        monthKey: '2026-09',
        expected: 50000,
        collected: 45000,
        byMethod: {'cash': 30000, 'jazzcash': 15000},
        newStudents: 5,
        leftStudents: 1,
        salariesPaid: 20000,
      ),
      const StatsMonthlyModel(
        monthKey: '2026-10',
        expected: 55000,
        collected: 50000,
        byMethod: {'cash': 35000, 'easypaisa': 15000},
        newStudents: 2,
        leftStudents: 0,
        salariesPaid: 20000,
      ),
    ];

    final classes = [
      ClassModel(id: 'c1', schoolId: 'sch1', name: 'Class 1', workingDays: 20, studentCount: 25),
      ClassModel(id: 'c2', schoolId: 'sch1', name: 'Class 2', workingDays: 20, studentCount: 30),
    ];

    final pdfService = ReportPdfService();

    test('generateMonthlyFeeReportPDF produces valid bytes', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final bytes = await pdfService.generateMonthlyFeeReportPDF(
        school: school,
        months: months,
        classes: classes,
      );
      expect(bytes.isNotEmpty, isTrue);
    });

    test('generateAttendanceReportPDF produces valid bytes', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final summaries = [
        const StudentSummaryModel(studentId: 's1', classId: 'c1', studentName: 'Ali', absentDays: 8),
      ];
      final avg = ReportService.classAttendanceAverage(summaries: summaries, classes: classes);
      final below = ReportService.belowThreshold(threshold: 75, summaries: summaries, classes: classes);

      final bytes = await pdfService.generateAttendanceReportPDF(
        school: school,
        classes: classes,
        classAverages: avg,
        belowThreshold: below,
      );
      expect(bytes.isNotEmpty, isTrue);
    });

    test('generateStudentReportPDF produces valid bytes', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final summaries = [
        const StudentSummaryModel(studentId: 's1', classId: 'c1', studentName: 'Ali', isActive: true),
      ];
      final counts = ReportService.classStudentCounts(summaries: summaries);

      final bytes = await pdfService.generateStudentReportPDF(
        school: school,
        totalStudents: 1,
        activeStudents: 1,
        months: months,
        classCounts: counts,
        classes: classes,
      );
      expect(bytes.isNotEmpty, isTrue);
    });

    test('generateIncomeSummaryReportPDF produces valid bytes', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final methods = ReportService.paymentMethodBreakdown(months);
      final aging = <String, ({double pkr, int count})>{
        '0-30 days': (pkr: 5000.0, count: 2),
        '30-60 days': (pkr: 2000.0, count: 1),
        '60+ days': (pkr: 0.0, count: 0),
      };

      final bytes = await pdfService.generateIncomeSummaryReportPDF(
        school: school,
        months: months,
        methodBreakdown: methods,
        agingBuckets: aging,
      );
      expect(bytes.isNotEmpty, isTrue);
    });
  });
}
