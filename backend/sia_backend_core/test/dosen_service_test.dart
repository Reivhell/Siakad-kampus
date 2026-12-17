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

    // ------------------------------------------------------------- F3 presensi

    test('buat pertemuan memvalidasi metode, jam, dan kepemilikan', () async {
      final repo = _FakeDosenRepository();
      final service = DosenService(repo);

      expect(
        () => service.buatPertemuan(
          dosen,
          kelasId,
          CreatePertemuanInput(
            tanggalPertemuan: DateTime(2025, 9, 2),
            metode: 'TATAP',
          ),
        ),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => service.buatPertemuan(
          dosen,
          kelasId,
          CreatePertemuanInput(
            tanggalPertemuan: DateTime(2025, 9, 2),
            jamMulai: '10:00',
            jamSelesai: '09:00',
          ),
        ),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => service.buatPertemuan(
          dosen,
          kelasId,
          CreatePertemuanInput(
            tanggalPertemuan: DateTime(2025, 9, 2),
            jamMulai: '25:00',
          ),
        ),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => service.buatPertemuan(
          dosen,
          kelasId,
          CreatePertemuanInput(
            tanggalPertemuan: DateTime(2025, 9, 2),
            topik: 'x' * 301,
          ),
        ),
        throwsA(isA<ValidationException>()),
      );

      final out = await service.buatPertemuan(
        dosen,
        kelasId,
        CreatePertemuanInput(
          tanggalPertemuan: DateTime(2025, 9, 2),
          topik: '  Graf  ',
          metode: 'daring',
          jamMulai: '08:00',
          jamSelesai: '09:30',
        ),
      );
      expect(out.metode, 'DARING');
      expect(out.topik, 'Graf');
      expect(out.pertemuanKe, 2);

      repo.owns = false;
      expect(
        () => service.buatPertemuan(
          dosen,
          kelasId,
          CreatePertemuanInput(tanggalPertemuan: DateTime(2025, 9, 2)),
        ),
        throwsA(isA<ForbiddenException>()),
      );
    });

    test('simpan rekap menolak kosong, duplikat, status asing, non-owner',
        () async {
      final repo = _FakeDosenRepository();
      final service = DosenService(repo);
      const krsId = '95000000-0000-0000-0000-000000000001';

      expect(
        () => service.simpanRekap(dosen, _kelasId, const []),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => service.simpanRekap(dosen, _kelasId, const [
          RekapInputItem(krsId: krsId, status: 'HADIR'),
          RekapInputItem(krsId: krsId, status: 'ALPHA'),
        ]),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => service.simpanRekap(dosen, _kelasId, const [
          RekapInputItem(krsId: krsId, status: 'BOLOS'),
        ]),
        throwsA(isA<ValidationException>()),
      );

      final out = await service.simpanRekap(dosen, _kelasId, const [
        RekapInputItem(krsId: krsId, status: 'hadir', keterangan: '  '),
      ]);
      expect(out.rekap.single.status, 'HADIR');
      expect(repo.calls, contains('simpanRekap'));

      // DISPENSASI diteruskan ke repository; repository yang menolak
      // pemberian/pencabutan oleh dosen.
      final disp = await service.simpanRekap(dosen, _kelasId, const [
        RekapInputItem(krsId: krsId, status: 'DISPENSASI'),
      ]);
      expect(disp.rekap.single.status, 'DISPENSASI');

      repo.owns = false;
      expect(
        () => service.simpanRekap(dosen, _kelasId, const [
          RekapInputItem(krsId: krsId, status: 'HADIR'),
        ]),
        throwsA(isA<ForbiddenException>()),
      );
    });

    // ---------------------------------------------------------------- F4 nilai

    test('simpan nilai menghitung NA, huruf, bobot di server', () async {
      final repo = _FakeDosenRepository();
      final service = DosenService(repo);
      const krsId = '95000000-0000-0000-0000-000000000001';

      expect(
        () => service.simpanNilai(
          dosen,
          const SimpanNilaiInput(kelasId: _kelasId, items: []),
        ),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => service.simpanNilai(
          dosen,
          const SimpanNilaiInput(
            kelasId: _kelasId,
            items: [NilaiKomponenInput(krsId: krsId)],
          ),
        ),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => service.simpanNilai(
          dosen,
          const SimpanNilaiInput(
            kelasId: _kelasId,
            items: [
              NilaiKomponenInput(krsId: krsId, nilaiTugas: 101),
            ],
          ),
        ),
        throwsA(isA<ValidationException>()),
      );

      repo.nilaiLengkap = false;
      final partial = await service.simpanNilai(
        dosen,
        const SimpanNilaiInput(
          kelasId: _kelasId,
          items: [NilaiKomponenInput(krsId: krsId, nilaiTugas: 80)],
        ),
      );
      expect(partial.peserta.single.hurufNilai, isNull);
      expect(partial.peserta.single.lengkap, isFalse);

      repo.nilaiLengkap = true;
      final full = await service.simpanNilai(
        dosen,
        const SimpanNilaiInput(
          kelasId: _kelasId,
          items: [
            NilaiKomponenInput(
              krsId: krsId,
              nilaiTugas: 80,
              nilaiUts: 75,
              nilaiUas: 85,
            ),
          ],
        ),
      );
      // NA = 80*.2 + 75*.3 + 85*.5 = 16 + 22.5 + 42.5 = 81.0 -> AB
      expect(full.peserta.single.nilaiAkhir, 81.0);
      expect(full.peserta.single.hurufNilai, 'AB');
      expect(full.peserta.single.bobotNilai, 3.5);
    });

    test('finalisasi nilai hanya pengampu utama dan harus lengkap', () async {
      final repo = _FakeDosenRepository();
      final service = DosenService(repo);

      repo.pengampuUtama = false;
      await expectLater(
        service.finalisasiNilai(dosen, _kelasId),
        throwsA(isA<ForbiddenException>()),
      );

      repo.pengampuUtama = true;
      repo.nilaiLengkap = false;
      await expectLater(
        service.finalisasiNilai(dosen, _kelasId),
        throwsA(isA<ValidationException>()),
      );

      repo.nilaiLengkap = true;
      final hasil = await service.finalisasiNilai(dosen, _kelasId);
      expect(hasil.status, 'FINAL');
      expect(repo.calls, contains('finalisasiNilai'));

      await expectLater(
        service.finalisasiNilai(dosen, _kelasId),
        throwsA(isA<ConflictException>()),
      );
    });

    // ----------------------------------------------------------------- F5 wali

    test('putus KRS: wali, catatan tolak wajib, setujui valid', () async {
      final repo = _FakeDosenRepository();
      final service = DosenService(repo);

      expect(
        () => service.putusKrs(
          dosen,
          '2510100001',
          periodeId: _periodeId,
          setujui: false,
        ),
        throwsA(isA<ValidationException>()),
      );

      repo.wali = false;
      expect(
        () => service.putusKrs(
          dosen,
          '2510100001',
          periodeId: _periodeId,
          setujui: true,
        ),
        throwsA(isA<ForbiddenException>()),
      );

      repo.wali = true;
      await service.putusKrs(
        dosen,
        '2510100001',
        periodeId: _periodeId,
        setujui: true,
      );
      await service.putusKrs(
        dosen,
        '2510100001',
        periodeId: _periodeId,
        setujui: false,
        catatan: 'Bentrok jadwal',
      );
      expect(
        repo.calls.where((c) => c == 'putusKrs').length,
        2,
      );
    });

    test('antrean wali tervalidasi plafon dan bentrok jadwal', () async {
      final repo = _FakeDosenRepository();
      final service = DosenService(repo);

      final antrean = await service.waliAntrean(dosen);
      final item = antrean.items.single;
      expect(item.totalSks, 3);
      expect(item.plafonSks, 24);
      expect(item.bentrok, isEmpty);
      expect(item.canApprove, isTrue);
    });

    test('catat bimbingan menolak masa depan, non-wali, dan isian kosong',
        () async {
      final repo = _FakeDosenRepository();
      final service = DosenService(repo);

      expect(
        () => service.catatBimbingan(
          dosen,
          CatatBimbinganInput(
            npm: '2510100001',
            topikBimbingan: 'Konsultasi',
            catatanDosen: 'Catatan',
            tanggalKonsultasi: DateTime.now().add(const Duration(days: 1)),
          ),
        ),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => service.catatBimbingan(
          dosen,
          const CatatBimbinganInput(
            npm: '2510100001',
            topikBimbingan: '  ',
            catatanDosen: 'Catatan',
          ),
        ),
        throwsA(isA<ValidationException>()),
      );

      repo.wali = false;
      expect(
        () => service.catatBimbingan(
          dosen,
          const CatatBimbinganInput(
            npm: '2510100001',
            topikBimbingan: 'Konsultasi',
            catatanDosen: 'Catatan',
          ),
        ),
        throwsA(isA<ForbiddenException>()),
      );

      repo.wali = true;
      final entry = await service.catatBimbingan(
        dosen,
        const CatatBimbinganInput(
          npm: '2510100001',
          topikBimbingan: 'Konsultasi',
          catatanDosen: 'Catatan',
        ),
      );
      expect(entry.topikBimbingan, 'Konsultasi');
      expect(repo.calls, contains('catatBimbingan'));
    });

    // ------------------------------------------------------------- F6 pantauan

    test('pantauan menggabungkan sinyal kehadiran, IPS, SP, distribusi',
        () async {
      final service = DosenService(_FakeDosenRepository());

      final p = await service.pantauan(dosen);

      expect(p.perhatian, hasLength(1));
      final item = p.perhatian.single;
      expect(item.npm, '2510100001');
      expect(item.konteks, containsAll(['IF201-A', 'Asuhan']));
      // Hadir 8/12 = 66.67%, IPS 1.8, SP-1.
      expect(item.sinyal, contains('Hadir 67%'));
      expect(item.sinyal, contains('IPS 1.80'));
      expect(item.sinyal, contains('SP-1'));
      expect(p.distribusi.single.distribusi['B'], 1);
      expect(p.distribusi.single.sementara, isTrue);
      expect(p.asuhan.single.spLevel, 'SP-1');
    });
  });

  group('dosen rules', () {
    test('konversi 7-tier dan weightedFinal', () {
      expect(convertScore(85).huruf, 'A');
      expect(convertScore(80).huruf, 'AB');
      expect(convertScore(75).huruf, 'B');
      expect(convertScore(70).huruf, 'BC');
      expect(convertScore(65).huruf, 'C');
      expect(convertScore(50).huruf, 'D');
      expect(convertScore(49.99).huruf, 'E');
      expect(isPassingGrade('C'), isTrue);
      expect(isPassingGrade('D'), isFalse);
      expect(
        weightedFinal(DosenThresholds.defaultWeights, {
          'tugas': 80,
          'uts': 75,
          'uas': 85,
        }),
        81.0,
      );
      expect(
        () => weightedFinal({'tugas': 50, 'uts': 30}, {'tugas': 80}),
        throwsArgumentError,
      );
    });

    test('plafon SKS dari IPS', () {
      expect(hitungPlafonSks(semester: 1, ips: null), 20);
      expect(hitungPlafonSks(semester: 2, ips: 4.0), 20);
      expect(hitungPlafonSks(semester: 3, ips: 3.2), 24);
      expect(hitungPlafonSks(semester: 3, ips: 2.7), 21);
      expect(hitungPlafonSks(semester: 3, ips: 2.1), 18);
      expect(hitungPlafonSks(semester: 5, ips: 1.7), 15);
      expect(hitungPlafonSks(semester: 5, ips: 1.2), 12);
    });

    test('SP level dan ambang kehadiran', () {
      expect(
        spLevel(ipsHistory: [1.9], semester: 3, totalSks: 60, hasProposal: false),
        'SP-1',
      );
      expect(
        spLevel(
          ipsHistory: [1.8, 1.7],
          semester: 4,
          totalSks: 70,
          hasProposal: false,
        ),
        'SP-2',
      );
      expect(
        spLevel(ipsHistory: [2.5], semester: 6, totalSks: 70, hasProposal: false),
        'SP-2',
      );
      expect(
        spLevel(ipsHistory: [2.5], semester: 12, totalSks: 120, hasProposal: false),
        'SP-3',
      );
      expect(
        spLevel(ipsHistory: [3.0], semester: 4, totalSks: 80, hasProposal: false),
        isNull,
      );
      expect(
        evaluateUas(total: 20, hadir: 15, dispensasi: 0).eligible,
        isTrue,
      );
      expect(
        evaluateUas(total: 20, hadir: 14, dispensasi: 1).percentage,
        75,
      );
      expect(
        evaluateUas(total: 20, hadir: 12, dispensasi: 0).eligible,
        isFalse,
      );
      expect(evaluateUas(total: 0, hadir: 0, dispensasi: 0).eligible, isTrue);
    });

    test('bentrok jadwal antar kelas', () {
      final bentrok = cekBentrokRencana(
        kodeKelas: const {'a': 'IF201-A', 'b': 'IF202-B', 'c': 'IF203-C'},
        kelasJadwal: const {
          'a': [('1', '08:00', '10:00')],
          'b': [('1', '09:30', '11:00')],
          'c': [('1', '10:00', '12:00')],
        },
      );
      expect(bentrok, hasLength(2));
      expect(bentrok.first, contains('IF201-A'));
      expect(bentrok.first, contains('IF202-B'));
      expect(bentrok.last, contains('IF202-B'));
      expect(bentrok.last, contains('IF203-C'));
    });
  });
}

