import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Data netral untuk dokumen rekap PDF — diisi dari DTO API atau seed demo,
/// sehingga pembangun PDF tidak pernah menghitung ulang NA/huruf.
class RekapNilaiRow {
  const RekapNilaiRow({
    required this.npm,
    required this.nama,
    this.tugas,
    this.uts,
    this.uas,
    this.na,
    this.huruf,
  });
  final String npm;
  final String nama;
  final double? tugas;
  final double? uts;
  final double? uas;
  final double? na;
  final String? huruf;
}

class RekapNilaiData {
  const RekapNilaiData({
    required this.kodeKelas,
    required this.namaMk,
    required this.sks,
    required this.dosen,
    required this.status,
    required this.rows,
    this.periode,
  });
  final String kodeKelas;
  final String namaMk;
  final int sks;
  final String dosen;
  final String status;
  final List<RekapNilaiRow> rows;
  final String? periode;
}

class RekapPresensiRow {
  const RekapPresensiRow({
    required this.npm,
    required this.nama,
    required this.hadir,
    required this.izin,
    required this.sakit,
    required this.alpha,
    required this.dispensasi,
    required this.total,
    required this.persentase,
  });
  final String npm;
  final String nama;
  final int hadir;
  final int izin;
  final int sakit;
  final int alpha;
  final int dispensasi;
  final int total;
  final double persentase;
}

class RekapPresensiData {
  const RekapPresensiData({
    required this.kodeKelas,
    required this.namaMk,
    required this.dosen,
    required this.pertemuan,
    required this.rows,
    this.periode,
  });
  final String kodeKelas;
  final String namaMk;
  final String dosen;
  final int pertemuan;
  final List<RekapPresensiRow> rows;
  final String? periode;
}

String _safe(String value) =>
    value.replaceAll(RegExp(r'[^\x20-\x7E]'), '?');

String _fmtDate(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}-${two(d.month)}-${d.year} ${two(d.hour)}:${two(d.minute)}';
}

String _num(double? v) {
  if (v == null) return '-';
  final s = v.toStringAsFixed(2);
  return s.endsWith('.00') ? s.substring(0, s.length - 3) : s;
}

Future<Uint8List> buildRekapNilaiPdf(
  RekapNilaiData data, {
  DateTime? dibuat,
}) async {
  final now = dibuat ?? DateTime.now();
  final finalDoc = data.status == 'FINAL';
  final sorted = [...data.rows]
    ..sort((a, b) => a.nama.toLowerCase().compareTo(b.nama.toLowerCase()));
  final doc = pw.Document();
  final regular = pw.Font.helvetica();
  final bold = pw.Font.helveticaBold();
  final base = pw.TextStyle(font: regular, fontSize: 8.5);
  final small = pw.TextStyle(
    font: regular,
    fontSize: 8,
    color: PdfColors.grey700,
  );
  final rows = <List<String>>[
    for (final r in sorted)
      [
        r.npm,
        r.nama,
        _num(r.tugas),
        _num(r.uts),
        _num(r.uas),
        _num(r.na),
        r.huruf ?? '-',
      ],
  ];
  final headers = [
    'NPM',
    'Nama',
    'Tugas',
    'UTS',
    'UAS',
    'NA',
    'Huruf',
  ];
  final periode = data.periode == null ? '' : ' - ${data.periode}';
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Halaman ${ctx.pageNumber} dari ${ctx.pagesCount}',
          style: small,
        ),
      ),
      build: (_) => [
        pw.Text(
          _safe('REKAP NILAI KELAS ${data.kodeKelas}'),
          style: pw.TextStyle(
            font: bold,
            fontSize: 14,
            color: PdfColors.indigo900,
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          _safe('${data.namaMk} (${data.sks} SKS)$periode'),
          style: pw.TextStyle(font: bold, fontSize: 10),
        ),
        pw.Text(_safe('Dosen: ${data.dosen}'), style: small),
        pw.SizedBox(height: 4),
        pw.Text(
          _safe(
            finalDoc
                ? 'Status: FINAL'
                : 'Status: DRAFT (belum final - bukan dokumen resmi)',
          ),
          style: pw.TextStyle(
            font: bold,
            fontSize: 10,
            color: finalDoc ? PdfColors.green800 : PdfColors.orange800,
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          'Dokumen kerja dosen - bukan dokumen resmi kampus. '
          'Dibuat: ${_fmtDate(now)}.',
          style: small,
        ),
        pw.SizedBox(height: 12),
        if (rows.isEmpty)
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey400),
            ),
            child: pw.Text(
              'Belum ada peserta KRS AKTIF / nilai pada kelas ini.',
              style: base,
            ),
          )
        else
          pw.TableHelper.fromTextArray(
            headers: [headers],
            data: rows,
            headerStyle: pw.TextStyle(
              font: bold,
              fontSize: 9,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColors.indigo700,
            ),
            headerAlignment: pw.Alignment.centerLeft,
            cellStyle: base,
            cellAlignment: pw.Alignment.centerLeft,
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 5,
              vertical: 4,
            ),
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            columnWidths: const {
              0: pw.FlexColumnWidth(1.3),
              1: pw.FlexColumnWidth(3),
              2: pw.FlexColumnWidth(0.8),
              3: pw.FlexColumnWidth(0.8),
              4: pw.FlexColumnWidth(0.8),
              5: pw.FlexColumnWidth(0.9),
              6: pw.FlexColumnWidth(0.8),
            },
          ),
        pw.SizedBox(height: 10),
        pw.Text(
          'Sumber: data nilai tersimpan portal dosen saat unduh. '
          'NA, huruf, dan bobot dihitung server, tidak dihitung ulang di sini.',
          style: small,
        ),
      ],
    ),
  );
  return doc.save();
}

