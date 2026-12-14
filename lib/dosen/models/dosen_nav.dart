import 'package:flutter/material.dart';

/// Destinasi portal Dosen (`Dosen.md` §5.1).
///
/// Urutan ini dipakai panel samping desktop, rail tablet, dan navigasi bawah
/// mobile sekaligus — jangan menduplikasi daftar di shell.
class DosenDestination {
  final String label;
  final String path;
  final IconData icon;
  final IconData selectedIcon;

  const DosenDestination(this.label, this.path, this.icon, this.selectedIcon);
}

const dosenDestinations = [
  DosenDestination('Beranda', '/dosen', Icons.home_outlined, Icons.home),
  DosenDestination('Kelas', '/dosen/kelas', Icons.class_outlined, Icons.class_),
  DosenDestination(
    'Presensi',
    '/dosen/presensi',
    Icons.fact_check_outlined,
    Icons.fact_check,
  ),
  DosenDestination('Nilai', '/dosen/nilai', Icons.grade_outlined, Icons.grade),
  DosenDestination(
    'Wali',
    '/dosen/wali',
    Icons.supervisor_account_outlined,
    Icons.supervisor_account,
  ),
];

int dosenNavIndexForPath(String path) {
  final i = dosenDestinations.indexWhere((d) => d.path == path);
  return i < 0 ? 0 : i;
}
