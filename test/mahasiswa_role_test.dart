import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:siakad_kampus/admin/models/krs_seed.dart';
import 'package:siakad_kampus/app/theme/siakad_theme.dart';
import 'package:siakad_kampus/features/mahasiswa/providers/mahasiswa_providers.dart';
import 'package:siakad_kampus/mahasiswa/mahasiswa_shell.dart';
import 'package:siakad_kampus/mahasiswa/models/mahasiswa_data.dart';
import 'package:siakad_kampus/shared/app_session.dart';
import 'package:siakad_kampus/shared/auth_service.dart';
import 'package:siakad_kampus/shared/login/role_gate.dart';
import 'package:siakad_kampus/shared/secure_storage.dart';

import 'support/fake_api.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SecureStorage.init();
  });

  test('KRS mahasiswa membaca seed yang sama dengan Admin', () {
    final adminRows = seedKrs().where((e) => e.npm == '2410010015');
    final mhsRows = krsFor('2410010015');
    expect(mhsRows.length, adminRows.length);
    expect(mhsRows.single.entry.kelasId, adminRows.single.kelasId);
    expect(mhsRows.single.mk?.kode, 'TI301');
    expect(jadwalFor('2410010015'), isNotEmpty);
  });

  test('nilai hanya tampil untuk kelas yang sudah finalisasi', () {
    final belum = nilaiFor('2410010015');
    expect(belum.every((n) => !n.finalisasi), isTrue);

    final finalRows = nilaiFor('2410010034');
    expect(finalRows.single.huruf, 'B');
    expect(ipsFor(finalRows), 3.0);
  });

  test('presensi memakai ambang UAS yang sama dengan Admin', () {
    final dinda = presensiFor('2410010022').single;
    expect(dinda.eligibility?.percentage, closeTo(70.0, 0.01));
    expect(dinda.eligibility?.eligible, isFalse);

    final nurul = presensiFor('2410010050').single;
    expect(nurul.eligibility?.eligible, isTrue);
  });

  for (final size in const [Size(390, 844), Size(1280, 900)]) {
    testWidgets('shell mahasiswa render bersih ${size.width.toInt()}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentIdentifierProvider.overrideWithValue('2410010016'),
          ],
          child: MaterialApp(
            theme: SiakadTheme.light,
            home: MahasiswaShell(
              currentPath: '/mahasiswa',
              child: const SizedBox.shrink(),
              onLogout: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Beranda'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('RoleGate mengarahkan MAHASISWA ke MahasiswaShell', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final apiClient = fakeApiClient();
    final auth = AuthService(apiClient: apiClient);
    auth.setSession(
      const AppSession(
        npm: '2410010016',
        role: AppRole.mahasiswa,
        token: 'test-token',
        user: {
          'nama_lengkap': 'Reza Pratama',
          'roles': ['MAHASISWA'],
        },
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: RoleGate(apiClient: apiClient, auth: auth),
      ),
    );
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();

    expect(find.byType(MahasiswaShell), findsOneWidget);
    expect(find.textContaining('Halo, Reza Pratama'), findsOneWidget);
  });
}