Future<Uint8List> buildRekapPresensiPdf(
  RekapPresensiData data, {
  DateTime? dibuat,
}) async {
  final now = dibuat ?? DateTime.now();
  final sorted = [...data.rows]
    ..sort((a, b) => a.nama.toLowerCase().compareTo(b.nama.toLowerCase()));
  final doc = pw.Document();
  final regular = pw.Font.helvetica();
  final bold = pw.Font.helveticaBold();
  final base = pw.TextStyle(font: regular, fontSize: 8.5);
  final small = pw.TextStyle(
    font: regular,
    fontSize: 8,
    color: PdfColors.grey700,
  );
  final rows = <List<String>>[
    for (final r in sorted)
      [
        r.npm,
        r.nama,
        '${r.hadir}',
        '${r.izin}',
        '${r.sakit}',
        '${r.alpha}',
        '${r.dispensasi}',
        '${r.total}',
        '${r.persentase.toStringAsFixed(1)}%',
      ],
  ];
  final headers = [
    'NPM',
    'Nama',
    'H',
    'I',
    'S',
    'A',
    'D',
    'Total',
    '% Hadir',
  ];
  final periode = data.periode == null ? '' : ' - ${data.periode}';
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Halaman ${ctx.pageNumber} dari ${ctx.pagesCount}',
          style: small,
        ),
      ),
      build: (_) => [
        pw.Text(
          _safe('REKAP PRESENSI KELAS ${data.kodeKelas}'),
          style: pw.TextStyle(
            font: bold,
            fontSize: 14,
            color: PdfColors.indigo900,
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          _safe('${data.namaMk}$periode'),
          style: pw.TextStyle(font: bold, fontSize: 10),
        ),
        pw.Text(
          _safe(
            'Dosen: ${data.dosen} - ${data.pertemuan} pertemuan tercatat',
          ),
          style: small,
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          'Status: REKAP PRESENSI (data tersimpan)',
          style: pw.TextStyle(
            font: bold,
            fontSize: 9,
            color: PdfColors.blue800,
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          'Dokumen kerja dosen - bukan dokumen resmi kampus. '
          'Dibuat: ${_fmtDate(now)}.',
          style: small,
        ),
        pw.SizedBox(height: 12),
        if (rows.isEmpty)
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey400),
            ),
            child: pw.Text(
              'Belum ada pertemuan/rekap kehadiran pada kelas ini.',
              style: base,
            ),
          )
        else
          pw.TableHelper.fromTextArray(
            headers: [headers],
            data: rows,
            headerStyle: pw.TextStyle(
              font: bold,
              fontSize: 9,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColors.indigo700,
            ),
            headerAlignment: pw.Alignment.centerLeft,
            cellStyle: base,
            cellAlignment: pw.Alignment.centerLeft,
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 4,
            ),
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            columnWidths: const {
              0: pw.FlexColumnWidth(1.4),
              1: pw.FlexColumnWidth(3),
              2: pw.FlexColumnWidth(0.55),
              3: pw.FlexColumnWidth(0.55),
              4: pw.FlexColumnWidth(0.55),
              5: pw.FlexColumnWidth(0.55),
              6: pw.FlexColumnWidth(0.55),
              7: pw.FlexColumnWidth(0.65),
              8: pw.FlexColumnWidth(0.85),
            },
          ),
        pw.SizedBox(height: 10),
        pw.Text(
          'H=Hadir, I=Izin, S=Sakit, A=Alpha, D=Dispensasi. '
          'Persentase = (Hadir + Dispensasi) / Total pertemuan. '
          'Data diambil dari rekap presensi tersimpan.',
          style: small,
        ),
      ],
    ),
  );
  return doc.save();
}
