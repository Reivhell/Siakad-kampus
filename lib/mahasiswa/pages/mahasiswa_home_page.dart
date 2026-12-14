import 'package:flutter/material.dart';

import '../../admin/models/krs.dart';
import '../../admin/models/scheduling.dart';
import '../../admin/widgets/admin_page.dart';
import '../../admin/widgets/bezel_card.dart';
import '../../admin/widgets/kpi_card.dart';
import '../../admin/widgets/section_header.dart';
import '../../admin/widgets/status_badge.dart';
import '../models/mahasiswa_data.dart';

/// Beranda mahasiswa — ringkasan KRS, nilai, jadwal, dan presensi.
class MahasiswaHomePage extends StatelessWidget {
  final String npm;
  final String fallbackName;

  const MahasiswaHomePage({
    super.key,
    required this.npm,
    required this.fallbackName,
  });

  @override
  Widget build(BuildContext context) {
    final profile = profileFor(npm, fallbackName: fallbackName);
    final krs = krsFor(npm);
    final nilai = nilaiFor(npm);
    final presensi = presensiFor(npm);
    final jadwal = jadwalFor(npm);
    final sks = totalSks(krs);
    final plafon = profile.ips == null
        ? null
        : calculateMaxSks(semester: profile.semester, ips: profile.ips);
    final ips = ipsFor(nilai);
    final kehadiran = presensi.isEmpty
        ? null
        : presensi
              .map((p) => p.eligibility?.percentage ?? 100)
              .reduce((a, b) => a < b ? a : b);
    final menunggu = krs.where((r) => r.entry.status == 'MENUNGGU_APPROVAL');

    final cards = <Widget>[
      KpiCard(
        icon: Icons.grade_outlined,
        label: 'IPS Semester Ini',
        value: nilai.any((n) => n.finalisasi) ? ips.toStringAsFixed(2) : '—',
        sub: nilai.any((n) => n.finalisasi)
            ? 'Dari ${nilai.where((n) => n.finalisasi).length} MK final'
            : 'Belum ada nilai final',
        starGold: ips >= 3.51,
      ),
      KpiCard(
        icon: Icons.fact_check_outlined,
        label: 'SKS Diambil',
        value: '$sks',
        sub: plafon == null ? 'Plafon: —' : 'Plafon $plafon SKS',
      ),
      KpiCard(
        icon: Icons.how_to_reg_outlined,
        label: 'Kehadiran Terendah',
        value: kehadiran == null ? '—' : '${kehadiran.toStringAsFixed(1)}%',
        sub: kehadiran != null && kehadiran < 75
            ? 'Di bawah syarat UAS 75%'
            : 'Memenuhi syarat UAS',
      ),
      KpiCard(
        icon: Icons.pending_actions_outlined,
        label: 'KRS Menunggu PA',
        value: '${menunggu.length}',
        sub: menunggu.isEmpty
            ? 'Tidak ada antrean'
            : 'Butuh persetujuan dosen wali',
      ),
    ];

    return AdminPageBody(
      eyebrow: 'Mahasiswa',
      title: 'Beranda ${profile.nama}',
      subtitle:
          '${profile.npm} • ${profile.prodi} • Semester ${profile.semester}',
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 1024
                ? 4
                : constraints.maxWidth >= 600
                ? 2
                : 1;
            final tileWidth = (constraints.maxWidth - 12 * (cols - 1)) / cols;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final card in cards)
                  SizedBox(width: tileWidth, child: card),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        if (kehadiran != null && kehadiran < 75) ...[
          const BezelCard(
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Kehadiran di bawah 75% — ajukan dispensasi ke dosen '
                    'pengampu sebelum UAS.',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (menunggu.isNotEmpty) ...[
          const BezelCard(
            child: Row(
              children: [
                Icon(Icons.hourglass_top_rounded),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'KRS sudah diajukan dan menunggu persetujuan dosen wali.',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        const SectionHeader(
          eyebrow: 'Jadwal',
          title: 'Jadwal Kuliah',
          subtitle: 'Sumber sama dengan layar Kelas & Jadwal Admin.',
        ),
        const SizedBox(height: 12),
        if (jadwal.isEmpty)
          const AdminEmpty(
            icon: Icons.event_busy_outlined,
            title: 'Belum ada jadwal',
            subtitle: 'Jadwal muncul setelah KRS disetujui.',
          )
        else
          BezelCard(
            child: Column(
              children: [
                for (var i = 0; i < jadwal.length; i++) ...[
                  if (i > 0) const Divider(height: 20),
                  _JadwalRow(view: jadwal[i]),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _JadwalRow extends StatelessWidget {
  final JadwalView view;

  const _JadwalRow({required this.view});

  @override
  Widget build(BuildContext context) {
    final s = view.slot;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 64,
          child: Text(
            dayNames[s.hari] ?? '-',
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                view.krs.mk?.nama ?? view.krs.kelas?.kode ?? 'Mata kuliah',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text(
                '${fmtTime(s.mulai)}–${fmtTime(s.selesai)} • '
                '${view.ruang?.nama ?? 'Ruang belum diatur'}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        StatusBadge(
          label: view.krs.kelas?.kode ?? '—',
          tone: BadgeTone.neutral,
        ),
      ],
    );
  }
}
