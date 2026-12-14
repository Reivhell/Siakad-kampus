import 'package:flutter/material.dart';

import '../../admin/models/scheduling.dart';
import '../../admin/widgets/admin_page.dart';
import '../../admin/widgets/bezel_card.dart';
import '../../admin/widgets/section_header.dart';
import '../../admin/widgets/status_badge.dart';
import '../models/mahasiswa_data.dart';

/// Jadwal kuliah mingguan mahasiswa, dari slot yang sama dengan Admin.
class MahasiswaSchedulePage extends StatelessWidget {
  final String npm;
  final String fallbackName;

  const MahasiswaSchedulePage({
    super.key,
    required this.npm,
    required this.fallbackName,
  });

  @override
  Widget build(BuildContext context) {
    final profile = profileFor(npm, fallbackName: fallbackName);
    final rows = jadwalFor(npm);
    final byDay = <int, List<JadwalView>>{};
    for (final r in rows) {
      byDay.putIfAbsent(r.slot.hari, () => []).add(r);
    }

    return AdminPageBody(
      eyebrow: 'Mahasiswa / Jadwal',
      title: 'Jadwal Kuliah',
      subtitle: '${profile.nama} • ${profile.npm}',
      children: [
        if (rows.isEmpty)
          const AdminEmpty(
            icon: Icons.event_busy_outlined,
            title: 'Belum ada jadwal',
            subtitle: 'Jadwal muncul setelah kelas KRS ditetapkan Admin.',
          )
        else
          for (final day in byDay.keys.toList()..sort())
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(
                    eyebrow: 'Hari',
                    title: dayNames[day] ?? 'Hari $day',
                    subtitle: '${byDay[day]!.length} kelas',
                  ),
                  const SizedBox(height: 8),
                  for (final r in byDay[day]!)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: BezelCard(
                        child: AdminListRow(
                          leading: SizedBox(
                            width: 92,
                            child: Text(
                              '${fmtTime(r.slot.mulai)}\n'
                              '${fmtTime(r.slot.selesai)}',
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                            ),
                          ),
                          title: Text(
                            r.krs.mk?.nama ?? r.krs.kelas?.kode ?? 'Kelas',
                          ),
                          subtitle: Text(
                            '${r.ruang?.nama ?? 'Ruang belum diatur'} • '
                            '${r.ruang?.gedung ?? '—'}',
                          ),
                          trailing: StatusBadge(
                            label: r.krs.kelas?.kode ?? '—',
                            tone: BadgeTone.info,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
      ],
    );
  }
}
