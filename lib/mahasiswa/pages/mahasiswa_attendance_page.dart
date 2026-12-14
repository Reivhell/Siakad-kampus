import 'package:flutter/material.dart';

import '../../admin/widgets/admin_page.dart';
import '../../admin/widgets/bezel_card.dart';
import '../../admin/widgets/section_header.dart';
import '../../admin/widgets/status_badge.dart';
import '../models/mahasiswa_data.dart';

/// Presensi mahasiswa — eligibility UAS dihitung fungsi yang sama dengan
/// layar Monitoring Presensi Admin (ambang 75%).
class MahasiswaAttendancePage extends StatelessWidget {
  final String npm;
  final String fallbackName;

  const MahasiswaAttendancePage({
    super.key,
    required this.npm,
    required this.fallbackName,
  });

  @override
  Widget build(BuildContext context) {
    final profile = profileFor(npm, fallbackName: fallbackName);
    final rows = presensiFor(npm);
    final warnings = rows
        .where((r) => r.eligibility?.eligible == false)
        .toList();

    return AdminPageBody(
      eyebrow: 'Mahasiswa / Presensi',
      title: 'Presensi Perkuliahan',
      subtitle: '${profile.nama} • ${profile.npm}',
      children: [
        if (warnings.isNotEmpty) ...[
          BezelCard(
            child: Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${warnings.length} mata kuliah di bawah 75% — '
                    'tidak berhak mengikuti UAS tanpa dispensasi.',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        const SectionHeader(
          eyebrow: 'Rincian',
          title: 'Kehadiran per Mata Kuliah',
          subtitle: 'Ambang UAS 75% • sumber data monitoring Admin.',
        ),
        const SizedBox(height: 12),
        if (rows.isEmpty)
          const AdminEmpty(
            icon: Icons.how_to_reg_outlined,
            title: 'Belum ada data presensi',
            subtitle: 'Presensi dicatat dosen setiap pertemuan.',
          )
        else
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: BezelCard(
                child: AdminListRow(
                  title: Text(
                    r.kelas?.mkNama ??
                        r.kelas?.kode ??
                        r.skrining?.kelasId ??
                        'Mata kuliah',
                  ),
                  subtitle: Text(
                    'Hadir ${r.skrining?.hadir ?? 0}/'
                    '${r.skrining?.total ?? 0} pertemuan • '
                    '${r.kelas?.dosen ?? 'Dosen pengampu'}',
                  ),
                  trailing: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      StatusBadge(
                        label:
                            '${(r.eligibility?.percentage ?? 0).toStringAsFixed(1)}%',
                        tone: r.eligibility?.eligible == true
                            ? BadgeTone.success
                            : BadgeTone.danger,
                      ),
                      StatusBadge(
                        label: r.eligibility?.eligible == true
                            ? 'Boleh UAS'
                            : 'Tidak berhak UAS',
                        tone: r.eligibility?.eligible == true
                            ? BadgeTone.success
                            : BadgeTone.danger,
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }
}
