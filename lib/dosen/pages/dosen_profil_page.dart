import 'package:flutter/material.dart';

import '../../admin/rules/admin_thresholds.dart';
import '../../admin/widgets/admin_page.dart';
import '../../admin/widgets/bezel_card.dart';
import '../../admin/widgets/section_header.dart';
import '../../admin/widgets/status_badge.dart';
import '../../app/widgets/status_banner.dart';
import '../models/dosen_data.dart';

/// Profil & beban mengajar (`fitur_dosen/07`) — read-only dari seed Admin.
class DosenProfilPage extends StatelessWidget {
  final String nidn;

  const DosenProfilPage({super.key, required this.nidn});

  @override
  Widget build(BuildContext context) {
    final d = dashboardDosen(nidn);
    final profile = d.profile;

    if (profile == null) {
      return const AdminPageBody(
        eyebrow: 'Akun',
        title: 'Profil Dosen',
        subtitle: 'Data dosen tidak ditemukan pada seed Admin.',
        children: [
          AdminEmpty(
            icon: Icons.person_off_outlined,
            title: 'Profil tidak ditemukan',
            subtitle:
                'NIDN ini belum tertaut ke data dosen. '
                'Hubungi admin civitas untuk menautkan akun.',
          ),
        ],
      );
    }

    final bkd = bkdWarningFor(d.totalSks);
    final cs = Theme.of(context).colorScheme;

    return AdminPageBody(
      eyebrow: 'Akun',
      title: 'Profil & Beban Mengajar',
      subtitle: 'Data akademik hanya dapat diubah oleh admin civitas.',
      action: StatusBadge(
        label: profile.status,
        tone: profile.aktif ? BadgeTone.success : BadgeTone.danger,
      ),
      children: [
        SizedBox(
          width: double.infinity,
          child: BezelCard(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 32,
                  backgroundColor: cs.primary.withValues(alpha: 0.12),
                  child: Text(
                    profile.nama.isEmpty
                        ? 'D'
                        : profile.nama.substring(0, 1).toUpperCase(),
                    style: Theme.of(context).textTheme.headlineMedium
                        ?.copyWith(color: cs.primary),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        profile.nama,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      Text(
                        '${profile.nidn} · ${profile.prodi}',
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          width: double.infinity,
          child: BezelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Identitas akademik',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                _InfoLine(label: 'NIDN', value: profile.nidn),
                _InfoLine(label: 'Nama lengkap', value: profile.nama),
                _InfoLine(label: 'Program studi', value: profile.prodi),
                _InfoLine(label: 'Status dosen', value: profile.status),
                _InfoLine(
                  label: 'Beban acuan admin',
                  value: '${profile.bebanSks} SKS',
                ),
              ],
            ),
          ),
        ),
        SectionHeader(
          eyebrow: 'Beban',
          title: 'Beban periode aktif',
          subtitle: d.periode?.nama ?? 'Periode aktif',
        ),
        SizedBox(
          width: double.infinity,
          child: BezelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    StatusBadge(
                      label: '${d.totalSks} SKS mengajar',
                      tone: BadgeTone.neutral,
                    ),
                    StatusBadge(
                      label: '${d.asuhan.length} asuhan',
                      tone: d.asuhanOverload
                          ? BadgeTone.danger
                          : BadgeTone.success,
                    ),
                    StatusBadge(
                      label:
                          'BKD ${AdminThresholds.bkdMin}–${AdminThresholds.bkdMax}',
                      tone: BadgeTone.info,
                    ),
                  ],
                ),
                if (bkd != null) ...[
                  const SizedBox(height: 12),
                  StatusBanner(
                    tone: StatusBannerTone.info,
                    icon: Icons.balance_outlined,
                    message:
                        '$bkd Total ${d.totalSks} SKS — informasi, '
                        'bukan pemblokir.',
                  ),
                ],
                if (d.asuhanOverload) ...[
                  const SizedBox(height: 8),
                  StatusBanner(
                    tone: StatusBannerTone.danger,
                    icon: Icons.groups_2_outlined,
                    message:
                        'Jumlah asuhan ${d.asuhan.length} melebihi '
                        '${AdminThresholds.asuhanOverload} mahasiswa.',
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'Riwayat SKS per periode belum tersedia pada seed F1; '
                  'akan dimuat dari backend pada F2.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
        SectionHeader(
          eyebrow: 'Kelas',
          title: 'Kelas yang diampu',
          subtitle: '${d.kelas.length} kelas · ${d.totalSks} SKS.',
        ),
        if (d.kelas.isEmpty)
          const AdminEmpty(
            icon: Icons.class_outlined,
            title: 'Belum ada kelas',
            subtitle: 'Plotting kelas dilakukan admin akademik.',
          )
        else
          SizedBox(
            width: double.infinity,
            child: BezelCard(
              child: Column(
                children: [
                  for (final k in d.kelas)
                    AdminListRow(
                      title: Text('${k.kode} · ${k.namaMk}'),
                      subtitle: Text('${k.peran} · ${k.sks} SKS'),
                      trailing: StatusBadge(
                        label: '${k.sks} SKS',
                        tone: BadgeTone.neutral,
                      ),
                    ),
                ],
              ),
            ),
          ),
        Text(
          'Perubahan kontak/avatar akan memakai jalur pengguna yang sudah ada '
          'setelah backend dosen aktif (F2).',
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _InfoLine extends StatelessWidget {
  final String label;
  final String value;

  const _InfoLine({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 160,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
