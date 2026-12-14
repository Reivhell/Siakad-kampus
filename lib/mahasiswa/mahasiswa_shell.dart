import 'package:flutter/material.dart';

import 'pages/mahasiswa_attendance_page.dart';
import 'pages/mahasiswa_grades_page.dart';
import 'pages/mahasiswa_home_page.dart';
import 'pages/mahasiswa_krs_page.dart';
import 'pages/mahasiswa_schedule_page.dart';

/// Shell peran Mahasiswa — sumber data sama dengan modul Admin.
///
/// ≥1024: panel navigasi samping. 600–1023: NavigationRail.
/// <600: AppBar + NavigationBar 5 tab.
class MahasiswaShell extends StatefulWidget {
  final String npm;
  final String nama;
  final VoidCallback? onLogout;

  const MahasiswaShell({
    super.key,
    required this.npm,
    this.nama = '',
    this.onLogout,
  });

  @override
  State<MahasiswaShell> createState() => _MahasiswaShellState();
}

class _MahasiswaShellState extends State<MahasiswaShell> {
  int _index = 0;

  static const _destinations = [
    (label: 'Beranda', icon: Icons.home_outlined, selected: Icons.home),
    (label: 'KRS', icon: Icons.fact_check_outlined, selected: Icons.fact_check),
    (
      label: 'Jadwal',
      icon: Icons.calendar_month_outlined,
      selected: Icons.calendar_month,
    ),
    (label: 'Nilai', icon: Icons.grade_outlined, selected: Icons.grade),
    (
      label: 'Presensi',
      icon: Icons.how_to_reg_outlined,
      selected: Icons.how_to_reg,
    ),
  ];

  List<Widget> get _pages => [
    MahasiswaHomePage(npm: widget.npm, fallbackName: widget.nama),
    MahasiswaKrsPage(npm: widget.npm, fallbackName: widget.nama),
    MahasiswaSchedulePage(npm: widget.npm, fallbackName: widget.nama),
    MahasiswaGradesPage(npm: widget.npm, fallbackName: widget.nama),
    MahasiswaAttendancePage(npm: widget.npm, fallbackName: widget.nama),
  ];

  void _go(int i) {
    if (i == _index) return;
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final content = IndexedStack(index: _index, children: _pages);

    if (width >= 1024) {
      return Scaffold(
        body: Row(
          children: [
            SizedBox(
              width: 260,
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                child: Column(
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 20, 20, 12),
                      child: _Brand(),
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                        itemCount: _destinations.length,
                        itemBuilder: (_, i) {
                          final d = _destinations[i];
                          final selected = i == _index;
                          return ListTile(
                            selected: selected,
                            selectedTileColor: Theme.of(context)
                                .colorScheme
                                .secondaryContainer,
                            shape: const StadiumBorder(),
                            leading: Icon(selected ? d.selected : d.icon),
                            title: Text(d.label),
                            onTap: () => _go(i),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: Column(
                children: [
                  _TopHeader(label: widget.nama, onLogout: widget.onLogout),
                  Expanded(child: content),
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
                selectedIndex: _index,
                onDestinationSelected: _go,
                labelType: width < 840
                    ? NavigationRailLabelType.none
                    : NavigationRailLabelType.all,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      Icons.person_rounded,
                      color: Theme.of(context).colorScheme.onPrimary,
                      size: 22,
                    ),
                  ),
                ),
                destinations: [
                  for (final d in _destinations)
                    NavigationRailDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selected),
                      label: Text(d.label),
                    ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: Column(
                  children: [
                    _TopHeader(label: widget.nama, onLogout: widget.onLogout),
                    Expanded(child: content),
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
        title: const Text('SIAKAD Mahasiswa'),
        actions: [
          _AccountMenu(label: widget.nama, onLogout: widget.onLogout),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(top: false, child: content),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _go,
        destinations: [
          for (final d in _destinations)
            NavigationDestination(
              icon: Icon(d.icon),
              selectedIcon: Icon(d.selected),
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
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            Icons.person_rounded,
            color: Theme.of(context).colorScheme.onPrimary,
            size: 22,
          ),
        ),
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
              Text('Mahasiswa', style: Theme.of(context).textTheme.labelSmall),
            ],
          ),
        ),
      ],
    );
  }
}

class _TopHeader extends StatelessWidget {
  final String label;
  final VoidCallback? onLogout;

  const _TopHeader({required this.label, this.onLogout});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Ruang Mahasiswa',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          _AccountMenu(label: label, onLogout: onLogout),
        ],
      ),
    );
  }
}

class _AccountMenu extends StatelessWidget {
  final String label;
  final VoidCallback? onLogout;

  const _AccountMenu({required this.label, this.onLogout});

  @override
  Widget build(BuildContext context) {
    final initial = label.trim().isEmpty ? 'M' : label.trim()[0].toUpperCase();
    final avatar = CircleAvatar(child: Text(initial));
    final logout = onLogout;
    if (logout == null) return avatar;
    return PopupMenuButton<String>(
      tooltip: 'Akun',
      offset: const Offset(0, 48),
      onSelected: (v) {
        if (v == 'logout') logout();
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'logout', child: Text('Keluar')),
      ],
      child: avatar,
    );
  }
}
