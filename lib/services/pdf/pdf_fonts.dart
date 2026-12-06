import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/widgets.dart' as pw;

/// Fonts for the generated PDFs.
///
/// Urdu needs an Arabic-script font. Put Noto Naskh Arabic here:
///   assets/fonts/NotoNaskhArabic-Regular.ttf
/// (free download from fonts.google.com/noto/specimen/Noto+Naskh+Arabic)
/// and declare `assets/fonts/` in pubspec.yaml. Without the file the PDFs
/// still work: the Urdu line is simply left out.
class PdfFonts {
  final pw.Font? urdu;
  const PdfFonts._(this.urdu);

  static PdfFonts? _cache;
  static const String _asset = 'assets/fonts/NotoNaskhArabic-Regular.ttf';

  static Future<PdfFonts> load() async {
    final cached = _cache;
    if (cached != null) return cached;
    pw.Font? urdu;
    try {
      final data = await rootBundle.load(_asset);
      urdu = pw.Font.ttf(data);
    } catch (_) {
      urdu = null;
    }
    return _cache = PdfFonts._(urdu);
  }

  bool get hasUrdu => urdu != null;

  pw.ThemeData get theme => pw.ThemeData.withFont(
        base: pw.Font.helvetica(),
        bold: pw.Font.helveticaBold(),
        fontFallback: urdu == null ? const [] : [urdu!],
      );
}
