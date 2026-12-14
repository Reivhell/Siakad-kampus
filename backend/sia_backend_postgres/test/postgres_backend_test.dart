import 'dart:io';

import 'package:sia_backend_core/sia_backend_core.dart';
import 'package:sia_backend_postgres/sia_backend_postgres.dart';
import 'package:test/test.dart';

void main() {
  final url = Platform.environment['SIAKAD_TEST_DATABASE_URL'];
  final skip = url == null ? 'Set SIAKAD_TEST_DATABASE_URL to run.' : false;

  group('PostgresBackend', () {
    late PostgresBackend backend;

    setUpAll(() {
      backend = PostgresBackend(
        url ?? 'postgresql://postgres@127.0.0.1:5432/siakad_test',
      );
    });

    tearDownAll(() => backend.close());

    test('authenticates seeded admin and reads roles', () async {
      final user = await backend.authenticate(
        'admin@kampus.ac.id',
        'Admin#12345',
      );
      expect(user, isNotNull);
      expect(user!.isAdmin, isTrue);
    }, skip: skip);

    test('rejects wrong password', () async {
      final user = await backend.authenticate('admin@kampus.ac.id', 'wrong');
      expect(user, isNull);
    }, skip: skip);

    test('accepts email login for dosen and mahasiswa', () async {
      final dosen = await backend.authenticate(
        'dosen@kampus.ac.id',
        'Dosen#12345',
      );
      expect(dosen, isNotNull);
      expect(dosen!.roles, contains('DOSEN'));

      final mhs = await backend.authenticate(
        'mahasiswa@kampus.ac.id',
        'Mhs#12345',
      );
      expect(mhs, isNotNull);
      expect(mhs!.roles, contains('MAHASISWA'));
    }, skip: skip);

    test('keeps NPM and NIDN bound to the right role', () async {
      expect(await backend.authenticate('2510100001', 'Mhs#12345'), isNotNull);
      expect(
        await backend.authenticate('0101010101', 'Dosen#12345'),
        isNotNull,
      );
      expect(await backend.authenticate('2510100001', 'Admin#12345'), isNull);
      expect(await backend.authenticate('0101010101', 'Mhs#12345'), isNull);
    }, skip: skip);

    test('lists users under RLS as admin', () async {
      final admin = (await backend.authenticate(
        'admin@kampus.ac.id',
        'Admin#12345',
      ))!;
      final page = await backend.list(admin, const PageRequest(limit: 5));
      expect(page.total, greaterThan(0));
      expect(page.items, isNotEmpty);
    }, skip: skip);

    test('student cannot see other students', () async {
      final student = (await backend.authenticate('2510100001', 'Mhs#12345'))!;
      final page = await backend.listMahasiswa(student, const PageRequest());
      expect(page.items.map((e) => e.npm), contains('2510100001'));
      expect(page.items.length, 1);
    }, skip: skip);

    test(
      'dosen only reads owned classes, participants, and schedule',
      () async {
        final dosen = (await backend.authenticate(
          'dosen@kampus.ac.id',
          'Dosen#12345',
        ))!;
        expect(dosen.roles, contains('DOSEN'));

        final data = await backend.kelas(dosen);
        expect(data.periode.aktif, isTrue);
        expect(data.items.map((k) => k.kode), ['IF201-A']);

        final kelas = data.items.single;
        expect(kelas.nilaiStatus, 'FINAL');
        expect(kelas.pesertaAktif, 1);

        expect(await backend.ownsKelas(dosen, kelas.id), isTrue);
        expect(
          await backend.ownsKelas(
            dosen,
            '00000000-0000-0000-0000-000000000000',
          ),
          isFalse,
        );

        final peserta = await backend.peserta(dosen, kelas.id);
        expect(peserta.map((p) => p.npm), ['2510100001']);

        final jadwal = await backend.jadwal(dosen, kelasId: kelas.id);
        expect(jadwal.single.hari, 1);
        expect(jadwal.single.jamMulai, '08:00');
        expect(jadwal.single.jamSelesai, '10:30');
        expect(jadwal.single.kodeRuang, 'LAB-1');

        final dashboard = await backend.dashboard(dosen);
        expect(dashboard.profil?.nidn, '0101010101');
        expect(dashboard.totalSks, greaterThan(0));
        expect(dashboard.kelasBelumFinal, 0);
      },
      skip: skip,
    );
  });
}
