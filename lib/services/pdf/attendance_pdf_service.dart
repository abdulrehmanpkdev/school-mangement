import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/attendance_model.dart';
import '../../models/school_model.dart';
import '../../models/student_summary_model.dart';
import '../../utils/format_utils.dart';
import 'pdf_fonts.dart';

/// Monthly attendance PDFs (generated on the device, never uploaded).
class AttendancePdfService {
  static const PdfColor _green = PdfColor.fromInt(0xFF1B5E20);
  static const PdfColor _grey = PdfColor.fromInt(0xFF616161);

  pw.Widget _header(SchoolModel school, String title, String subtitle) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Text(school.name,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
                fontSize: 16, fontWeight: pw.FontWeight.bold, color: _green)),
        pw.SizedBox(height: 2),
        pw.Text(title,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
        pw.Text(subtitle,
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(fontSize: 10, color: _grey)),
        pw.SizedBox(height: 4),
        pw.Divider(color: _green, thickness: 1.2),
      ],
    );
  }

  /// One class, one month: present / absent / leave days per student and %.
  Future<Uint8List> generateClassMonthPDF({
    required SchoolModel school,
    required String className,
    required String monthLabel,
    required List<StudentSummaryModel> students,
    required List<AttendanceModel> sheets,
  }) async {
    final fonts = await PdfFonts.load();
    final doc = pw.Document(theme: fonts.theme, title: 'Attendance report', author: school.name);

    // Working days of the month = sheets that are not a whole-class holiday.
    final workingSheets = sheets.where((s) => !s.isHoliday).toList();
    final rows = <List<String>>[];
    final sorted = [...students]..sort((a, b) {
        final x = int.tryParse(a.rollNumber);
        final y = int.tryParse(b.rollNumber);
        if (x != null && y != null) return x.compareTo(y);
        return a.rollNumber.compareTo(b.rollNumber);
      });
    for (final s in sorted) {
      var p = 0, a = 0, l = 0;
      for (final sheet in workingSheets) {
        switch (sheet.records[s.studentId]) {
          case AttendanceStatus.absent:
            a++;
            break;
          case AttendanceStatus.leave:
            l++;
            break;
          case AttendanceStatus.present:
            p++;
            break;
          default:
            break;
        }
      }
      final total = p + a + l;
      final pct = total == 0 ? '-' : '${((p / total) * 100).toStringAsFixed(0)}%';
      rows.add([s.rollNumber, s.studentName, '$p', '$a', '$l', pct]);
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        header: (c) => _header(
          school,
          'ATTENDANCE REPORT',
          '$className  -  $monthLabel  -  ${workingSheets.length} working days',
        ),
        footer: (c) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text('Printed ${Fmt.date(DateTime.now())}  -  Page ${c.pageNumber}/${c.pagesCount}',
              style: const pw.TextStyle(fontSize: 8, color: _grey)),
        ),
        build: (c) => [
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headers: const ['Roll', 'Student', 'Present', 'Absent', 'Leave', '%'],
            data: rows,
            headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 10),
            headerDecoration: const pw.BoxDecoration(color: _green),
            cellStyle: const pw.TextStyle(fontSize: 10),
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.center,
              3: pw.Alignment.center,
              4: pw.Alignment.center,
              5: pw.Alignment.center,
            },
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          ),
        ],
      ),
    );
    return doc.save();
  }

  /// One student, one month: every school day with P / A / L / H.
  Future<Uint8List> generateStudentMonthPDF({
    required SchoolModel school,
    required String studentName,
    required String rollNumber,
    required String className,
    required String studentId,
    required String monthLabel,
    required List<AttendanceModel> sheets,
  }) async {
    final fonts = await PdfFonts.load();
    final doc = pw.Document(theme: fonts.theme, title: 'Attendance', author: school.name);

    String label(String? s) {
      switch (s) {
        case AttendanceStatus.present:
          return 'Present';
        case AttendanceStatus.absent:
          return 'Absent';
        case AttendanceStatus.leave:
          return 'Leave';
        case AttendanceStatus.holiday:
          return 'Holiday';
        default:
          return '-';
      }
    }

    var p = 0, a = 0, l = 0;
    final rows = <List<String>>[];
    for (final sheet in sheets) {
      final s = sheet.records[studentId];
      if (s == AttendanceStatus.present) p++;
      if (s == AttendanceStatus.absent) a++;
      if (s == AttendanceStatus.leave) l++;
      rows.add([Fmt.isoDate(sheet.date), label(s)]);
    }
    final total = p + a + l;
    final pct = total == 0 ? '-' : '${((p / total) * 100).toStringAsFixed(0)}%';

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a5,
        margin: const pw.EdgeInsets.all(28),
        header: (c) => _header(
          school,
          'ATTENDANCE',
          '$studentName  -  $className  -  Roll $rollNumber  -  $monthLabel',
        ),
        build: (c) => [
          pw.SizedBox(height: 6),
          pw.Text('Present $p   Absent $a   Leave $l   Attendance $pct',
              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headers: const ['Date', 'Status'],
            data: rows,
            headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 10),
            headerDecoration: const pw.BoxDecoration(color: _green),
            cellStyle: const pw.TextStyle(fontSize: 10),
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          ),
        ],
      ),
    );
    return doc.save();
  }
}