const _kelasId = '90000000-0000-0000-0000-000000000001';
const _periodeId = '30000000-0000-0000-0000-000000000001';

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

  bool pengampuUtama = true;
  bool wali = true;
  bool nilaiLengkap = true;
  bool nilaiFinal = false;
  String? lastPresensiId;

  @override
  Future<PresensiKelas> presensiKelas(AppUser actor, String kelasId) async {
    calls.add('presensiKelas');
    return PresensiKelas(kelasId: _kelasId, items: [_pertemuan()]);
  }

  @override
  Future<bool> ownsPresensi(AppUser actor, String presensiId) async {
    calls.add('ownsPresensi');
    lastPresensiId = presensiId;
    return owns;
  }

  @override
  Future<PertemuanPresensi> buatPertemuan(
    AppUser actor,
    String kelasId,
    CreatePertemuanInput input,
  ) async {
    calls.add('buatPertemuan');
    return PertemuanPresensi(
      id: '94000000-0000-0000-0000-000000000001',
      kelasId: _kelasId,
      pertemuanKe: 2,
      tanggalPertemuan: input.tanggalPertemuan,
      topik: input.topik,
      metode: input.metode,
      idDosenPengajar: input.idDosenPengajar,
    );
  }

  @override
  Future<PertemuanPresensi> simpanRekap(
    AppUser actor,
    String presensiId,
    List<RekapInputItem> items,
  ) async {
    calls.add('simpanRekap');
    lastPresensiId = presensiId;
    return PertemuanPresensi(
      id: presensiId,
      kelasId: _kelasId,
      pertemuanKe: 1,
      tanggalPertemuan: DateTime(2025, 9, 1),
      rekap: [
        for (final it in items)
          RekapPresensiItem(
            krsId: it.krsId,
            npm: '2510100001',
            namaLengkap: 'Siti Aminah',
            status: it.status,
            keterangan: it.keterangan,
          ),
      ],
    );
  }

  @override
  Future<NilaiKelas> nilaiKelas(AppUser actor, String kelasId) async {
    calls.add('nilaiKelas');
    return _nilaiKelas();
  }

  @override
  Future<bool> isPengampuUtama(AppUser actor, String kelasId) async {
    calls.add('isPengampuUtama');
    return pengampuUtama;
  }

  @override
  Future<NilaiKelas> simpanNilai(
    AppUser actor,
    String kelasId,
    List<NilaiRowUpdate> rows,
  ) async {
    calls.add('simpanNilai');
    return _nilaiKelas(rows: rows);
  }

  @override
  Future<NilaiKelas> finalisasiNilai(AppUser actor, String kelasId) async {
    calls.add('finalisasiNilai');
    nilaiFinal = true;
    return _nilaiKelas();
  }

  @override
  Future<bool> isWali(AppUser actor, String npm) async => wali;

  @override
  Future<List<WaliKrsPlan>> waliKrsMenunggu(AppUser actor) async {
    calls.add('waliKrsMenunggu');
    return [
      WaliKrsPlan(
        npm: '2510100001',
        namaLengkap: 'Siti Aminah',
        periodeId: _periodeId,
        periodeNama: '2025/2026 Ganjil',
        semester: 3,
        ipsLalu: 3.2,
        rows: [
          WaliKrsRow(
            krsId: '95000000-0000-0000-0000-000000000001',
            kelasId: _kelasId,
            kodeKelas: 'IF201-A',
            namaMk: 'Pemrograman Web',
            sks: 3,
            status: 'MENUNGGU_APPROVAL',
            jadwal: const [
              WaliJadwalSlot(hari: 1, jamMulai: '08:00', jamSelesai: '10:30'),
            ],
          ),
        ],
      ),
    ];
  }

  @override
  Future<void> putusKrs(
    AppUser actor,
    String npm, {
    required String periodeId,
    required bool setujui,
    String? catatan,
  }) async {
    calls.add('putusKrs');
  }

  @override
  Future<List<WaliAsuhan>> waliAsuhan(AppUser actor) async {
    calls.add('waliAsuhan');
    return const [
      WaliAsuhan(
        npm: '2510100001',
        nama: 'Siti Aminah',
        prodi: 'Teknik Informatika',
        semester: 3,
        totalSks: 60,
        ipsHistory: [3.4, 3.2],
      ),
    ];
  }

  @override
  Future<List<BimbinganEntry>> bimbingan(AppUser actor, {String? npm}) async {
    calls.add('bimbingan');
    return [
      BimbinganEntry(
        id: '96000000-0000-0000-0000-000000000001',
        npm: '2510100001',
        namaMahasiswa: 'Siti Aminah',
        idDosen: '0101010101',
        idPeriodeAkademik: _periodeId,
        tanggalKonsultasi: DateTime(2025, 10, 1),
        topikBimbingan: 'Rencana studi',
        catatanDosen: 'Diskusi beban SKS',
        solusiRekomendasi: 'Ambil 21 SKS',
      ),
    ];
  }

  @override
  Future<BimbinganEntry> catatBimbingan(
    AppUser actor,
    CatatBimbinganInput input,
  ) async {
    calls.add('catatBimbingan');
    return BimbinganEntry(
      id: '96000000-0000-0000-0000-000000000002',
      npm: input.npm,
      namaMahasiswa: 'Siti Aminah',
      idDosen: '0101010101',
      idPeriodeAkademik: _periodeId,
      tanggalKonsultasi: input.tanggalKonsultasi ?? DateTime(2025, 10, 2),
      topikBimbingan: input.topikBimbingan,
      catatanDosen: input.catatanDosen,
      solusiRekomendasi: input.solusiRekomendasi,
    );
  }

  @override
  Future<PantauanRaw> pantauanRaw(AppUser actor, {String? periodeId}) async {
    calls.add('pantauanRaw');
    return PantauanRaw(
      kehadiran: [
        PantauanKehadiranRow(
          kelasId: _kelasId,
          kodeKelas: 'IF201-A',
          npm: '2510100001',
          nama: 'Siti Aminah',
          hadir: 8,
          izin: 1,
          sakit: 0,
          alpha: 3,
          dispensasi: 0,
          total: 12,
        ),
      ],
      nilai: [
        PantauanNilaiRow(
          kelasId: _kelasId,
          kodeKelas: 'IF201-A',
          namaMk: 'Pemrograman Web',
          npm: '2510100001',
          nama: 'Siti Aminah',
          huruf: 'B',
          sudahFinal: false,
        ),
      ],
      asuhan: const [
        WaliAsuhan(
          npm: '2510100001',
          nama: 'Siti Aminah',
          prodi: 'Teknik Informatika',
          semester: 3,
          totalSks: 60,
          ipsHistory: [1.8],
        ),
      ],
    );
  }

  PertemuanPresensi _pertemuan() => PertemuanPresensi(
    id: '94000000-0000-0000-0000-000000000001',
    kelasId: _kelasId,
    pertemuanKe: 1,
    tanggalPertemuan: DateTime(2025, 9, 1),
    topik: 'Pengenalan',
  );

  NilaiKelas _nilaiKelas({List<NilaiRowUpdate>? rows}) {
    final updated = rows == null ? null : {for (final r in rows) r.krsId: r};
    return NilaiKelas(
      kelasId: _kelasId,
      kodeKelas: 'IF201-A',
      namaMk: 'Pemrograman Web',
      sks: 3,
      pengampuUtama: pengampuUtama,
      status: nilaiFinal ? 'FINAL' : 'DRAFT',
      bobot: DosenThresholds.defaultWeights,
      periodeId: _periodeId,
      peserta: [
        NilaiPeserta(
          krsId: '95000000-0000-0000-0000-000000000001',
          npm: '2510100001',
          namaLengkap: 'Siti Aminah',
          nilaiTugas: updated?['95000000-0000-0000-0000-000000000001']
                  ?.nilaiTugas ??
              (nilaiLengkap ? 80 : null),
          nilaiUts: updated?['95000000-0000-0000-0000-000000000001']
                  ?.nilaiUts ??
              (nilaiLengkap ? 75 : null),
          nilaiUas: updated?['95000000-0000-0000-0000-000000000001']
                  ?.nilaiUas ??
              (nilaiLengkap ? 85 : null),
          nilaiAkhir: updated?['95000000-0000-0000-0000-000000000001']
                  ?.nilaiAkhir ??
              (nilaiLengkap ? 81.5 : null),
          hurufNilai: updated?['95000000-0000-0000-0000-000000000001']
                  ?.hurufNilai ??
              (nilaiLengkap ? 'AB' : null),
          bobotNilai: updated?['95000000-0000-0000-0000-000000000001']
                  ?.bobotNilai ??
              (nilaiLengkap ? 3.5 : null),
          sudahFinal: nilaiFinal,
        ),
      ],
    );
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
