import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:siakad_kampus/admin/core/admin_api_scope.dart';
import 'package:siakad_kampus/admin/pages/admin_dashboard_page.dart';
import 'package:siakad_kampus/app/theme/siakad_theme.dart';

import 'support/fake_api.dart';

Widget _wrap(Widget child) => MaterialApp(
  theme: SiakadTheme.light,
  home: AdminApiScope(
    apiClient: fakeApiClient(),
    auth: null,
    userLabel: 'A',
    child: Scaffold(body: child),
  ),
);

Future<void> _setSurface(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() => tester.view.resetPhysicalSize());
}

void main() {
  testWidgets('dashboard render KPI + status operasional (desktop)', (
    tester,
  ) async {
    await _setSurface(tester, const Size(1280, 2200));
    await tester.pumpWidget(_wrap(const AdminDashboardPage()));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();

    expect(find.text('Mahasiswa Aktif'), findsOneWidget);
    expect(find.text('Status Operasional'), findsOneWidget);
    expect(find.text('KRS menunggu persetujuan'), findsOneWidget);
    expect(find.text('Periode Aktif'), findsOneWidget);
  });

  testWidgets('mobile <600 pakai carousel KPI horizontal', (tester) async {
    await _setSurface(tester, const Size(390, 1600));
    await tester.pumpWidget(_wrap(const AdminDashboardPage()));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();

    expect(find.text('Mahasiswa Aktif'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is ListView && w.scrollDirection == Axis.horizontal,
      ),
      findsOneWidget,
    );
  });

  testWidgets('presentation mode samarkan angka sensitif', (tester) async {
    await _setSurface(tester, const Size(1280, 2200));
    await tester.pumpWidget(_wrap(const AdminDashboardPage()));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mode normal'));
    await tester.pumpAndSettle();
    expect(find.text('Mode presentasi'), findsOneWidget);
    expect(find.text('1420'), findsNothing);
  });
}
