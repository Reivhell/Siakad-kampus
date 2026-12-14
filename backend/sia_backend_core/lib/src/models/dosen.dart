import 'master_data.dart';

/// Profil ringkas dosen untuk portal dosen.
class DosenProfile {
  const DosenProfile({
    required this.nidn,
    required this.namaLengkap,
    required this.idProgramStudi,
    required this.prodi,
    required this.status,
    this.gelarAkademik,
  });

  final String nidn;
  final String namaLengkap;
  final String? gelarAkademik;
  final String idProgramStudi;
  final String prodi;
  final String status;

  Map<String, Object?> toJson() => {
    'nidn': nidn,
    'nama_lengkap': namaLengkap,
    'gelar_akademik': gelarAkademik,
    'id_program_studi': idProgramStudi,
    'prodi': prodi,
    'status': status,
  };
}

/// Kelas yang diampu seorang dosen pada satu periode akademik.
class KelasAmpuan {
  const KelasAmpuan({
    required this.id,
    required this.kode,
    required this.idMataKuliah,
    required this.kodeMk,
    required this.namaMk,
    required this.sks,
    required this.kapasitas,
    required this.terdaftar,
    required this.pesertaAktif,
    required this.krsDraft,
    required this.krsMenunggu,
    required this.pengampuUtama,
    required this.pertemuan,
    required this.nilaiStatus,
    required this.nilaiPeserta,
    required this.nilaiTerisi,
  });

  final String id;
  final String kode;
  final String idMataKuliah;
  final String kodeMk;
  final String namaMk;
  final int sks;
  final int kapasitas;
  final int terdaftar;
  final int pesertaAktif;
  final int krsDraft;
  final int krsMenunggu;
  final bool pengampuUtama;
  final int pertemuan;

  /// `FINAL`, `DRAFT`, atau `KOSONG`.
  final String nilaiStatus;
  final int nilaiPeserta;
  final int nilaiTerisi;

  Map<String, Object?> toJson() => {
    'id': id,
    'kode': kode,
    'id_mata_kuliah': idMataKuliah,
    'kode_mk': kodeMk,
    'nama_mk': namaMk,
    'sks': sks,
    'kapasitas': kapasitas,
    'terdaftar': terdaftar,
    'peserta_aktif': pesertaAktif,
    'krs_draft': krsDraft,
    'krs_menunggu': krsMenunggu,
    'pengampu_utama': pengampuUtama,
    'pertemuan': pertemuan,
    'nilai_status': nilaiStatus,
    'nilai_peserta': nilaiPeserta,
    'nilai_terisi': nilaiTerisi,
  };
}

/// Mahasiswa peserta kelas dengan KRS berstatus AKTIF.
class PesertaKelas {
  const PesertaKelas({
    required this.npm,
    required this.namaLengkap,
    required this.prodi,
    required this.statusKrs,
  });

  final String npm;
  final String namaLengkap;
  final String prodi;
  final String statusKrs;

  Map<String, Object?> toJson() => {
    'npm': npm,
    'nama_lengkap': namaLengkap,
    'prodi': prodi,
    'status_krs': statusKrs,
  };
}

/// Satu slot jadwal mengajar dosen.
class JadwalMengajar {
  const JadwalMengajar({
    required this.id,
    required this.kelasId,
    required this.kelasKode,
    required this.namaMk,
    required this.hari,
    required this.jamMulai,
    required this.jamSelesai,
    this.ruang,
    this.kodeRuang,
  });

  final String id;
  final String kelasId;
  final String kelasKode;
  final String namaMk;

  /// 1 = Senin ... 7 = Minggu.
  final int hari;
  final String jamMulai;
  final String jamSelesai;
  final String? ruang;
  final String? kodeRuang;

  Map<String, Object?> toJson() => {
    'id': id,
    'kelas_id': kelasId,
    'kelas_kode': kelasKode,
    'nama_mk': namaMk,
    'hari': hari,
    'jam_mulai': jamMulai,
    'jam_selesai': jamSelesai,
    'ruang': ruang,
    'kode_ruang': kodeRuang,
  };
}

/// Hasil daftar kelas beserta periode yang dipakai.
class DosenKelas {
  const DosenKelas({required this.periode, required this.items});

  final PeriodeAkademik periode;
  final List<KelasAmpuan> items;
}

/// Ringkasan dashboard portal dosen.
class DosenDashboard {
  const DosenDashboard({
    required this.periode,
    required this.kelas,
    required this.jadwal,
    required this.totalSks,
    required this.totalPesertaAktif,
    required this.kelasBelumFinal,
    this.profil,
  });

  final DosenProfile? profil;
  final PeriodeAkademik periode;
  final List<KelasAmpuan> kelas;
  final List<JadwalMengajar> jadwal;
  final int totalSks;
  final int totalPesertaAktif;
  final int kelasBelumFinal;

  Map<String, Object?> toJson() => {
    'profil': profil?.toJson(),
    'periode': periode.toJson(),
    'kelas': kelas.map((k) => k.toJson()).toList(),
    'jadwal': jadwal.map((j) => j.toJson()).toList(),
    'total_sks': totalSks,
    'total_peserta_aktif': totalPesertaAktif,
    'kelas_belum_final': kelasBelumFinal,
  };
}
