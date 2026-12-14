import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:siakad_kampus/admin/models/attendance_seed.dart';
import 'package:siakad_kampus/admin/models/scheduling_seed.dart';
import 'package:siakad_kampus/app/theme/siakad_theme.dart';
import 'package:siakad_kampus/dosen/dosen_router.dart';
import 'package:siakad_kampus/dosen/models/dosen_data.dart';
import 'package:siakad_kampus/dosen/pages/dosen_home_page.dart';
import 'package:siakad_kampus/shared/app_session.dart';
import 'package:siakad_kampus/shared/auth_service.dart';
import 'package:siakad_kampus/shared/login/role_gate.dart';
import 'package:siakad_kampus/shared/secure_storage.dart';

import 'support/fake_api.dart';

const nidnDemo = '0412088501';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SecureStorage.init();
  });

  test('dosen membaca kelas yang sama dengan seed Admin', () {
    final adminRows = seedKelas().where((k) => k.dosenIds.contains(nidnDemo));
    final kelas = kelasAmpuanFor(nidnDemo);

    expect(kelas.length, adminRows.length);
    expect(kelas.single.kelas.id, 'kl-ti101a');
    expect(kelas.single.kode, 'TI101-A');
    expect(kelas.single.utama, isTrue);
    expect(kelas.single.sks, 3);
  });

  test('dashboard dosen menurunkan KPI dari seed yang sama', () {
    final d = dashboardDosen(nidnDemo);

    expect(d.profile?.nama, 'Dr. Aris Munandar');
    expect(d.periode?.nama, 'Ganjil 2025/2026');
    expect(d.kelas.length, 1);
    expect(d.totalSks, 3);
    expect(d.jadwal, isNotEmpty);
    expect(d.asuhan.single.mahasiswa.npm, '2610010001');
    expect(d.antreanApproval, 0);
  });

  test(
    'peserta sah hanya KRS AKTIF dan rekap presensi memakai ambang Admin',
    () {
      // Seed `kl-ti101a` punya 2 KRS DRAFT → belum ada peserta sah.
      expect(pesertaAktifKelas('kl-ti101a'), isEmpty);
      expect(nilaiKelasFor('kl-ti101a')?.finalisasi, isTrue);

      final skrining = skriningKelasFor('kl-ti101a');
      final adminSkrining = seedSkrining()
          .where((s) => s.kelasId == 'kl-ti101a')
          .length;
      expect(skrining.length, adminSkrining);
      expect(skrining.any((s) => s.berisiko), isTrue);
    },
  );

  testWidgets('RoleGate mengarahkan DOSEN ke dasbor dosen', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final apiClient = fakeApiClient();
    final auth = AuthService(apiClient: apiClient);
    auth.setSession(
      const AppSession(
        npm: nidnDemo,
        role: AppRole.dosen,
        token: 'test-token',
        user: {
          'nama_lengkap': 'Dr. Aris Munandar',
          'roles': ['DOSEN'],
        },
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: SiakadTheme.light,
        home: RoleGate(apiClient: apiClient, auth: auth),
      ),
    );
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();

    expect(find.byType(DosenRouter), findsOneWidget);
    expect(find.byType(DosenHomePage), findsOneWidget);
    expect(find.textContaining('Dr. Aris Munandar'), findsWidgets);
    expect(find.textContaining('TI101-A'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dasbor dosen render di layar HP tanpa overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        theme: SiakadTheme.light,
        home: DosenHomePage(nidn: nidnDemo),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Dr. Aris Munandar'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
