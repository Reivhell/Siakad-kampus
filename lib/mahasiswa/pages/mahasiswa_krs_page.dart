import 'package:flutter/material.dart';

import '../../admin/models/krs.dart';
import '../../admin/widgets/admin_page.dart';
import '../../admin/widgets/bezel_card.dart';
import '../../admin/widgets/section_header.dart';
import '../../admin/widgets/status_badge.dart';
import '../models/mahasiswa_data.dart';

/// KRS mahasiswa — baca saja, dari entri yang sama dengan monitoring Admin.
class MahasiswaKrsPage extends StatelessWidget {
  final String npm;
  final String fallbackName;

  const MahasiswaKrsPage({
    super.key,
    required this.npm,
    required this.fallbackName,
  });

  @override
  Widget build(BuildContext context) {
    final profile = profileFor(npm, fallbackName: fallbackName);
    final rows = krsFor(npm);
    final sks = totalSks(rows);
    final plafon = profile.ips == null
        ? null
        : calculateMaxSks(semester: profile.semester, ips: profile.ips);
    final lock = plafon == null ? null : lockCheck(sks, plafon);

    return AdminPageBody(
      eyebrow: 'Mahasiswa / KRS',
      title: 'Kartu Rencana Studi',
      subtitle:
          '${profile.nama} • ${profile.npm} • Semester ${profile.semester}',
      children: [
        BezelCard(
          child: Wrap(
            spacing: 24,
            runSpacing: 12,
            children: [
              _Metric(label: 'SKS diambil', value: '$sks'),
              _Metric(
                label: 'Plafon IPS',
                value: plafon == null ? '—' : '$plafon',
              ),
              _Metric(label: 'Jumlah MK', value: '${rows.length}'),
            ],
          ),
        ),
        if (lock != null) ...[
          const SizedBox(height: 12),
          BezelCard(
            child: Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(lock)),
              ],
            ),
          ),
        ],
        const SizedBox(height: 24),
        const SectionHeader(
          eyebrow: 'Rincian',
          title: 'Mata Kuliah Diambil',
          subtitle: 'Status persetujuan mengikuti monitoring KRS Admin.',
        ),
        const SizedBox(height: 12),
        if (rows.isEmpty)
          const AdminEmpty(
            icon: Icons.fact_check_outlined,
            title: 'Belum mengambil mata kuliah',
            subtitle: 'KRS diisi pada periode pengisian yang dibuka Admin.',
          )
        else
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: BezelCard(
                child: AdminListRow(
                  leading: CircleAvatar(
                    child: Text(
                      r.mk?.kode.substring(0, 2) ?? '—',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  title: Text(
                    '[${r.mk?.kode ?? '—'}] ${r.mk?.nama ?? 'Kelas ${r.kelas?.kode ?? '-'}'}',
                  ),
                  subtitle: Text(
                    '${r.sks} SKS • Kelas ${r.kelas?.kode ?? '—'} • '
                    'PA: ${r.entry.paApproved ? 'disetujui' : 'belum disetujui'}',
                  ),
                  trailing: StatusBadge(
                    label: statusKrsLabel(r.entry.status),
                    tone: switch (r.entry.status) {
                      'AKTIF' => BadgeTone.success,
                      'MENUNGGU_APPROVAL' => BadgeTone.pending,
                      'BATAL' || 'MENGUNDURKAN_DIRI' => BadgeTone.danger,
                      _ => BadgeTone.neutral,
                    },
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  final String label;
  final String value;

  const _Metric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        Text(
          value,
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ],
    );
  }
}
