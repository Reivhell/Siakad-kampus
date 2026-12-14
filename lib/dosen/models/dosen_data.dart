import '../../admin/models/attendance.dart';
import '../../admin/models/attendance_seed.dart';
import '../../admin/models/civitas.dart';
import '../../admin/models/civitas_seed.dart';
import '../../admin/models/curriculum.dart';
import '../../admin/models/curriculum_seed.dart';
import '../../admin/models/grades_seed.dart';
import '../../admin/models/krs.dart';
import '../../admin/models/krs_seed.dart';
import '../../admin/models/master_data.dart';
import '../../admin/models/master_seed.dart';
import '../../admin/models/scheduling.dart';
import '../../admin/models/scheduling_seed.dart';
import '../../admin/rules/admin_thresholds.dart';

/// Data sisi Dosen — diturunkan dari seed yang sama dengan modul Admin.
///
/// Fase F1 sengaja read-only: satu sumber kebenaran tetap
/// `lib/admin/models/*_seed.dart`, sehingga kelas/jadwal/peserta yang tampil
/// di portal dosen identik dengan layar Admin. Penggantian ke DTO API
/// dilakukan pada F2 tanpa mengubah bentuk widget di sini.
class DosenProfile {
  final String nidn;
  final String nama;
  final String prodi;
  final String status; // AKTIF / TIDAK_AKTIF / TUGAS_BELAJAR
  final int bebanSks;

  const DosenProfile({
    required this.nidn,
    required this.nama,
    required this.prodi,
    required this.status,
    required this.bebanSks,
  });

  bool get aktif => status == 'AKTIF';
}

DosenProfile? profileDosen(String nidn) {
  for (final d in seedDosenCivitas()) {
    if (d.nidn != nidn) continue;
    var prodi = '—';
    for (final p in seedProdi()) {
      if (p.id == d.prodiId) prodi = p.nama;
    }
    return DosenProfile(
      nidn: d.nidn,
      nama: d.nama,
      prodi: prodi,
      status: d.status,
      bebanSks: d.bebanSks,
    );
  }
  return null;
}

Periode? periodeAktif() {
  final semua = seedPeriode();
  for (final p in semua) {
    if (p.aktif) return p;
  }
  return semua.isEmpty ? null : semua.first;
}

String? bkdWarningFor(int sks) => bkdWarning(sks);

KelasNilai? nilaiKelasFor(String kelasId) {
  for (final k in seedKelasNilai()) {
    if (k.kelasId == kelasId) return k;
  }
  return null;
}

/// Label kelas untuk layar lintas-milik (mis. KRS asuhan di halaman Wali).
String kelasLabelFor(String kelasId) {
  final mkById = {for (final m in seedMk()) m.id: m};
  for (final k in seedKelas()) {
    if (k.id != kelasId) continue;
    final mk = mkById[k.mkId];
    return mk == null ? k.kode : '${k.kode} · ${mk.nama}';
  }
  return kelasId;
}

/// Satu kelas yang diampu aktor — utama atau co-dosen.
class KelasAmpuan {
  final KelasKuliah kelas;
  final MataKuliah? mk;
  final bool utama;
  final int pesertaAktif;
  final int krsDraft;
  final int krsMenunggu;
  final int pertemuan;
  final List<JadwalSlot> jadwal;

  const KelasAmpuan({
    required this.kelas,
    this.mk,
    required this.utama,
    required this.pesertaAktif,
    required this.krsDraft,
    required this.krsMenunggu,
    required this.pertemuan,
    required this.jadwal,
  });

  String get kode => kelas.kode;
  String get namaMk => mk?.nama ?? 'Mata kuliah tidak ditemukan';
  int get sks => mk?.sks ?? 0;
  int get kapasitas => kelas.kapasitas;
  int get terdaftar => kelas.terdaftar;
  String get peran => utama ? 'Pengampu utama' : 'Co-dosen';
  KelasNilai? get nilai => nilaiKelasFor(kelas.id);
  double get progresPresensi =>
      (pertemuan / AdminThresholds.meetingsTarget).clamp(0.0, 1.0).toDouble();
}

