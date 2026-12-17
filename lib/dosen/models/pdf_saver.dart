import 'dart:typed_data';

import 'pdf_saver_io.dart'
    if (dart.library.js_interop) 'pdf_saver_web.dart'
    if (dart.library.html) 'pdf_saver_web.dart' as impl;

/// Menyimpan bytes PDF dan mengembalikan lokasi/nama berkas.
///
/// - IO (desktop/mobile): menulis ke folder temp sistem, mengembalikan path.
/// - Web: memicu unduhan browser, mengembalikan nama berkas.
Future<String> savePdfBytes(Uint8List bytes, String filename) =>
    impl.savePdfBytes(bytes, filename);

/// Membersihkan nama berkas dari karakter yang tidak aman.
String pdfFileName(String base) {
  final clean = base
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_')
      .replaceAll(RegExp(r'_+'), '_');
  return clean.isEmpty ? 'rekap.pdf' : '$clean.pdf';
}
