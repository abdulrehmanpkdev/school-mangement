import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/exam_model.dart';
import '../../models/result_model.dart';
import '../../models/school_model.dart';
import '../../utils/format_utils.dart';
import '../grading_service.dart';
import 'pdf_fonts.dart';

/// Everything one report card needs.
class ReportCardData {
  final ResultModel result;
  final ExamModel exam;
  final SchoolModel school;
  final String className;
  final String fatherName;
  final double? attendancePercent;
  final int? classSize;

  const ReportCardData({
    required this.result,
    required this.exam,
    required this.school,
    required this.className,
    this.fatherName = '',
    this.attendancePercent,
    this.classSize,
  });
}

/// Report cards (A4) and the result sheet (A4 landscape). Generated on the
/// device and never uploaded. Urdu text appears only when the font asset
/// assets/fonts/NotoNaskhArabic-Regular.ttf is present.
class ResultPdfService {
  static const PdfColor _green = PdfColor.fromInt(0xFF1B5E20);
  static const PdfColor _red = PdfColor.fromInt(0xFFC62828);
  static const PdfColor _grey = PdfColor.fromInt(0xFF616161);

  static String _num(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  Future<Uint8List> generateReportCardPDF(ReportCardData data) =>
      generateReportCardsPDF([data]);

  Future<Uint8List> generateReportCardsPDF(List<ReportCardData> cards) async {
    final fonts = await PdfFonts.load();
    final doc = pw.Document(
      theme: fonts.theme,
      title: 'Report card',
      author: cards.isEmpty ? '' : cards.first.school.name,
    );
    for (final d in cards) {
      doc.addPage(_cardPage(d, fonts));
    }
    return doc.save();
  }

  // -----------------------------------------------------------------------
  // One report card page
  // -----------------------------------------------------------------------
  pw.Page _cardPage(ReportCardData d, PdfFonts fonts) {
    final r = d.result;
    final scale = GradingService.scaleFor(d.school, examSystem: d.exam.gradingSystem);
    final school = d.school;

    pw.Widget infoCell(String label, String value) => pw.Expanded(
          child: pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 2),
            child: pw.Row(children: [
              pw.Text('$label: ', style: const pw.TextStyle(fontSize: 10, color: _grey)),
              pw.Expanded(
                child: pw.Text(value,
                    style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
              ),
            ]),
          ),
        );

    pw.Widget summaryBox(String label, String value, {PdfColor? color}) => pw.Expanded(
          child: pw.Container(
            margin: const pw.EdgeInsets.symmetric(horizontal: 2),
            padding: const pw.EdgeInsets.symmetric(vertical: 6),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey500, width: 0.6),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Column(children: [
              pw.Text(label, style: const pw.TextStyle(fontSize: 8, color: _grey)),
              pw.SizedBox(height: 2),
              pw.Text(value,
                  style: pw.TextStyle(
                      fontSize: 13, fontWeight: pw.FontWeight.bold, color: color)),
            ]),
          ),
        );

    final rows = <List<String>>[];
    for (final s in d.exam.subjects) {
      final got = r.marks[s.name] ?? 0;
      final pct = s.maxMarks <= 0 ? 0.0 : got / s.maxMarks * 100;
      rows.add([
        s.name,
        _num(s.maxMarks),
        _num(s.passMarks),
        _num(got),
        GradingService.calculateGrade(pct, scale),
        got + 0.0001 >= s.passMarks ? 'Pass' : 'Fail',
      ]);
    }
    rows.add([
      'TOTAL',
      _num(r.totalMax),
      '',
      _num(r.total),
      r.grade,
      r.passed ? 'Pass' : 'Fail',
    ]);

    final position = r.position == null
        ? '-'
        : (d.classSize != null ? '${r.position} / ${d.classSize}' : '${r.position}');