List<KelasAmpuan> kelasAmpuanFor(String nidn) {
  final mkById = {for (final m in seedMk()) m.id: m};
  final jadwalByKelas = <String, List<JadwalSlot>>{};
  for (final s in seedJadwal()) {
    (jadwalByKelas[s.kelasId] ??= <JadwalSlot>[]).add(s);
  }
  for (final list in jadwalByKelas.values) {
    list.sort((a, b) {
      final d = a.hari.compareTo(b.hari);
      return d != 0 ? d : a.mulai.compareTo(b.mulai);
    });
  }

  final krs = seedKrs();
  final presensi = seedKelasPresensi();
  final out = <KelasAmpuan>[];
  for (final k in seedKelas()) {
    if (!k.dosenIds.contains(nidn)) continue;
    var pertemuan = 0;
    for (final p in presensi) {
      if (p.kelasId == k.id) pertemuan = p.realisasi;
    }
    out.add(
      KelasAmpuan(
        kelas: k,
        mk: mkById[k.mkId],
        utama: k.leadDosenId == nidn,
        pesertaAktif: krs
            .where((e) => e.kelasId == k.id && e.status == 'AKTIF')
            .length,
        krsDraft: krs
            .where((e) => e.kelasId == k.id && e.status == 'DRAFT')
            .length,
        krsMenunggu: krs
            .where((e) => e.kelasId == k.id && e.status == 'MENUNGGU_APPROVAL')
            .length,
        pertemuan: pertemuan,
        jadwal: jadwalByKelas[k.id] ?? const <JadwalSlot>[],
      ),
    );
  }
  out.sort((a, b) => a.kode.compareTo(b.kode));
  return out;
}

/// Identitas mahasiswa untuk layar dosen (NPM bisa berasal dari seed KRS
/// maupun seed civitas).
class _StudentInfo {
  final String nama;
  final String prodi;

  const _StudentInfo(this.nama, this.prodi);
}

_StudentInfo? _studentInfo(String npm) {
  final k = krsStudents[npm];
  if (k != null) return _StudentInfo(k.$1, k.$2);
  for (final m in seedMahasiswa()) {
    if (m.npm != npm) continue;
    var prodi = '—';
    for (final p in seedProdi()) {
      if (p.id == m.prodiId) prodi = p.nama;
    }
    return _StudentInfo(m.nama, prodi);
  }
  return null;
}

class PesertaKelas {
  final String npm;
  final String nama;
  final String prodi;

  const PesertaKelas({
    required this.npm,
    required this.nama,
    required this.prodi,
  });
}

/// Peserta sah kelas = KRS berstatus AKTIF saja (`fitur_dosen/02 §3.1`).
List<PesertaKelas> pesertaAktifKelas(String kelasId) {
  final out = <PesertaKelas>[];
  for (final e in seedKrs()) {
    if (e.kelasId != kelasId || e.status != 'AKTIF') continue;
    final info = _studentInfo(e.npm);
    out.add(
      PesertaKelas(
        npm: e.npm,
        nama: info?.nama ?? e.npm,
        prodi: info?.prodi ?? '—',
      ),
    );
  }
  out.sort((a, b) => a.nama.compareTo(b.nama));
  return out;
}

class JadwalMengajar {
  final JadwalSlot slot;
  final KelasAmpuan kelas;
  final Ruangan? ruang;

  const JadwalMengajar({required this.slot, required this.kelas, this.ruang});

  String get hariLabel => dayNames[slot.hari] ?? '—';
  String get jamLabel => '${fmtTime(slot.mulai)}–${fmtTime(slot.selesai)}';
  String get ruangLabel => ruang?.nama ?? 'Ruangan belum ditentukan';
}

List<JadwalMengajar> jadwalMengajarFor(String nidn) {
  final ruangById = {for (final r in seedRuangan()) r.id: r};
  final out = <JadwalMengajar>[];
  for (final k in kelasAmpuanFor(nidn)) {
    for (final s in k.jadwal) {
      out.add(JadwalMengajar(slot: s, kelas: k, ruang: ruangById[s.ruangId]));
    }
  }
  out.sort((a, b) {
    final d = a.slot.hari.compareTo(b.slot.hari);
    return d != 0 ? d : a.slot.mulai.compareTo(b.slot.mulai);
  });
  return out;
}

