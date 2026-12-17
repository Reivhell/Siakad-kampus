import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../admin/widgets/bezel_card.dart';
import '../../shared/api_client.dart';
import 'models/dosen_data.dart';
import 'models/dosen_nav.dart';

/// Shell responsif portal dosen (`Dosen.md` §5.1).
///
/// Mengikuti pola `MahasiswaShell`: panel samping pada ≥1024 px,
/// `NavigationRail` pada 600–1023 px, dan `NavigationBar` 5 tab di bawah
/// 600 px. Profile bukan destinasi utama — dibuka dari menu akun.
class DosenShell extends StatelessWidget {
  final String currentPath;
  final Widget child;
  final String nama;
  final VoidCallback onLogout;

  /// Disiapkan untuk F2 (endpoint tulis dosen). Belum dipakai di F1.
  final ApiClient? apiClient;

  const DosenShell({
    super.key,
    required this.currentPath,
    required this.child,
    required this.nama,
    required this.onLogout,
    this.apiClient,
  });

  int get _idx => dosenNavIndexForPath(currentPath);

  String get _title {
    if (currentPath == '/dosen/profil') return 'Profil';
    if (currentPath == '/dosen/pantauan') return 'Pantauan';
    return dosenDestinations[_idx].label;
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final periode = periodeAktif()?.nama ?? 'Periode aktif';
    void go(String path) {
      if (currentPath != path) context.go(path);
    }

    if (width >= 1024) {
      return Scaffold(
        body: Row(
          children: [
            SizedBox(
              width: 280,
              child: _SidePanel(
                idx: _idx,
                nama: nama,
                onSelect: go,
                onLogout: onLogout,
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: Column(
                children: [
                  _TopBar(nama: nama, periode: periode, onLogout: onLogout),
                  Expanded(child: child),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (width >= 600) {
      return Scaffold(
        body: SafeArea(
          top: false,
          child: Row(
            children: [
              NavigationRail(
                selectedIndex: _idx,
                onDestinationSelected: (i) => go(dosenDestinations[i].path),
                labelType: NavigationRailLabelType.all,
                groupAlignment: -1.0,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: _BrandMark(size: 40),
                ),
                destinations: [
                  for (final d in dosenDestinations)
                    NavigationRailDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selectedIcon),
                      label: Text(d.label),
                    ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: Column(
                  children: [
                    _TopBar(nama: nama, periode: periode, onLogout: onLogout),
                    Expanded(child: child),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _title == 'Beranda' ? 'SIAKAD · Dosen' : 'SIAKAD · $_title',
        ),
        actions: [
          _AccountMenu(nama: nama, onLogout: onLogout),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(top: false, child: child),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _idx,
        onDestinationSelected: (i) => go(dosenDestinations[i].path),
        destinations: [
          for (final d in dosenDestinations)
            NavigationDestination(
              icon: Icon(d.icon),
              selectedIcon: Icon(d.selectedIcon),
              label: d.label,
            ),
        ],
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const _BrandMark(size: 40),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'SIAKAD',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(letterSpacing: 1.5),
              ),
              Text(
                'Portal Dosen',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BrandMark extends StatelessWidget {
  final double size;

  const _BrandMark({required this.size});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: cs.primary,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(Icons.school_rounded, color: cs.onPrimary, size: size * 0.55),
    );
  }
}

class _SidePanel extends StatelessWidget {
  final int idx;
  final String nama;
  final void Function(String) onSelect;
  final VoidCallback onLogout;

  const _SidePanel({
    required this.idx,
    required this.nama,
    required this.onSelect,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surface,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: _Brand(),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
              itemCount: dosenDestinations.length,
              itemBuilder: (_, i) {
                final d = dosenDestinations[i];
                final selected = i == idx;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  child: ListTile(
                    selected: selected,
                    selectedTileColor: cs.secondaryContainer,
                    shape: const StadiumBorder(),
                    leading: Icon(selected ? d.selectedIcon : d.icon),
                    title: Text(d.label),
                    onTap: () => onSelect(d.path),
                  ),
                );
              },
            ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(12),
            child: ListTile(
              leading: const Icon(Icons.logout),
              title: Text('Keluar ($nama)'),
              shape: const StadiumBorder(),
              onTap: onLogout,
            ),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final String nama;
  final String periode;
  final VoidCallback onLogout;

  const _TopBar({
    required this.nama,
    required this.periode,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      child: Row(
        children: [
          BezelCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.event_available, size: 16, color: cs.primary),
                const SizedBox(width: 8),
                Text(periode, style: Theme.of(context).textTheme.labelLarge),
              ],
            ),
          ),
          const Spacer(),
          Text(nama, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(width: 8),
          _AccountMenu(nama: nama, onLogout: onLogout),
        ],
      ),
    );
  }
}

class _AccountMenu extends StatelessWidget {
  final String nama;
  final VoidCallback onLogout;

  const _AccountMenu({required this.nama, required this.onLogout});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      tooltip: 'Akun',
      onSelected: (v) {
        if (v == 'profil') context.go('/dosen/profil');
        if (v == 'keluar') onLogout();
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'profil', child: Text('Profil')),
        PopupMenuItem(value: 'keluar', child: Text('Keluar')),
      ],
      child: CircleAvatar(
        radius: 16,
        backgroundColor: cs.primary.withValues(alpha: 0.12),
        child: Text(
          nama.isEmpty ? 'D' : nama.substring(0, 1).toUpperCase(),
          style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