    return pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(30),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Text(school.name,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: _green)),
          if (school.address.isNotEmpty || school.city.isNotEmpty)
            pw.Text([school.address, school.city].where((e) => e.isNotEmpty).join(', '),
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(fontSize: 10, color: _grey)),
          if (school.phone.isNotEmpty)
            pw.Text('Phone: ${school.phone}',
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(fontSize: 10, color: _grey)),
          pw.SizedBox(height: 6),
          pw.Divider(color: _green, thickness: 1.5),
          pw.Center(
            child: pw.Text('REPORT CARD',
                style: pw.TextStyle(
                    fontSize: 16, fontWeight: pw.FontWeight.bold, letterSpacing: 2)),
          ),
          if (fonts.hasUrdu)
            pw.Center(
              child: pw.Text('رپورٹ کارڈ',
                  textDirection: pw.TextDirection.rtl,
                  style: pw.TextStyle(font: fonts.urdu, fontSize: 15, color: _green)),
            ),
          pw.SizedBox(height: 10),
          pw.Row(children: [
            infoCell('Student', r.studentName),
            infoCell('Roll no.', r.rollNumber),
          ]),
          pw.Row(children: [
            infoCell('Father', d.fatherName.isEmpty ? '-' : d.fatherName),
            infoCell('Class', d.className),
          ]),
          pw.Row(children: [
            infoCell('Exam', d.exam.name),
            infoCell('Academic year', d.exam.academicYear),
          ]),
          pw.Row(children: [
            infoCell('Exam date', Fmt.date(d.exam.examDate)),
            infoCell('Printed on', Fmt.date(DateTime.now())),
          ]),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            headers: const ['Subject', 'Max', 'Pass', 'Obtained', 'Grade', 'Result'],
            data: rows,
            headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 10),
            headerDecoration: const pw.BoxDecoration(color: _green),
            cellStyle: const pw.TextStyle(fontSize: 10.5),
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.center,
              2: pw.Alignment.center,
              3: pw.Alignment.center,
              4: pw.Alignment.center,
              5: pw.Alignment.center,
            },
            border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.6),
            oddRowDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF5F5F5)),
          ),
          pw.SizedBox(height: 10),
          pw.Row(children: [
            summaryBox('Percentage', '${r.percentage.toStringAsFixed(1)}%'),
            summaryBox('Grade', r.grade),
            summaryBox('Position', position),
            summaryBox('Result', r.passed ? 'PASS' : 'FAIL',
                color: r.passed ? _green : _red),
            if (d.attendancePercent != null)
              summaryBox('Attendance', '${d.attendancePercent!.toStringAsFixed(0)}%'),
          ]),
          pw.SizedBox(height: 10),
          pw.Container(
            height: 54,
            padding: const pw.EdgeInsets.all(6),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey500, width: 0.6),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('Teacher remarks',
                    style: const pw.TextStyle(fontSize: 8, color: _grey)),
                pw.SizedBox(height: 2),
                pw.Text(r.remarks.isEmpty ? '' : r.remarks,
                    style: const pw.TextStyle(fontSize: 10)),
              ],
            ),
          ),
          pw.Spacer(),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              _signature('Class teacher'),
              _signature('Principal'),
              _signature('Parent / Guardian'),
              pw.Container(
                width: 70,
                height: 70,
                alignment: pw.Alignment.center,
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey500, width: 0.6),
                  shape: pw.BoxShape.circle,
                ),
                child: pw.Text('Stamp',
                    style: const pw.TextStyle(fontSize: 8, color: _grey)),
              ),
            ],
          ),
          pw.SizedBox(height: 10),
          pw.Divider(color: PdfColors.grey400),
          pw.Text('Grading scale: ${GradingService.describe(scale)}',
              style: const pw.TextStyle(fontSize: 8, color: _grey)),
        ],
      ),
    );
  }

  pw.Widget _signature(String label) => pw.Expanded(
        child: pw.Padding(
          padding: const pw.EdgeInsets.only(right: 14),
          child: pw.Column(children: [
            pw.Container(height: 0.8, color: PdfColors.grey700),
            pw.SizedBox(height: 2),
            pw.Text(label, style: const pw.TextStyle(fontSize: 8, color: _grey)),
          ]),
        ),
      );

  // -----------------------------------------------------------------------
  // Result sheet (whole class)
  // -----------------------------------------------------------------------
  Future<Uint8List> generateResultSheetPDF({
    required ExamModel exam,
    required SchoolModel school,
    required String className,
    required List<ResultModel> results,
  }) async {
    final fonts = await PdfFonts.load();
    final doc = pw.Document(theme: fonts.theme, title: 'Result sheet', author: school.name);

    final sorted = [...results]..sort((a, b) {
        final pa = a.position;
        final pb = b.position;
        if (pa != null && pb != null && pa != pb) return pa.compareTo(pb);
        final x = int.tryParse(a.rollNumber);
        final y = int.tryParse(b.rollNumber);
        if (x != null && y != null) return x.compareTo(y);
        return a.rollNumber.compareTo(b.rollNumber);
      });

    final headers = [
      'Roll',
      'Name',
      ...exam.subjects.map((s) => s.name),
      'Total',
      '%',
      'Grade',
      'Pos',
    ];
    final data = [
      for (final r in sorted)
        [
          r.rollNumber,
          r.studentName,
          ...exam.subjects.map((s) => _num(r.marks[s.name] ?? 0)),
          _num(r.total),
          r.percentage.toStringAsFixed(1),
          r.passed ? r.grade : '${r.grade} (F)',
          r.position?.toString() ?? '-',
        ],
    ];

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(28),
        header: (c) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Text(school.name,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                    fontSize: 16, fontWeight: pw.FontWeight.bold, color: _green)),
            pw.Text(
              'RESULT SHEET  -  ${exam.name}  -  $className  -  ${exam.academicYear}',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
            ),
            pw.Text('Max marks: ${_num(exam.totalMax)}',
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(fontSize: 9, color: _grey)),
            pw.SizedBox(height: 4),
            pw.Divider(color: _green, thickness: 1),
          ],
        ),
        footer: (c) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
              'Printed ${Fmt.date(DateTime.now())}  -  Page ${c.pageNumber}/${c.pagesCount}',
              style: const pw.TextStyle(fontSize: 8, color: _grey)),
        ),
        build: (c) => [
          pw.TableHelper.fromTextArray(
            headers: headers,
            data: data,
            headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8.5),
            headerDecoration: const pw.BoxDecoration(color: _green),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellAlignment: pw.Alignment.center,
            cellAlignments: {1: pw.Alignment.centerLeft},
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          ),
        ],
      ),
    );
    return doc.save();
  }
}