/// Mahasiswa asuhan (PA) beserta KRS periode seed.
class AsuhanView {
  final Mahasiswa mahasiswa;
  final String prodi;
  final int semester;
  final List<KrsEntry> krs;

  const AsuhanView({
    required this.mahasiswa,
    required this.prodi,
    required this.semester,
    required this.krs,
  });

  int get sks => mahasiswa.sks;
  double get ipk => mahasiswa.ipk;
}

int _semesterFor(int angkatan) => angkatan == 0 ? 0 : 2026 - angkatan + 1;

List<AsuhanView> asuhanFor(String nidn) {
  final prodiById = {for (final p in seedProdi()) p.id: p.nama};
  final out = <AsuhanView>[];
  for (final m in seedMahasiswa()) {
    if (m.dosenWali != nidn) continue;
    out.add(
      AsuhanView(
        mahasiswa: m,
        prodi: prodiById[m.prodiId] ?? '—',
        semester: _semesterFor(m.angkatan),
        krs: seedKrs().where((e) => e.npm == m.npm).toList(),
      ),
    );
  }
  out.sort((a, b) => a.mahasiswa.nama.compareTo(b.mahasiswa.nama));
  return out;
}

class SkriningKelas {
  final SkriningMhs mahasiswa;
  final Eligibility eligibility;

  const SkriningKelas({required this.mahasiswa, required this.eligibility});

  bool get berisiko => !eligibility.eligible;
}

List<SkriningKelas> skriningKelasFor(String kelasId) {
  final out = <SkriningKelas>[];
  for (final s in seedSkrining()) {
    if (s.kelasId != kelasId) continue;
    out.add(
      SkriningKelas(
        mahasiswa: s,
        eligibility: evaluateUas(
          total: s.total,
          hadir: s.hadir,
          dispensasi: s.dispensasi,
        ),
      ),
    );
  }
  out.sort(
    (a, b) => a.eligibility.percentage.compareTo(b.eligibility.percentage),
  );
  return out;
}

class DosenDashboard {
  final DosenProfile? profile;
  final Periode? periode;
  final List<KelasAmpuan> kelas;
  final List<JadwalMengajar> jadwal;
  final List<AsuhanView> asuhan;
  final int antreanApproval;

  const DosenDashboard({
    this.profile,
    this.periode,
    required this.kelas,
    required this.jadwal,
    required this.asuhan,
    required this.antreanApproval,
  });

  int get totalSks => kelas.fold(0, (sum, k) => sum + k.sks);
  int get totalPesertaAktif => kelas.fold(0, (sum, k) => sum + k.pesertaAktif);
  int get kelasBelumFinal =>
      kelas.where((k) => k.nilai?.finalisasi != true).length;
  int get totalPertemuan => kelas.fold(0, (sum, k) => sum + k.pertemuan);
  bool get asuhanOverload => asuhan.length > AdminThresholds.asuhanOverload;
}

DosenDashboard dashboardDosen(String nidn) {
  final kelas = kelasAmpuanFor(nidn);
  final asuhan = asuhanFor(nidn);
  final asuhanNpms = asuhan.map((a) => a.mahasiswa.npm).toSet();
  final antrean = seedKrs()
      .where(
        (e) => e.status == 'MENUNGGU_APPROVAL' && asuhanNpms.contains(e.npm),
      )
      .length;
  return DosenDashboard(
    profile: profileDosen(nidn),
    periode: periodeAktif(),
    kelas: kelas,
    jadwal: jadwalMengajarFor(nidn),
    asuhan: asuhan,
    antreanApproval: antrean,
  );
}

String statusKrsDosenLabel(String status) => switch (status) {
  'DRAFT' => 'Draft',
  'MENUNGGU_APPROVAL' => 'Menunggu PA',
  'AKTIF' => 'Aktif',
  'BATAL' => 'Batal',
  'MENGUNDURKAN_DIRI' => 'Mengundurkan diri',
  _ => status,
};
