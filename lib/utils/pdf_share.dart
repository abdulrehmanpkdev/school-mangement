import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

/// Hands a generated PDF to the user. Nothing is ever uploaded.
///  - Android / iOS: the OS share sheet (WhatsApp is in the list).
///  - Windows / desktop: print dialog ("Save as PDF") + a copy in Documents.
///  - Web (testing in Chrome): downloads the file.
class PdfShare {
  PdfShare._();

  static Future<void> share(
    Uint8List bytes,
    String fileName, {
    String? message,
  }) async {
    if (kIsWeb) {
      await Printing.sharePdf(bytes: bytes, filename: fileName);
      return;
    }

    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
      case TargetPlatform.iOS:
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/$fileName');
        await file.writeAsBytes(bytes, flush: true);
        await Share.shareXFiles(
          [XFile(file.path, mimeType: 'application/pdf')],
          text: message,
        );
        break;
      default:
        // Keep a copy in Documents/InstitutionApp, then open the print dialog.
        try {
          final docs = await getApplicationDocumentsDirectory();
          final folder = Directory('${docs.path}${Platform.pathSeparator}InstitutionApp');
          await folder.create(recursive: true);
          await File('${folder.path}${Platform.pathSeparator}$fileName')
              .writeAsBytes(bytes, flush: true);
        } catch (_) {
          // The copy is a convenience; printing below still works.
        }
        await Printing.layoutPdf(onLayout: (_) async => bytes, name: fileName);
    }
  }
}
