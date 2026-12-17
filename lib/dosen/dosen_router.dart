import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../app/theme/siakad_theme.dart';
import '../shared/api_client.dart';
import 'dosen_shell.dart';
import 'pages/dosen_home_page.dart';
import 'pages/dosen_kelas_page.dart';
import 'pages/dosen_nilai_page.dart';
import 'pages/dosen_pantauan_page.dart';
import 'pages/dosen_presensi_page.dart';
import 'pages/dosen_profil_page.dart';
import 'pages/dosen_wali_page.dart';

/// Router portal dosen — dipasang dari `RoleGate` saat peran = DOSEN.
class DosenRouter extends StatefulWidget {
  final String nidn;
  final String nama;
  final ApiClient apiClient;
  final VoidCallback onLogout;

  const DosenRouter({
    super.key,
    required this.nidn,
    required this.nama,
    required this.apiClient,
    required this.onLogout,
  });

  @override
  State<DosenRouter> createState() => _DosenRouterState();
}

class _DosenRouterState extends State<DosenRouter> {
  late final GoRouter _router = GoRouter(
    initialLocation: '/dosen',
    routes: [
      ShellRoute(
        builder: (context, state, child) => DosenShell(
          currentPath: state.uri.path,
          nama: widget.nama.isNotEmpty ? widget.nama : widget.nidn,
          onLogout: widget.onLogout,
          apiClient: widget.apiClient,
          child: child,
        ),
        routes: [
          GoRoute(
            path: '/dosen',
            builder: (_, _) => DosenHomePage(
              nidn: widget.nidn,
              apiClient: widget.apiClient,
            ),
          ),
          GoRoute(
            path: '/dosen/kelas',
            builder: (_, _) => DosenKelasPage(
              nidn: widget.nidn,
              apiClient: widget.apiClient,
            ),
          ),
          GoRoute(
            path: '/dosen/presensi',
            builder: (_, _) => DosenPresensiPage(
              nidn: widget.nidn,
              apiClient: widget.apiClient,
            ),
          ),
          GoRoute(
            path: '/dosen/nilai',
            builder: (_, _) => DosenNilaiPage(
              nidn: widget.nidn,
              apiClient: widget.apiClient,
            ),
          ),
          GoRoute(
            path: '/dosen/wali',
            builder: (_, _) => DosenWaliPage(
              nidn: widget.nidn,
              apiClient: widget.apiClient,
            ),
          ),
          GoRoute(
            path: '/dosen/pantauan',
            builder: (_, _) => DosenPantauanPage(
              nidn: widget.nidn,
              apiClient: widget.apiClient,
            ),
          ),
          GoRoute(
            path: '/dosen/profil',
            builder: (_, _) => DosenProfilPage(
              nidn: widget.nidn,
              apiClient: widget.apiClient,
            ),
          ),
        ],
      ),
    ],
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'SIAKAD · Dosen',
    theme: SiakadTheme.light,
    darkTheme: SiakadTheme.dark,
    routerConfig: _router,
    debugShowCheckedModeBanner: false,
  );
}
