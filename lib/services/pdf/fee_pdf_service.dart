import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/fee_model.dart';
import '../../models/school_model.dart';
import '../../utils/format_utils.dart';
import 'pdf_fonts.dart';

/// Fee receipt (A5) and fee statement (A4) PDFs. Generated on the device;
/// nothing is uploaded anywhere. The text is English plus one Urdu
/// thank-you line (only when the Urdu font asset is present).
class FeePdfService {
  static const PdfColor _green = PdfColor.fromInt(0xFF1B5E20);
  static const PdfColor _grey = PdfColor.fromInt(0xFF616161);

  String _statusText(FeeModel f) {
    if (f.isFullyPaid) return 'Paid';
    return f.amountPaid > 0 ? 'Partial' : 'Unpaid';
  }

  pw.Widget _row(String label, String value, {bool bold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 3),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 10, color: _grey)),
          pw.Text(value,
              style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        ],
      ),
    );
  }

  pw.Widget _header(SchoolModel school) {
    return pw.Column(
      children: [
        pw.Text(school.name,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
                fontSize: 17, fontWeight: pw.FontWeight.bold, color: _green)),
        if (school.address.isNotEmpty || school.city.isNotEmpty)
          pw.Text([school.address, school.city].where((e) => e.isNotEmpty).join(', '),
              textAlign: pw.TextAlign.center,
              style: const pw.TextStyle(fontSize: 9, color: _grey)),
        if (school.phone.isNotEmpty)
          pw.Text('Phone: ${school.phone}',
              style: const pw.TextStyle(fontSize: 9, color: _grey)),
        pw.SizedBox(height: 6),
        pw.Divider(color: _green, thickness: 1.2),
      ],
    );
  }

  // -----------------------------------------------------------------------
  // Receipt
  // -----------------------------------------------------------------------
  Future<Uint8List> generateReceiptPDF({
    required FeeModel fee,
    required String className,
    required SchoolModel school,
    int? paymentIndex,
  }) async {
    final fonts = await PdfFonts.load();
    final doc = pw.Document(
      theme: fonts.theme,
      title: 'Fee receipt',
      author: school.name,
    );

    FeePayment? payment;
    if (fee.payments.isNotEmpty) {
      final i = (paymentIndex != null &&
              paymentIndex >= 0 &&
              paymentIndex < fee.payments.length)
          ? paymentIndex
          : fee.payments.length - 1;
      payment = fee.payments[i];
    }
    final month = Fmt.monthLabel(fee.month);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a5,
        margin: const pw.EdgeInsets.all(26),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            _header(school),
            pw.SizedBox(height: 4),
            pw.Center(
              child: pw.Text('FEE RECEIPT',
                  style: pw.TextStyle(
                      fontSize: 14, fontWeight: pw.FontWeight.bold, letterSpacing: 1.5)),
            ),
            pw.SizedBox(height: 8),
            _row('Receipt no.', payment?.receiptNumber ?? fee.receiptNumber ?? '-',
                bold: true),
            _row('Date', Fmt.date(payment?.date ?? fee.paidAt ?? DateTime.now())),
            pw.Divider(color: PdfColors.grey400),
            _row('Student', fee.studentName, bold: true),
            _row('Class', className.isEmpty ? '-' : className),
            _row('Roll number', fee.rollNumber.isEmpty ? '-' : fee.rollNumber),
            if (fee.fatherName.isNotEmpty) _row('Father', fee.fatherName),
            _row('Fee month', month),
            pw.Divider(color: PdfColors.grey400),
            _row('Monthly fee', Fmt.pkr(fee.amountDue)),
            _row('Amount paid (this receipt)', Fmt.pkr(payment?.amount ?? fee.amountPaid),
                bold: true),
            _row('Total paid for the month', Fmt.pkr(fee.amountPaid)),
            _row('Balance', Fmt.pkr(fee.balance), bold: true),
            _row('Payment method', payment?.method ?? fee.paymentMethod ?? '-'),
            if (payment != null && payment.notes.isNotEmpty)
              _row('Notes', payment.notes),
            pw.Spacer(),
            pw.Center(
              child: pw.Text('Thank you for your payment.',
                  style: const pw.TextStyle(fontSize: 10, color: _grey)),
            ),
            if (fonts.hasUrdu)
              pw.Center(
                child: pw.Text(
                  'آپ کا شکریہ',
                  textDirection: pw.TextDirection.rtl,
                  style: pw.TextStyle(font: fonts.urdu, fontSize: 14, color: _green),
                ),
              ),
            pw.SizedBox(height: 14),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.end,
              children: [
                pw.Column(children: [
                  pw.Container(width: 110, height: 0.8, color: PdfColors.grey700),
                  pw.SizedBox(height: 2),
                  pw.Text('Authorized signature',
                      style: const pw.TextStyle(fontSize: 8, color: _grey)),
                ]),
              ],
            ),
          ],
        ),
      ),
    );
    return doc.save();
  }

  // -----------------------------------------------------------------------
  // Statement (all months of a period)
  // -----------------------------------------------------------------------
  Future<Uint8List> generateStatementPDF({
    required String studentName,
    required String className,
    required String rollNumber,
    required String periodLabel,
    required List<FeeModel> fees,
    required SchoolModel school,
  }) async {
    final fonts = await PdfFonts.load();
    final doc = pw.Document(
      theme: fonts.theme,
      title: 'Fee statement',
      author: school.name,
    );

    final sorted = [...fees]..sort((a, b) => a.month.compareTo(b.month));
    final totalDue = sorted.fold<double>(0, (s, f) => s + f.amountDue);
    final totalPaid = sorted.fold<double>(0, (s, f) => s + f.amountPaid);
    final totalBalance = sorted.fold<double>(0, (s, f) => s + f.balance);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        header: (context) => _header(school),
        footer: (context) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text('Page ${context.pageNumber} of ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 8, color: _grey)),
        ),
        build: (context) => [
          pw.SizedBox(height: 6),
          pw.Center(
            child: pw.Text('FEE STATEMENT',
                style: pw.TextStyle(
                    fontSize: 15, fontWeight: pw.FontWeight.bold, letterSpacing: 1.5)),
          ),
          pw.SizedBox(height: 8),
          _row('Student', studentName, bold: true),
          _row('Class', className.isEmpty ? '-' : className),
          _row('Roll number', rollNumber.isEmpty ? '-' : rollNumber),
          _row('Period', periodLabel),
          _row('Printed on', Fmt.date(DateTime.now())),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            headers: const ['Month', 'Due', 'Paid', 'Balance', 'Status'],
            data: [
              for (final f in sorted)
                [
                  Fmt.monthLabel(f.month),
                  Fmt.pkr(f.amountDue),
                  Fmt.pkr(f.amountPaid),
                  Fmt.pkr(f.balance),
                  _statusText(f),
                ],
              ['TOTAL', Fmt.pkr(totalDue), Fmt.pkr(totalPaid), Fmt.pkr(totalBalance), ''],
            ],
            headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 10),
            headerDecoration: const pw.BoxDecoration(color: _green),
            cellStyle: const pw.TextStyle(fontSize: 10),
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerRight,
              2: pw.Alignment.centerRight,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.center,
            },
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            rowDecoration: const pw.BoxDecoration(),
          ),
        ],
      ),
    );
    return doc.save();
  }
}
