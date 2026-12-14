import 'package:flutter/material.dart';

import '../../admin/widgets/admin_page.dart';
import '../../admin/widgets/bezel_card.dart';
import '../../admin/widgets/status_badge.dart';
import '../../admin/models/master_seed.dart';
import '../../admin/rules/admin_thresholds.dart';
import '../models/dosen_data.dart';

/// Kelas & jadwal mengajar (`fitur_dosen/02`) — read-only.
class DosenKelasPage extends StatelessWidget {
  final String nidn;

  const DosenKelasPage({super.key, required this.nidn});

  @override
  Widget build(BuildContext context) {
    final d = dashboardDosen(nidn);
    final periode = d.periode?.nama ?? 'Periode aktif';

    return AdminPageBody(
      eyebrow: 'Kelas',
      title: 'Kelas Saya',
      subtitle: '$periode · hanya kelas yang diampu NIDN $nidn.',
      action: StatusBadge(
        label: '${d.kelas.length} kelas',
        tone: BadgeTone.neutral,
      ),
      children: [
        if (d.kelas.isEmpty)
          const AdminEmpty(
            icon: Icons.class_outlined,
            title: 'Belum ada kelas diampu',
            subtitle:
                'Pembukaan kelas dan plotting dosen adalah wewenang admin. '
                'Hubungi admin akademik bila plotting belum masuk.',
          )
        else
          for (final k in d.kelas) _KelasCard(kelas: k),
      ],
    );
  }
}

class _KelasCard extends StatelessWidget {
  final KelasAmpuan kelas;

  const _KelasCard({required this.kelas});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final peserta = pesertaAktifKelas(kelas.kelas.id);
    final nilai = kelas.nilai;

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
                    label: kelas.peran,
                    tone: kelas.utama ? BadgeTone.info : BadgeTone.neutral,
                  ),
                  StatusBadge(
                    label: '${kelas.sks} SKS',
                    tone: BadgeTone.neutral,
                  ),
                  if (nilai != null)
                    StatusBadge(
                      label: 'Nilai ${nilai.status}',
                      tone: nilai.finalisasi
                          ? BadgeTone.success
                          : BadgeTone.pending,
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                kelas.namaMk,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  _Info(
                    icon: Icons.event_seat_outlined,
                    text: 'Kapasitas ${kelas.kapasitas}',
                  ),
                  _Info(
                    icon: Icons.how_to_reg_outlined,
                    text: 'Terdaftar ${kelas.terdaftar}',
                  ),
                  _Info(
                    icon: Icons.fact_check_outlined,
                    text: 'KRS aktif ${kelas.pesertaAktif}',
                  ),
                  if (kelas.krsDraft > 0)
                    _Info(
                      icon: Icons.edit_note_outlined,
                      text: 'Draft ${kelas.krsDraft}',
                    ),
                  if (kelas.krsMenunggu > 0)
                    _Info(
                      icon: Icons.pending_actions_outlined,
                      text: 'Menunggu PA ${kelas.krsMenunggu}',
                    ),
                  _Info(
                    icon: Icons.event_note_outlined,
                    text:
                        'Pertemuan ${kelas.pertemuan}/'
                        '${AdminThresholds.meetingsTarget}',
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(),
              const SizedBox(height: 8),
              Text(
                'Peserta KRS AKTIF (${peserta.length})',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              if (peserta.isEmpty)
                Text(
                  'Belum ada peserta berstatus KRS AKTIF. '
                  'KRS draft/menunggu belum menjadi peserta sah.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                )
              else
                for (final p in peserta)
                  AdminListRow(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 16,
                      child: Text(
                        p.nama.isEmpty
                            ? '?'
                            : p.nama.substring(0, 1).toUpperCase(),
                      ),
                    ),
                    title: Text(p.nama),
                    subtitle: Text('${p.npm} · ${p.prodi}'),
                    trailing: const StatusBadge(
                      label: 'Aktif',
                      tone: BadgeTone.success,
                    ),
                  ),
              const SizedBox(height: 8),
              const Divider(),
              const SizedBox(height: 8),
              Text('Jadwal', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              if (kelas.jadwal.isEmpty)
                Text(
                  'Jadwal belum ditentukan admin.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                )
              else
                for (final s in kelas.jadwal)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        Icon(
                          Icons.schedule_outlined,
                          size: 16,
                          color: cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${_hari(s.hari)} · ${_jam(s.mulai)}–'
                            '${_jam(s.selesai)} · ${_ruang(s.ruangId)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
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

  static String _hari(int hari) => switch (hari) {
    1 => 'Senin',
    2 => 'Selasa',
    3 => 'Rabu',
    4 => 'Kamis',
    5 => 'Jumat',
    6 => 'Sabtu',
    7 => 'Minggu',
    _ => '—',
  };

  static String _jam(int menit) {
    final h = (menit ~/ 60).toString().padLeft(2, '0');
    final m = (menit % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  static String _ruang(String id) {
    for (final r in seedRuangan()) {
      if (r.id == id) return r.nama;
    }
    return 'Ruangan belum ditentukan';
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
