import 'package:flutter/material.dart';

import '../../admin/widgets/admin_page.dart';
import '../../admin/widgets/bezel_card.dart';
import '../../admin/widgets/status_badge.dart';
import '../../app/widgets/status_banner.dart';
import '../models/dosen_data.dart';

/// Dosen wali (`fitur_dosen/05`) & bimbingan (`06`).
///
/// F1 menampilkan daftar asuhan + KRS read-only. Antrean persetujuan dan
/// pencatatan bimbingan dibangun pada F5.
class DosenWaliPage extends StatelessWidget {
  final String nidn;

  const DosenWaliPage({super.key, required this.nidn});

  @override
  Widget build(BuildContext context) {
    final d = dashboardDosen(nidn);

    return AdminPageBody(
      eyebrow: 'Dosen Wali',
      title: 'Mahasiswa Asuhan',
      subtitle:
          'Mahasiswa dengan dosen wali NIDN $nidn. '
          'Persetujuan KRS dan bimbingan tersedia pada fase F5.',
      action: StatusBadge(
        label: '${d.antreanApproval} menunggu',
        tone: d.antreanApproval > 0 ? BadgeTone.pending : BadgeTone.neutral,
      ),
      children: [
        if (d.asuhan.isEmpty)
          const AdminEmpty(
            icon: Icons.supervisor_account_outlined,
            title: 'Anda tidak memiliki mahasiswa asuhan',
            subtitle:
                'Plotting dosen wali dilakukan admin akademik. '
                'Halaman ini tetap tampil agar status PA jelas.',
          )
        else ...[
          StatusBanner(
            tone: d.antreanApproval > 0
                ? StatusBannerTone.warning
                : StatusBannerTone.info,
            icon: Icons.pending_actions_outlined,
            message: d.antreanApproval > 0
                ? '${d.antreanApproval} KRS asuhan menunggu persetujuan. '
                      'Antrean aktif setelah F5.'
                : 'Tidak ada KRS asuhan yang menunggu persetujuan.',
          ),
          for (final a in d.asuhan) _AsuhanCard(asuhan: a),
        ],
      ],
    );
  }
}

class _AsuhanCard extends StatelessWidget {
  final AsuhanView asuhan;

  const _AsuhanCard({required this.asuhan});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final m = asuhan.mahasiswa;
    final ipkRendah = m.ipk < 2.0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SizedBox(
        width: double.infinity,
        child: BezelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: cs.primary.withValues(alpha: 0.12),
                    child: Text(
                      m.nama.isEmpty
                          ? '?'
                          : m.nama.substring(0, 1).toUpperCase(),
                      style: TextStyle(
                        color: cs.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.nama,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          '${m.npm} · ${asuhan.prodi} · '
                          'Semester ${asuhan.semester}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  StatusBadge(
                    label: m.status,
                    tone: m.status == 'AKTIF'
                        ? BadgeTone.success
                        : BadgeTone.danger,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  StatusBadge(
                    label: 'IPK ${m.ipk.toStringAsFixed(2)}',
                    tone: ipkRendah ? BadgeTone.danger : BadgeTone.neutral,
                  ),
                  StatusBadge(
                    label: '${asuhan.sks} SKS',
                    tone: BadgeTone.neutral,
                  ),
                  StatusBadge(
                    label: '${asuhan.krs.length} KRS',
                    tone: BadgeTone.neutral,
                  ),
                ],
              ),
              if (ipkRendah) const SizedBox(height: 8),
              if (ipkRendah)
                Text(
                  'IPK di bawah 2.0 — perlu perhatian bimbingan.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.error, fontWeight: FontWeight.w600),
                ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 8),
              Text(
                'KRS periode ini',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              if (asuhan.krs.isEmpty)
                Text(
                  'Belum ada KRS pada periode seed.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                )
              else
                for (final e in asuhan.krs)
                  AdminListRow(
                    dense: true,
                    title: Text(kelasLabelFor(e.kelasId)),
                    subtitle: Text(
                      '${e.npm} · ${statusKrsDosenLabel(e.status)}',
                    ),
                    trailing: StatusBadge(
                      label: statusKrsDosenLabel(e.status),
                      tone: _krsTone(e.status),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  static BadgeTone _krsTone(String status) => switch (status) {
    'AKTIF' => BadgeTone.success,
    'MENUNGGU_APPROVAL' => BadgeTone.pending,
    'DRAFT' => BadgeTone.info,
    'BATAL' || 'MENGUNDURKAN_DIRI' => BadgeTone.danger,
    _ => BadgeTone.neutral,
  };
}
