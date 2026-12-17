import '../models/app_user.dart';
import '../models/civitas.dart';
import '../models/dashboard.dart';
import '../models/dosen.dart';
import '../models/dosen_akademik.dart';
import '../models/master_data.dart';
import '../models/pagination.dart';

abstract interface class AuthRepository {
  Future<AppUser?> authenticate(String identifier, String password);
  Future<AppUser?> findById(String id);
  Future<void> recordLogin(String userId, {String? ip, String? userAgent});
}

abstract interface class UserRepository {
  Future<Page<AppUser>> list(
    AppUser actor,
    PageRequest request, {
    String? role,
  });
  Future<AppUser?> findById(String id);
  Future<AppUser> create(
    AppUser actor, {
    required String email,
    required String namaLengkap,
    required List<String> roles,
    String? telepon,
    String? password,
  });
  Future<AppUser> update(
    AppUser actor,
    String id, {
    String? namaLengkap,
    String? telepon,
    String? urlAvatar,
    bool? aktif,
    List<String>? roles,
  });
  Future<List<String>> roles(AppUser actor);
  Future<void> resetPassword(AppUser actor, String id, String password);
}

abstract interface class MasterRepository {
  Future<List<ProgramStudi>> programStudi(AppUser actor);
  Future<List<PeriodeAkademik>> periode(AppUser actor);
  Future<List<Ruangan>> ruangan(AppUser actor);
  Future<List<MataKuliah>> mataKuliah(AppUser actor);
  Future<List<Kurikulum>> kurikulum(AppUser actor);
  Future<ProgramStudi> saveProgramStudi(
    AppUser actor, {
    String? id,
    required String kode,
    required String nama,
    required String jenjang,
  });
  Future<PeriodeAkademik> savePeriode(
    AppUser actor, {
    String? id,
    required String nama,
    required String tahunAkademik,
    required String semester,
    required DateTime tanggalMulai,
    required DateTime tanggalSelesai,
    bool aktif = false,
  });
  Future<PeriodeAkademik> activatePeriode(AppUser actor, String id);
  Future<Ruangan> saveRuangan(
    AppUser actor, {
    String? id,
    required String kode,
    required String nama,
    required int kapasitas,
    String? gedung,
    bool aktif = true,
  });
}

abstract interface class CivitasRepository {
  Future<Page<Mahasiswa>> listMahasiswa(
    AppUser actor,
    PageRequest request, {
    String? status,
  });
  Future<Page<Dosen>> listDosen(
    AppUser actor,
    PageRequest request, {
    String? status,
  });
  Future<String> nextNpm(AppUser actor, String prefix);
  Future<Mahasiswa> createMahasiswa(AppUser actor, CreateMahasiswaInput input);
  Future<Dosen> createDosen(AppUser actor, CreateDosenInput input);
  Future<Mahasiswa> updateMahasiswa(
    AppUser actor,
    String npm, {
    String? namaLengkap,
    String? status,
    String? idDosenWali,
    String? telepon,
  });
  Future<Dosen> updateDosen(
    AppUser actor,
    String nidn, {
    String? namaLengkap,
    String? status,
    String? telepon,
  });
}

abstract interface class DashboardRepository {
  Future<DashboardStats> stats(AppUser actor);
}

/// Portal dosen — baca dan tulis terbatas kelas ampuan/asuhan.
/// Semua implementasi wajib memfilter aktor (RLS adalah garis final).
abstract interface class DosenRepository {
  Future<DosenDashboard> dashboard(AppUser actor, {String? periodeId});
  Future<DosenKelas> kelas(AppUser actor, {String? periodeId});
  Future<bool> ownsKelas(AppUser actor, String kelasId);
  Future<List<PesertaKelas>> peserta(AppUser actor, String kelasId);
  Future<List<JadwalMengajar>> jadwal(
    AppUser actor, {
    String? periodeId,
    String? kelasId,
  });

  // F3 — presensi
  Future<PresensiKelas> presensiKelas(AppUser actor, String kelasId);
  Future<bool> ownsPresensi(AppUser actor, String presensiId);
  Future<PertemuanPresensi> buatPertemuan(
    AppUser actor,
    String kelasId,
    CreatePertemuanInput input,
  );
  Future<PertemuanPresensi> simpanRekap(
    AppUser actor,
    String presensiId,
    List<RekapInputItem> items,
  );

  // F4 — nilai
  Future<NilaiKelas> nilaiKelas(AppUser actor, String kelasId);
  Future<bool> isPengampuUtama(AppUser actor, String kelasId);
  Future<NilaiKelas> simpanNilai(
    AppUser actor,
    String kelasId,
    List<NilaiRowUpdate> rows,
  );
  Future<NilaiKelas> finalisasiNilai(AppUser actor, String kelasId);

  // F5 — wali & bimbingan
  Future<bool> isWali(AppUser actor, String npm);
  Future<List<WaliKrsPlan>> waliKrsMenunggu(AppUser actor);
  Future<void> putusKrs(
    AppUser actor,
    String npm, {
    required String periodeId,
    required bool setujui,
    String? catatan,
  });
  Future<List<WaliAsuhan>> waliAsuhan(AppUser actor);
  Future<List<BimbinganEntry>> bimbingan(AppUser actor, {String? npm});
  Future<BimbinganEntry> catatBimbingan(
    AppUser actor,
    CatatBimbinganInput input,
  );

  // F6 — pantauan
  Future<PantauanRaw> pantauanRaw(AppUser actor, {String? periodeId});
}

abstract interface class AuditRepository {
  Future<Page<AuditLog>> listLogs(AppUser actor, PageRequest request);
}

/// Verifikasi surat publik (tanpa login) — token UUID pada dokumen.
abstract interface class LetterRepository {
  Future<Map<String, Object?>?> verifyLetter(String token);
}
