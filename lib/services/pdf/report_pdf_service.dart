import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/class_model.dart';
import '../../models/school_model.dart';
import '../../models/stats_monthly_model.dart';
import '../../models/student_summary_model.dart';
import '../../utils/format_utils.dart';
import 'pdf_fonts.dart';

/// PDF generator for all Module 8 Reports:
/// 1. Monthly Fee Report
/// 2. Attendance Report
/// 3. Student Report
/// 4. Income Summary
class ReportPdfService {
  static const PdfColor _primary = PdfColor.fromInt(0xFF1B5E20);
  static const PdfColor _grey = PdfColor.fromInt(0xFF616161);
  static const PdfColor _lightGrey = PdfColor.fromInt(0xFFEEEEEE);
  static const PdfColor _warning = PdfColor.fromInt(0xFFE65100);

  static pw.Widget _buildHeader(SchoolModel school, String reportTitle, String subtitle) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Text(
          school.name,
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(
            fontSize: 18,
            fontWeight: pw.FontWeight.bold,
            color: _primary,
          ),
        ),
        if (school.address.isNotEmpty || school.city.isNotEmpty)
          pw.Text(
            [school.address, school.city].where((e) => e.isNotEmpty).join(', '),
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(fontSize: 10, color: _grey),
          ),
        if (school.phone.isNotEmpty)
          pw.Text(
            'Phone: ${school.phone}',
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(fontSize: 9, color: _grey),
          ),
        pw.SizedBox(height: 6),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 8),
          decoration: const pw.BoxDecoration(color: _primary),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                reportTitle.toUpperCase(),
                style: pw.TextStyle(
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.white,
                ),
              ),
              pw.Text(
                subtitle,
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.white),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 10),
      ],
    );
  }

  static pw.Widget _buildFooter(SchoolModel school) {
    final now = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());
    return pw.Column(
      children: [
        pw.Divider(color: _grey, thickness: 0.5),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'Generated on $now',
              style: const pw.TextStyle(fontSize: 8, color: _grey),
            ),
            pw.Text(
              school.name,
              style: const pw.TextStyle(fontSize: 8, color: _grey),
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 1. MONTHLY FEE REPORT
  // ---------------------------------------------------------------------------
  Future<Uint8List> generateMonthlyFeeReportPDF({
    required SchoolModel school,
    required List<StatsMonthlyModel> months,
    required List<ClassModel> classes,
  }) async {
    final fonts = await PdfFonts.load();
    final doc = pw.Document(theme: fonts.theme, title: 'Monthly Fee Report');

    final totalExpected = months.fold<double>(0, (a, b) => a + b.expected);
    final totalCollected = months.fold<double>(0, (a, b) => a + b.collected);
    final overallRate = totalExpected > 0 ? (totalCollected / totalExpected) * 100 : 0.0;

    // Aggregate class totals
    final classExpected = <String, double>{};
    final classCollected = <String, double>{};
    for (final m in months) {
      for (final entry in m.byClass.entries) {
        final cid = entry.key;
        classExpected[cid] = (classExpected[cid] ?? 0) + (entry.value['expected'] ?? 0);
        classCollected[cid] = (classCollected[cid] ?? 0) + (entry.value['collected'] ?? 0);
      }
    }

    final classMap = {for (final c in classes) c.id: c.name};

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        header: (_) => _buildHeader(
          school,
          'Monthly Fee Report',
          months.isNotEmpty ? '${months.first.monthKey} to ${months.last.monthKey}' : 'Last 12 Months',
        ),
        footer: (_) => _buildFooter(school),
        build: (context) => [
          // KPI Summary Cards
          pw.Row(
            children: [
              pw.Expanded(
                child: _kpiCard('Expected Total', Fmt.pkr(totalExpected), _primary),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                child: _kpiCard('Collected Total', Fmt.pkr(totalCollected), PdfColor.fromInt(0xFF2E7D32)),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                child: _kpiCard('Collection Rate', '${overallRate.toStringAsFixed(1)}%', PdfColor.fromInt(0xFF0277BD)),
              ),
            ],
          ),
          pw.SizedBox(height: 16),

          // Monthly Breakdown Table
          pw.Text('Monthly Breakdown', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: _primary),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellAlignment: pw.Alignment.centerLeft,
            headers: ['Month', 'Expected (PKR)', 'Collected (PKR)', 'Collection %'],
            data: months.map((m) {
              final rate = m.expected > 0 ? (m.collected / m.expected * 100).toStringAsFixed(1) : '0.0';
              return [
                Fmt.monthLabel(m.monthKey),
                Fmt.pkr(m.expected),
                Fmt.pkr(m.collected),
                '$rate%',
              ];
            }).toList(),
          ),
          pw.SizedBox(height: 16),

          // Class-wise Table
          if (classExpected.isNotEmpty) ...[
            pw.Text('Class-wise Breakdown', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: PdfColors.white),
              headerDecoration: const pw.BoxDecoration(color: _primary),
              cellStyle: const pw.TextStyle(fontSize: 8),
              headers: ['Class', 'Expected (PKR)', 'Collected (PKR)', 'Collection %'],
              data: classExpected.entries.map((e) {
                final cName = classMap[e.key] ?? e.key;
                final exp = e.value;
                final col = classCollected[e.key] ?? 0;
                final rate = exp > 0 ? (col / exp * 100).toStringAsFixed(1) : '0.0';
                return [cName, Fmt.pkr(exp), Fmt.pkr(col), '$rate%'];
              }).toList(),
            ),
          ],
        ],
      ),
    );

    return doc.save();
  }

  // ---------------------------------------------------------------------------
  // 2. ATTENDANCE REPORT
  // ---------------------------------------------------------------------------
  Future<Uint8List> generateAttendanceReportPDF({
    required SchoolModel school,
    required List<ClassModel> classes,
    required Map<String, double> classAverages,
    required List<MapEntry<String, StudentSummaryModel>> belowThreshold,
  }) async {
    final fonts = await PdfFonts.load();
    final doc = pw.Document(theme: fonts.theme, title: 'Attendance Report');

    final classMap = {for (final c in classes) c.id: c.name};
    final avgPct = classAverages.isNotEmpty
        ? classAverages.values.fold<double>(0, (a, b) => a + b) / classAverages.length
        : 0.0;

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        header: (_) => _buildHeader(school, 'Attendance Report', 'Overall & Class Summary'),
        footer: (_) => _buildFooter(school),
        build: (context) => [
          // KPI
          pw.Row(
            children: [
              pw.Expanded(
                child: _kpiCard('Total Classes', '${classes.length}', _primary),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                child: _kpiCard('Average Attendance', '${avgPct.toStringAsFixed(1)}%', PdfColor.fromInt(0xFF2E7D32)),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                child: _kpiCard('Students Below 75%', '${belowThreshold.length}', _warning),
              ),
            ],
          ),
          pw.SizedBox(height: 16),

          // Class Average Table
          pw.Text('Class Attendance Averages', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: _primary),
            cellStyle: const pw.TextStyle(fontSize: 8),
            headers: ['Class', 'Working Days', 'Students', 'Attendance %'],
            data: classes.map((c) {
              final pct = classAverages[c.id] ?? 0;
              return [
                c.name,
                '${c.workingDays}',
                '${c.studentCount}',
                '${pct.toStringAsFixed(1)}%',
              ];
            }).toList(),
          ),
          pw.SizedBox(height: 16),

          // Warnings List
          if (belowThreshold.isNotEmpty) ...[
            pw.Text('Attendance Warning List (< 75%)',
                style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: _warning)),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: PdfColors.white),
              headerDecoration: const pw.BoxDecoration(color: _warning),
              cellStyle: const pw.TextStyle(fontSize: 8),
              headers: ['Roll #', 'Student Name', 'Class', 'Attendance %', 'Absent Days', 'Leave Days'],
              data: belowThreshold.map((e) {
                final s = e.value;
                final cName = classMap[e.key] ?? e.key;
                final c = classes.firstWhere((cl) => cl.id == e.key, orElse: () => ClassModel(id: '', name: cName));
                final pct = s.attendancePercent(c.workingDays);
                return [
                  s.rollNumber,
                  s.studentName,
                  cName,
                  '${pct.toStringAsFixed(1)}%',
                  '${s.absentDays}',
                  '${s.leaveDays}',
                ];
              }).toList(),
            ),
          ],
        ],
      ),
    );

    return doc.save();
  }

  // ---------------------------------------------------------------------------
  // 3. STUDENT REPORT
  // ---------------------------------------------------------------------------
  Future<Uint8List> generateStudentReportPDF({
    required SchoolModel school,
    required int totalStudents,
    required int activeStudents,
    required List<StatsMonthlyModel> months,
    required Map<String, int> classCounts,
    required List<ClassModel> classes,
  }) async {
    final fonts = await PdfFonts.load();
    final doc = pw.Document(theme: fonts.theme, title: 'Student Report');

    final classMap = {for (final c in classes) c.id: c.name};

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        header: (_) => _buildHeader(school, 'Student Demographics & Movement', 'Enrollment & Trends'),
        footer: (_) => _buildFooter(school),
        build: (context) => [
          // KPI
          pw.Row(
            children: [
              pw.Expanded(
                child: _kpiCard('Total Students', '$totalStudents', _primary),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                child: _kpiCard('Active Students', '$activeStudents', PdfColor.fromInt(0xFF2E7D32)),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                child: _kpiCard('Classes', '${classes.length}', PdfColor.fromInt(0xFF0277BD)),
              ),
            ],
          ),
          pw.SizedBox(height: 16),

          // Monthly Movement Table
          pw.Text('Monthly Student Movement (Joined & Left)',
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: _primary),
            cellStyle: const pw.TextStyle(fontSize: 8),
            headers: ['Month', 'Joined (New)', 'Left', 'Net Change'],
            data: months.map((m) {
              final net = m.newStudents - m.leftStudents;
              final netStr = net >= 0 ? '+$net' : '$net';
              return [
                Fmt.monthLabel(m.monthKey),
                '${m.newStudents}',
                '${m.leftStudents}',
                netStr,
              ];
            }).toList(),
          ),
          pw.SizedBox(height: 16),

          // Class Distribution Table
          pw.Text('Class Distribution', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: _primary),
            cellStyle: const pw.TextStyle(fontSize: 8),
            headers: ['Class', 'Active Students', '% of Total'],
            data: classCounts.entries.map((e) {
              final cName = classMap[e.key] ?? e.key;
              final count = e.value;
              final pct = activeStudents > 0 ? (count / activeStudents * 100).toStringAsFixed(1) : '0.0';
              return [cName, '$count', '$pct%'];
            }).toList(),
          ),
        ],
      ),
    );

    return doc.save();
  }

  // ---------------------------------------------------------------------------
  // 4. INCOME SUMMARY
  // ---------------------------------------------------------------------------
  Future<Uint8List> generateIncomeSummaryReportPDF({
    required SchoolModel school,
    required List<StatsMonthlyModel> months,
    required Map<String, double> methodBreakdown,
    required Map<String, ({double pkr, int count})> agingBuckets,
  }) async {
    final fonts = await PdfFonts.load();
    final doc = pw.Document(theme: fonts.theme, title: 'Income & Expense Summary');

    final totalCollected = months.fold<double>(0, (a, b) => a + b.collected);
    final totalExpected = months.fold<double>(0, (a, b) => a + b.expected);
    final totalSalaries = months.fold<double>(0, (a, b) => a + b.salariesPaid);
    final netIncome = totalCollected - totalSalaries;

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        header: (_) => _buildHeader(school, 'Income Summary Report', 'Revenue, Salaries & Outstanding Aging'),
        footer: (_) => _buildFooter(school),
        build: (context) => [
          // KPI
          pw.Row(
            children: [
              pw.Expanded(
                child: _kpiCard('Fee Revenue', Fmt.pkr(totalCollected), PdfColor.fromInt(0xFF2E7D32)),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                child: _kpiCard('Salaries Paid', Fmt.pkr(totalSalaries), _warning),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                child: _kpiCard('Net Operating Income', Fmt.pkr(netIncome), _primary),
              ),
            ],
          ),
          pw.SizedBox(height: 16),

          // Monthly Trend Table
          pw.Text('Monthly Revenue vs Salaries', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: _primary),
            cellStyle: const pw.TextStyle(fontSize: 8),
            headers: ['Month', 'Expected (PKR)', 'Collected (PKR)', 'Salaries Paid (PKR)', 'Net (PKR)'],
            data: months.map((m) {
              final net = m.collected - m.salariesPaid;
              return [
                Fmt.monthLabel(m.monthKey),
                Fmt.pkr(m.expected),
                Fmt.pkr(m.collected),
                Fmt.pkr(m.salariesPaid),
                Fmt.pkr(net),
              ];
            }).toList(),
          ),
          pw.SizedBox(height: 16),

          // Payment Method Breakdown Table
          pw.Text('Payment Methods Breakdown', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: _primary),
            cellStyle: const pw.TextStyle(fontSize: 8),
            headers: ['Payment Method', 'Share %'],
            data: methodBreakdown.entries.map((e) {
              final name = e.key == 'cash'
                  ? 'Cash'
                  : e.key == 'jazzcash'
                      ? 'JazzCash'
                      : e.key == 'easypaisa'
                          ? 'Easypaisa'
                          : 'Bank Transfer';
              return [name, '${e.value.toStringAsFixed(1)}%'];
            }).toList(),
          ),
          pw.SizedBox(height: 16),

          // Aging Buckets Table
          pw.Text('Outstanding Fees Aging', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: _primary),
            cellStyle: const pw.TextStyle(fontSize: 8),
            headers: ['Aging Bucket', 'Unpaid Amount (PKR)', 'Unpaid Invoices'],
            data: agingBuckets.entries.map((e) {
              return [
                e.key,
                Fmt.pkr(e.value.pkr),
                '${e.value.count}',
              ];
            }).toList(),
          ),
        ],
      ),
    );

    return doc.save();
  }

  static pw.Widget _kpiCard(String label, String value, PdfColor color) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: color, width: 1),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
        color: _lightGrey,
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 8, color: _grey)),
          pw.SizedBox(height: 4),
          pw.Text(
            value,
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: color),
          ),
        ],
      ),
    );
  }
}
