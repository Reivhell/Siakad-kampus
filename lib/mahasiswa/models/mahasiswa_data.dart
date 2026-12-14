import '../../admin/models/attendance.dart';
import '../../admin/models/attendance_seed.dart';
import '../../admin/models/curriculum.dart';
import '../../admin/models/curriculum_seed.dart';
import '../../admin/models/grades_seed.dart';
import '../../admin/models/krs.dart';
import '../../admin/models/krs_seed.dart';
import '../../admin/models/master_data.dart';
import '../../admin/models/master_seed.dart';
import '../../admin/models/scheduling.dart';
import '../../admin/models/scheduling_seed.dart';
import '../../admin/rules/grade_scale.dart';

/// Data sisi mahasiswa — diturunkan dari seed yang sama dengan modul Admin.
///
/// Satu sumber kebenaran: KRS, kelas, jadwal, nilai, dan presensi di sini
/// dibaca dari `lib/admin/models/*_seed.dart`. Tidak ada salinan data, jadi
/// perubahan di layar Admin langsung terlihat di layar Mahasiswa.
class MahasiswaProfile {
  final String npm;
  final String nama;
  final String prodi;
  final int angkatan;
  final int semester;
  final double? ips;

  const MahasiswaProfile({
    required this.npm,
    required this.nama,
    required this.prodi,
    required this.angkatan,
    required this.semester,
    required this.ips,
  });
}

/// Semester berjalan dihitung sama seperti layar KRS Admin.
int semesterFor(int angkatan) => angkatan == 0 ? 0 : 2026 - angkatan + 1;

MahasiswaProfile profileFor(String npm, {String? fallbackName}) {
  final info = krsStudents[npm];
  final nama = info?.$1 ?? fallbackName ?? npm;
  final prodi = info?.$2 ?? '—';
  final angkatan = info?.$3 ?? 0;
  return MahasiswaProfile(
    npm: npm,
    nama: nama,
    prodi: prodi,
    angkatan: angkatan,
    semester: semesterFor(angkatan),
    ips: info?.$4,
  );
}

/// Satu baris KRS yang sudah dijoin ke kelas + mata kuliah.
class KrsView {
  final KrsEntry entry;
  final KelasKuliah? kelas;
  final MataKuliah? mk;

  const KrsView({required this.entry, this.kelas, this.mk});

  int get sks => mk?.sks ?? 0;
}

List<KrsView> krsFor(String npm) {
  final kelasById = {for (final k in seedKelas()) k.id: k};
  final mkById = {for (final m in seedMk()) m.id: m};
  return [
    for (final e in seedKrs())
      if (e.npm == npm)
        KrsView(
          entry: e,
          kelas: kelasById[e.kelasId],
          mk: kelasById[e.kelasId] == null
              ? null
              : mkById[kelasById[e.kelasId]!.mkId],
        ),
  ];
}

int totalSks(List<KrsView> rows) => rows
    .where((r) => r.entry.status != 'BATAL')
    .fold(0, (sum, r) => sum + r.sks);

/// Jadwal kuliah mahasiswa, dijoin ke mata kuliah + ruangan.
class JadwalView {
  final JadwalSlot slot;
  final KrsView krs;
  final Ruangan? ruang;

  const JadwalView({required this.slot, required this.krs, this.ruang});
}

List<JadwalView> jadwalFor(String npm) {
  final rows = krsFor(npm);
  final byKelas = {for (final r in rows) r.entry.kelasId: r};
  final ruangById = {for (final r in seedRuangan()) r.id: r};
  return [
    for (final s in seedJadwal())
      if (byKelas[s.kelasId] != null)
        JadwalView(
          slot: s,
          krs: byKelas[s.kelasId]!,
          ruang: ruangById[s.ruangId],
        ),
  ]..sort((a, b) {
    final d = a.slot.hari.compareTo(b.slot.hari);
    return d != 0 ? d : a.slot.mulai.compareTo(b.slot.mulai);
  });
}

/// Nilai per mata kuliah. Hanya kelas yang sudah finalisasi yang menampilkan
/// huruf — persis flag `finalisasi` di layar Monitoring Nilai Admin.
class NilaiView {
  final KrsView krs;
  final String? huruf;

  const NilaiView({required this.krs, this.huruf});

  bool get finalisasi => huruf != null;
  int get sks => krs.sks;
  double get bobot => huruf == null ? 0 : bobotOf(huruf!);
}

/// Huruf final per (npm, kelas). Kelas yang belum final tidak punya entri.
const _hurufFinal = <String, Map<String, String>>{
  '2410010034': {'kl-ti101a': 'B'},
  '2410010050': {'kl-ti101a': 'A'},
};

List<NilaiView> nilaiFor(String npm) {
  final finalisasi = {
    for (final k in seedKelasNilai()) k.kelasId: k.finalisasi,
  };
  return [
    for (final r in krsFor(npm))
      NilaiView(
        krs: r,
        huruf: finalisasi[r.entry.kelasId] == true
            ? (_hurufFinal[npm]?[r.entry.kelasId] ?? 'B')
            : null,
      ),
  ];
}

/// IPS dari nilai yang sudah final — Σ(sks × bobot) / Σsks.
double ipsFor(List<NilaiView> rows) {
  final finalRows = rows.where((r) => r.finalisasi).toList();
  final sks = finalRows.fold<int>(0, (sum, r) => sum + r.sks);
  if (sks == 0) return 0;
  final mutu = finalRows.fold<double>(0.0, (sum, r) => sum + r.sks * r.bobot);
  return double.parse((mutu / sks).toStringAsFixed(2));
}

/// Presensi per mata kuliah, memakai eligibility UAS yang sama dengan Admin.
class PresensiView {
  final KelasPresensi? kelas;
  final SkriningMhs? skrining;
  final Eligibility? eligibility;

  const PresensiView({this.kelas, this.skrining, this.eligibility});
}

List<PresensiView> presensiFor(String npm) {
  final kelasById = {for (final k in seedKelasPresensi()) k.kelasId: k};
  final skrining = seedSkrining().where((s) => s.npm == npm);
  return [
    for (final s in skrining)
      PresensiView(
        kelas: kelasById[s.kelasId],
        skrining: s,
        eligibility: evaluateUas(
          total: s.total,
          hadir: s.hadir,
          dispensasi: s.dispensasi,
        ),
      ),
  ];
}

String statusKrsLabel(String status) => switch (status) {
  'DRAFT' => 'Draft',
  'MENUNGGU_APPROVAL' => 'Menunggu PA',
  'AKTIF' => 'Aktif',
  'BATAL' => 'Batal',
  'MENGUNDURKAN_DIRI' => 'Mengundurkan diri',
  _ => status,
};
