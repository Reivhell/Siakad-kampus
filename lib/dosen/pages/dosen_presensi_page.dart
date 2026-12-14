import 'package:flutter/material.dart';

import '../../admin/models/attendance.dart';
import '../../admin/models/attendance_seed.dart';
import '../../admin/rules/admin_thresholds.dart';
import '../../admin/widgets/admin_page.dart';
import '../../admin/widgets/bezel_card.dart';
import '../../admin/widgets/status_badge.dart';
import '../../app/widgets/status_banner.dart';
import '../models/dosen_data.dart';

/// Presensi perkuliahan (`fitur_dosen/03`).
///
/// F1 hanya menampilkan progres + rekap read-only dari seed. Pencatatan
/// pertemuan dan absen massal dibangun pada F3 — jangan tampilkan tombol
/// tulis yang belum punya endpoint.
class DosenPresensiPage extends StatelessWidget {
  final String nidn;

  const DosenPresensiPage({super.key, required this.nidn});

  @override
  Widget build(BuildContext context) {
    final d = dashboardDosen(nidn);

    return AdminPageBody(
      eyebrow: 'Presensi',
      title: 'Presensi Perkuliahan',
      subtitle:
          'Progres pertemuan dan rekap kehadiran kelas yang diampu. '
          'Pencatatan pertemuan tersedia pada fase F3.',
      action: StatusBadge(
        label:
            '${d.totalPertemuan}/${d.kelas.length * AdminThresholds.meetingsTarget}',
        tone: BadgeTone.neutral,
      ),
      children: [
        StatusBanner(
          tone: StatusBannerTone.info,
          icon: Icons.info_outline,
          message:
              'Mode baca-saja: data berasal dari seed Admin. '
              'Pencatatan HADIR/IZIN/SAKIT/ALPHA akan aktif setelah endpoint '
              'presensi dosen tersedia.',
        ),
        if (d.kelas.isEmpty)
          const AdminEmpty(
            icon: Icons.fact_check_outlined,
            title: 'Belum ada kelas',
            subtitle: 'Presensi hanya untuk kelas yang Anda ampu.',
          )
        else
          for (final k in d.kelas) _PresensiCard(kelas: k),
      ],
    );
  }
}

class _PresensiCard extends StatelessWidget {
  final KelasAmpuan kelas;

  const _PresensiCard({required this.kelas});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final track = meetingTrack(kelas.pertemuan, mingguBerjalan);
    final skrining = skriningKelasFor(kelas.kelas.id);
    final berisiko = skrining.where((s) => s.berisiko).length;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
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
                    label:
                        '${kelas.pertemuan}/${AdminThresholds.meetingsTarget}',
                    tone: BadgeTone.neutral,
                  ),
                  StatusBadge(label: track, tone: _trackTone(track)),
                  if (berisiko > 0)
                    StatusBadge(
                      label:
                          '$berisiko < ${AdminThresholds.uasMinPct.toStringAsFixed(0)}%',
                      tone: BadgeTone.danger,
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
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: kelas.progresPresensi,
                  minHeight: 8,
                ),
              ),
              const SizedBox(height: 14),
              const Divider(),
              const SizedBox(height: 8),
              Text(
                'Rekap kehadiran (${skrining.length})',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              if (skrining.isEmpty)
                Text(
                  'Belum ada rekap kehadiran pada seed.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                )
              else
                for (final s in skrining)
                  AdminListRow(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 16,
                      child: Text(
                        s.mahasiswa.nama.isEmpty
                            ? '?'
                            : s.mahasiswa.nama.substring(0, 1).toUpperCase(),
                      ),
                    ),
                    title: Text(s.mahasiswa.nama),
                    subtitle: Text(
                      'Hadir ${s.mahasiswa.hadir}/${s.mahasiswa.total} · '
                      '${s.eligibility.percentage.toStringAsFixed(1)}%',
                    ),
                    trailing: StatusBadge(
                      label: s.berisiko ? 'Berisiko' : 'Memenuhi',
                      tone: s.berisiko ? BadgeTone.danger : BadgeTone.success,
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  static BadgeTone _trackTone(String track) => switch (track) {
    'ON-TRACK' => BadgeTone.success,
    'TERLAMBAT 1–2' => BadgeTone.pending,
    _ => BadgeTone.danger,
  };
}
