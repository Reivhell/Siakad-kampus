import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../admin/widgets/admin_page.dart';
import '../../admin/widgets/bezel_card.dart';
import '../../admin/widgets/section_header.dart';
import '../../admin/widgets/status_badge.dart';
import '../../admin/rules/admin_thresholds.dart';
import '../../app/widgets/status_banner.dart';
import '../models/dosen_data.dart';
import '../widgets/dosen_kpi_grid.dart';

/// Beranda dosen (`fitur_dosen/01`) — agregat read-only F1.
class DosenHomePage extends StatelessWidget {
  final String nidn;

  const DosenHomePage({super.key, required this.nidn});

  @override
  Widget build(BuildContext context) {
    final d = dashboardDosen(nidn);
    final profile = d.profile;
    final periode = d.periode?.nama ?? 'Periode aktif';
    final bkd = bkdWarningFor(d.totalSks);

    final kpi = <DosenKpiItem>[
      DosenKpiItem(
        icon: Icons.class_outlined,
        label: 'Kelas Diampu',
        value: '${d.kelas.length}',
        sub: '${d.totalPertemuan} pertemuan tercatat',
      ),
      DosenKpiItem(
        icon: Icons.menu_book_outlined,
        label: 'SKS Mengajar',
        value: '${d.totalSks}',
        sub:
            'Rentang BKD ${AdminThresholds.bkdMin}–${AdminThresholds.bkdMax} SKS',
      ),
      if (d.asuhan.isNotEmpty) ...[
        DosenKpiItem(
          icon: Icons.supervisor_account_outlined,
          label: 'Mahasiswa Asuhan',
          value: '${d.asuhan.length}',
          sub: 'Dosen wali / PA',
        ),
        DosenKpiItem(
          icon: Icons.pending_actions_outlined,
          label: 'Antrean Approval',
          value: '${d.antreanApproval}',
          sub: 'KRS menunggu persetujuan',
        ),
      ],
    ];

    return AdminPageBody(
      eyebrow: 'Beranda',
      title: profile == null ? 'Dasbor Dosen' : 'Halo, ${profile.nama}',
      subtitle:
          '$nidn · ${profile?.prodi ?? 'Program studi belum tertaut'} · $periode',
      action: profile == null
          ? null
          : StatusBadge(
              label: profile.status,
              tone: profile.aktif ? BadgeTone.success : BadgeTone.danger,
            ),
      children: [
        DosenKpiGrid(items: kpi),
        if (d.kelas.isEmpty)
          StatusBanner(
            tone: StatusBannerTone.info,
            icon: Icons.info_outline,
            message:
                'Belum ada kelas diampu semester ini. Hubungi admin bila '
                'plotting belum masuk.',
          ),
        if (bkd != null)
          StatusBanner(
            tone: StatusBannerTone.info,
            icon: Icons.balance_outlined,
            message:
                'Beban mengajar $bkd Total ${d.totalSks} SKS — informasi, '
                'bukan pemblokir.',
          ),
        if (d.asuhanOverload)
          StatusBanner(
            tone: StatusBannerTone.danger,
            icon: Icons.groups_2_outlined,
            message:
                'Beban asuhan ${d.asuhan.length} mahasiswa melebihi '
                '${AdminThresholds.asuhanOverload}. Koordinasikan dengan admin.',
          ),
        if (d.kelasBelumFinal > 0)
          StatusBanner(
            tone: StatusBannerTone.warning,
            icon: Icons.grading_outlined,
            message:
                '${d.kelasBelumFinal} kelas belum finalisasi nilai. '
                'Buka menu Nilai untuk memeriksa draft.',
            actionLabel: 'Nilai',
            onAction: () => context.go('/dosen/nilai'),
          ),
        SectionHeader(
          eyebrow: 'Kelas',
          title: 'Kelas saya',
          subtitle: 'Periode aktif · hanya kelas yang Anda ampu.',
        ),
        if (d.kelas.isEmpty)
          const AdminEmpty(
            icon: Icons.class_outlined,
            title: 'Belum ada kelas',
            subtitle: 'Plotting kelas dilakukan oleh admin akademik.',
          )
        else
          for (final k in d.kelas) _KelasProgresCard(kelas: k),
        SectionHeader(
          eyebrow: 'Jadwal',
          title: 'Jadwal minggu ini',
          subtitle: 'Slot mengajar dari jadwal kelas yang diampu.',
        ),
        if (d.jadwal.isEmpty)
          const AdminEmpty(
            icon: Icons.event_busy_outlined,
            title: 'Belum ada jadwal',
            subtitle: 'Jadwal akan tampil setelah admin memploting kelas.',
          )
        else
          for (final j in d.jadwal) _JadwalCard(jadwal: j),
      ],
    );
  }
}

class _KelasProgresCard extends StatelessWidget {
  final KelasAmpuan kelas;

  const _KelasProgresCard({required this.kelas});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final nilai = kelas.nilai;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
        width: double.infinity,
        child: BezelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    kelas.kode,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  StatusBadge(
                    label: kelas.peran,
                    tone: kelas.utama ? BadgeTone.info : BadgeTone.neutral,
                  ),
                  StatusBadge(
                    label: '${kelas.sks} SKS',
                    tone: BadgeTone.neutral,
                  ),
                  if (nilai != null)
                    StatusBadge(
                      label: nilai.status,
                      tone: _nilaiTone(nilai.status),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                kelas.namaMk,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  _Info(
                    icon: Icons.groups_outlined,
                    text: '${kelas.terdaftar} terdaftar',
                  ),
                  _Info(
                    icon: Icons.fact_check_outlined,
                    text: '${kelas.pesertaAktif} KRS aktif',
                  ),
                  _Info(
                    icon: Icons.event_note_outlined,
                    text:
                        'Pertemuan ${kelas.pertemuan}/'
                        '${AdminThresholds.meetingsTarget}',
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: kelas.progresPresensi,
                  minHeight: 8,
                ),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 4,
                  children: [
                    TextButton(
                      onPressed: () => context.go('/dosen/presensi'),
                      child: const Text('Presensi'),
                    ),
                    TextButton(
                      onPressed: () => context.go('/dosen/nilai'),
                      child: const Text('Nilai'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _JadwalCard extends StatelessWidget {
  final JadwalMengajar jadwal;

  const _JadwalCard({required this.jadwal});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
        width: double.infinity,
        child: BezelCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Column(
                children: [
                  Text(
                    jadwal.slot.hari == 0 ? '—' : jadwal.hariLabel,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  Text(
                    jadwal.jamLabel,
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(color: cs.primary),
                  ),
                ],
              ),
              const SizedBox(width: 14),
              Container(width: 1, height: 36, color: cs.outline),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${jadwal.kelas.kode} · ${jadwal.kelas.namaMk}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(
                      jadwal.ruangLabel,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Info extends StatelessWidget {
  final IconData icon;
  final String text;

  const _Info({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: cs.onSurfaceVariant),
        const SizedBox(width: 4),
        Text(
          text,
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}

BadgeTone _nilaiTone(String status) => switch (status) {
  'FINAL' => BadgeTone.success,
  'TERBUKA' => BadgeTone.pending,
  'DRAFT' => BadgeTone.info,
  _ => BadgeTone.neutral,
};
