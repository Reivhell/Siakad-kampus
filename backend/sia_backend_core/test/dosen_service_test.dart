import 'package:sia_backend_core/sia_backend_core.dart';
import 'package:test/test.dart';

final _periode = PeriodeAkademik(
  id: '30000000-0000-0000-0000-000000000001',
  nama: '2025/2026 Ganjil',
  tahunAkademik: '2025/2026',
  semester: 'GANJIL',
  tanggalMulai: DateTime(2025, 9, 1),
  tanggalSelesai: DateTime(2026, 1, 31),
  aktif: true,
);

void main() {
  const dosen = AppUser(
    id: 'dosen-user-1',
    email: 'dosen@kampus.ac.id',
    namaLengkap: 'Dr. Budi Santoso',
    roles: ['DOSEN'],
  );
  const mahasiswa = AppUser(
    id: 'mhs-user-1',
    email: 'mahasiswa@kampus.ac.id',
    namaLengkap: 'Siti Aminah',
    roles: ['MAHASISWA'],
  );
  const admin = AppUser(
    id: 'admin-user-1',
    email: 'admin@kampus.ac.id',
    namaLengkap: 'Admin',
    roles: ['ADMIN'],
  );
  const kelasId = '90000000-0000-0000-0000-000000000001';
  const periodeId = '30000000-0000-0000-0000-000000000001';

  group('DosenService', () {
    test('menolak aktor non-DOSEN', () async {
      final repo = _FakeDosenRepository();
      final service = DosenService(repo);

      for (final actor in [mahasiswa, admin]) {
        expect(
          () => service.dashboard(actor),
          throwsA(isA<ForbiddenException>()),
        );
        expect(() => service.kelas(actor), throwsA(isA<ForbiddenException>()));
        expect(
          () => service.peserta(actor, kelasId),
          throwsA(isA<ForbiddenException>()),
        );
        expect(
          () => service.jadwalKelas(actor, kelasId),
          throwsA(isA<ForbiddenException>()),
        );
      }
      expect(repo.calls, isEmpty);
    });

    test('menolak UUID periode/kelas yang tidak valid', () async {
      final service = DosenService(_FakeDosenRepository());

      expect(
        () => service.kelas(dosen, periode: 'bukan-uuid'),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => service.peserta(dosen, '123'),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => service.jadwalKelas(dosen, ''),
        throwsA(isA<ValidationException>()),
      );
    });

    test('meneruskan periode yang diminta ke repository', () async {
      final repo = _FakeDosenRepository();
      final service = DosenService(repo);

      final result = await service.kelas(dosen, periode: periodeId);

      expect(repo.lastPeriodeId, periodeId);
      expect(result.periode.id, periodeId);
      expect(result.items, hasLength(1));
    });

    test('menolak peserta/jadwal bila bukan pengampu kelas', () async {
      final repo = _FakeDosenRepository()..owns = false;
      final service = DosenService(repo);

      expect(
        () => service.peserta(dosen, kelasId),
        throwsA(isA<ForbiddenException>()),
      );
      expect(
        () => service.jadwalKelas(dosen, kelasId),
        throwsA(isA<ForbiddenException>()),
      );
      expect(repo.pesertaCalls, 0);
      expect(repo.jadwalCalls, 0);
    });

    test('meneruskan data peserta/jadwal bila pengampu', () async {
      final repo = _FakeDosenRepository();
      final service = DosenService(repo);

      final peserta = await service.peserta(dosen, kelasId);
      final jadwal = await service.jadwalKelas(dosen, kelasId);

      expect(peserta.single.npm, '2510100001');
      expect(jadwal.single.jamMulai, '08:00');
      expect(repo.lastKelasId, kelasId);
    });

    test('dashboard memakai JSON snake_case', () async {
      final service = DosenService(_FakeDosenRepository());

      final json = (await service.dashboard(dosen)).toJson();

      expect(json.containsKey('total_sks'), isTrue);
      expect(json.containsKey('total_peserta_aktif'), isTrue);
      expect(json.containsKey('kelas_belum_final'), isTrue);
      final kelas = (json['kelas'] as List).single as Map<String, Object?>;
      expect(kelas['nama_mk'], 'Pemrograman Web');
      expect(kelas['nilai_status'], 'DRAFT');
    });
  });
}

class _FakeDosenRepository implements DosenRepository {
  bool owns = true;
  String? lastPeriodeId;
  String? lastKelasId;
  int pesertaCalls = 0;
  int jadwalCalls = 0;
  final List<String> calls = [];

  @override
  Future<DosenDashboard> dashboard(AppUser actor, {String? periodeId}) async {
    calls.add('dashboard');
    lastPeriodeId = periodeId;
    return DosenDashboard(
      profil: const DosenProfile(
        nidn: '0101010101',
        namaLengkap: 'Dr. Budi Santoso',
        gelarAkademik: 'S.Kom., M.Kom.',
        idProgramStudi: '20000000-0000-0000-0000-000000000001',
        prodi: 'Teknik Informatika',
        status: 'AKTIF',
      ),
      periode: _periode,
      kelas: [_kelas()],
      jadwal: [_jadwal()],
      totalSks: 3,
      totalPesertaAktif: 1,
      kelasBelumFinal: 1,
    );
  }

  @override
  Future<DosenKelas> kelas(AppUser actor, {String? periodeId}) async {
    calls.add('kelas');
    lastPeriodeId = periodeId;
    return DosenKelas(periode: _periode, items: [_kelas()]);
  }

  @override
  Future<bool> ownsKelas(AppUser actor, String kelasId) async {
    calls.add('ownsKelas');
    return owns;
  }

  @override
  Future<List<PesertaKelas>> peserta(AppUser actor, String kelasId) async {
    calls.add('peserta');
    lastKelasId = kelasId;
    pesertaCalls++;
    return const [
      PesertaKelas(
        npm: '2510100001',
        namaLengkap: 'Siti Aminah',
        prodi: 'Teknik Informatika',
        statusKrs: 'AKTIF',
      ),
    ];
  }

  @override
  Future<List<JadwalMengajar>> jadwal(
    AppUser actor, {
    String? periodeId,
    String? kelasId,
  }) async {
    calls.add('jadwal');
    lastPeriodeId = periodeId;
    lastKelasId = kelasId;
    jadwalCalls++;
    return [_jadwal()];
  }

  KelasAmpuan _kelas() => const KelasAmpuan(
    id: '90000000-0000-0000-0000-000000000001',
    kode: 'IF201-A',
    idMataKuliah: '91000000-0000-0000-0000-000000000001',
    kodeMk: 'IF201',
    namaMk: 'Pemrograman Web',
    sks: 3,
    kapasitas: 30,
    terdaftar: 1,
    pesertaAktif: 1,
    krsDraft: 0,
    krsMenunggu: 0,
    pengampuUtama: true,
    pertemuan: 1,
    nilaiStatus: 'DRAFT',
    nilaiPeserta: 1,
    nilaiTerisi: 1,
  );

  JadwalMengajar _jadwal() => const JadwalMengajar(
    id: '93000000-0000-0000-0000-000000000001',
    kelasId: '90000000-0000-0000-0000-000000000001',
    kelasKode: 'IF201-A',
    namaMk: 'Pemrograman Web',
    hari: 1,
    jamMulai: '08:00',
    jamSelesai: '10:30',
    ruang: 'Laboratorium Komputer 1',
    kodeRuang: 'LAB-1',
  );
}
