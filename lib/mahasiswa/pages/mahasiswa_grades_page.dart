import 'package:flutter/material.dart';

import '../../admin/widgets/admin_page.dart';
import '../../admin/widgets/bezel_card.dart';
import '../../admin/widgets/section_header.dart';
import '../../admin/widgets/status_badge.dart';
import '../models/mahasiswa_data.dart';

/// Nilai mahasiswa — hanya kelas yang sudah difinalisasi yang menampilkan
/// huruf, konsisten dengan Monitoring Nilai Admin.
class MahasiswaGradesPage extends StatelessWidget {
  final String npm;
  final String fallbackName;

  const MahasiswaGradesPage({
    super.key,
    required this.npm,
    required this.fallbackName,
  });

  @override
  Widget build(BuildContext context) {
    final profile = profileFor(npm, fallbackName: fallbackName);
    final rows = nilaiFor(npm);
    final finalRows = rows.where((r) => r.finalisasi).toList();
    final ips = ipsFor(rows);

    return AdminPageBody(
      eyebrow: 'Mahasiswa / Nilai',
      title: 'Kartu Hasil Studi',
      subtitle: '${profile.nama} • ${profile.npm}',
      children: [
        BezelCard(
          child: Wrap(
            spacing: 24,
            runSpacing: 12,
            children: [
              _Metric(
                label: 'IPS',
                value: finalRows.isEmpty ? '—' : ips.toStringAsFixed(2),
              ),
              _Metric(label: 'MK final', value: '${finalRows.length}'),
              _Metric(label: 'Total MK', value: '${rows.length}'),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const SectionHeader(
          eyebrow: 'Rincian',
          title: 'Nilai per Mata Kuliah',
          subtitle: 'Nilai terkunci sampai dosen memfinalisasi kelas.',
        ),
        const SizedBox(height: 12),
        if (rows.isEmpty)
          const AdminEmpty(
            icon: Icons.grade_outlined,
            title: 'Belum ada nilai',
            subtitle: 'Nilai muncul setelah KRS aktif dan dosen menginput.',
          )
        else
          BezelCard(
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) const Divider(height: 20),
                  _NilaiRow(view: rows[i]),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _NilaiRow extends StatelessWidget {
  final NilaiView view;

  const _NilaiRow({required this.view});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '[${view.krs.mk?.kode ?? '—'}] '
                '${view.krs.mk?.nama ?? 'Kelas'}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text(
                '${view.krs.sks} SKS • Kelas '
                '${view.krs.kelas?.kode ?? '—'}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        if (view.finalisasi)
          StatusBadge(
            label: '${view.huruf} • ${view.bobot.toStringAsFixed(1)}',
            tone: view.bobot >= 2.0 ? BadgeTone.success : BadgeTone.danger,
          )
        else
          const StatusBadge(label: 'Belum final', tone: BadgeTone.pending),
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
