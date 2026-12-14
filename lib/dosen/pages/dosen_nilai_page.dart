import 'package:flutter/material.dart';

import '../../admin/widgets/admin_page.dart';
import '../../admin/widgets/bezel_card.dart';
import '../../admin/widgets/status_badge.dart';
import '../../app/widgets/status_banner.dart';
import '../models/dosen_data.dart';

/// Nilai & finalisasi (`fitur_dosen/04`).
///
/// F1 hanya membaca status keterisian/finalisasi dari seed Admin. Grid input
/// dan finalisasi server-side dibangun pada F4.
class DosenNilaiPage extends StatelessWidget {
  final String nidn;

  const DosenNilaiPage({super.key, required this.nidn});

  @override
  Widget build(BuildContext context) {
    final d = dashboardDosen(nidn);

    return AdminPageBody(
      eyebrow: 'Nilai',
      title: 'Nilai & Finalisasi',
      subtitle:
          'Status keterisian nilai kelas yang diampu. '
          'Input komponen dan finalisasi tersedia pada fase F4.',
      action: StatusBadge(
        label: '${d.kelasBelumFinal} belum final',
        tone: d.kelasBelumFinal == 0 ? BadgeTone.success : BadgeTone.pending,
      ),
      children: [
        StatusBanner(
          tone: StatusBannerTone.info,
          icon: Icons.info_outline,
          message:
              'Mode baca-saja: NA, huruf, dan bobot dihitung server pada F4. '
              'Finalisasi hanya boleh dilakukan pengampu utama.',
        ),
        if (d.kelas.isEmpty)
          const AdminEmpty(
            icon: Icons.grade_outlined,
            title: 'Belum ada kelas',
            subtitle: 'Nilai hanya untuk kelas yang Anda ampu.',
          )
        else
          for (final k in d.kelas) _NilaiCard(kelas: k),
      ],
    );
  }
}

class _NilaiCard extends StatelessWidget {
  final KelasAmpuan kelas;

  const _NilaiCard({required this.kelas});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final nilai = kelas.nilai;
    final status = nilai?.status ?? 'KOSONG';
    final peserta = nilai?.peserta ?? kelas.pesertaAktif;
    final terisi = nilai?.terisi ?? 0;
    final frac = peserta == 0
        ? 0.0
        : (terisi / peserta).clamp(0.0, 1.0).toDouble();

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
                  StatusBadge(label: status, tone: _statusTone(status)),
                  StatusBadge(
                    label: kelas.peran,
                    tone: kelas.utama ? BadgeTone.info : BadgeTone.neutral,
                  ),
                  if (!kelas.utama)
                    const StatusBadge(
                      label: 'Finalisasi: pengampu utama',
                      tone: BadgeTone.neutral,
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
              Text(
                '$terisi/$peserta peserta terisi',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(value: frac, minHeight: 8),
              ),
              const SizedBox(height: 8),
              Text(
                nilai == null
                    ? 'Belum ada baris nilai pada seed untuk kelas ini.'
                    : 'Komponen: Tugas · UTS · UAS (NA dihitung server).',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static BadgeTone _statusTone(String status) => switch (status) {
    'FINAL' => BadgeTone.success,
    'TERBUKA' => BadgeTone.pending,
    'DRAFT' => BadgeTone.info,
    _ => BadgeTone.neutral,
  };
}
