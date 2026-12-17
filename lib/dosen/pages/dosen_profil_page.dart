import 'package:flutter/material.dart';

import '../../admin/rules/admin_thresholds.dart';
import '../../admin/widgets/admin_page.dart';
import '../../admin/widgets/bezel_card.dart';
import '../../admin/widgets/section_header.dart';
import '../../admin/widgets/status_badge.dart';
import '../../app/widgets/status_banner.dart';
import '../../shared/api_client.dart';
import '../models/dosen_api.dart';
import '../models/dosen_data.dart';

/// Profil & beban mengajar (`fitur_dosen/07`) — data API dengan fallback seed.
class DosenProfilPage extends StatefulWidget {
  final String nidn;
  final ApiClient? apiClient;

  const DosenProfilPage({super.key, required this.nidn, this.apiClient});

  @override
  State<DosenProfilPage> createState() => _DosenProfilPageState();
}

class _DosenProfilPageState extends State<DosenProfilPage> {
  ApiDashboard? _api;
  ApiWaliAsuhanList? _apiAsuhan;
  bool _fromApi = false;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _loadApi();
  }

  Future<void> _loadApi() async {
    final client = widget.apiClient;
    if (client == null) return;
    setState(() => _loading = true);
    final api = DosenApi(client);
    try {
      final dash = await api.dashboard();
      ApiWaliAsuhanList? asuhan;
      try {
        asuhan = await api.waliAsuhan();
      } catch (_) {
        asuhan = null;
      }
      if (!mounted) return;
      setState(() {
        _api = dash;
        _apiAsuhan = asuhan;
        _fromApi = true;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _fromApi = false;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final seed = dashboardDosen(widget.nidn);
    final api = _fromApi ? _api : null;

    final nama = api?.profile?.nama ?? seed.profile?.nama;
    final nidn = api?.profile?.nidn ?? seed.profile?.nidn ?? widget.nidn;
    final prodi = api?.profile?.prodi ?? seed.profile?.prodi;
    final status = api?.profile?.status ?? seed.profile?.status;

    if (nama == null && status == null) {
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

    final totalSks =
        api?.totalSks ?? seed.kelas.fold<int>(0, (sum, k) => sum + k.sks);
    final kelas = api != null
        ? [
            for (final k in api.kelas)
              (kode: k.kode, nama: k.namaMk, peran: k.pengampuUtama ? 'Pengampu utama' : 'Co-dosen', sks: k.sks),
          ]
        : [
            for (final k in seed.kelas)
              (kode: k.kode, nama: k.namaMk, peran: k.peran, sks: k.sks),
          ];
    final asuhanCount =
        api != null ? (_apiAsuhan?.items.length ?? 0) : seed.asuhan.length;
    final overload = asuhanCount > AdminThresholds.asuhanOverload;
    final periode = api?.periodeNama ?? seed.periode?.nama ?? 'Periode aktif';
    final bkd = bkdWarningFor(totalSks);
    final cs = Theme.of(context).colorScheme;
    final statusLabel = status ?? 'AKTIF';
    final bebanAcuan =
        seed.profile?.bebanSks ?? totalSks;

    return AdminPageBody(
      eyebrow: 'Akun',
      title: 'Profil & Beban Mengajar',
      subtitle: 'Data akademik hanya dapat diubah oleh admin civitas.',
      action: StatusBadge(
        label: statusLabel,
        tone: statusLabel == 'AKTIF' ? BadgeTone.success : BadgeTone.danger,
      ),
      children: [
        if (_loading)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: LinearProgressIndicator(),
          ),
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
                    (nama ?? 'D').isEmpty
                        ? 'D'
                        : (nama ?? 'D').substring(0, 1).toUpperCase(),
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
                        nama ?? '-',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      Text(
                        '$nidn · ${prodi ?? '—'}',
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
                _InfoLine(label: 'NIDN', value: nidn),
                _InfoLine(label: 'Nama lengkap', value: nama ?? '-'),
                _InfoLine(label: 'Program studi', value: prodi ?? '—'),
                _InfoLine(label: 'Status dosen', value: statusLabel),
                _InfoLine(
                  label: 'Beban acuan admin',
                  value: '$bebanAcuan SKS',
                ),
              ],
            ),
          ),
        ),
        SectionHeader(
          eyebrow: 'Beban',
          title: 'Beban periode aktif',
          subtitle: periode,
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
                      label: '$totalSks SKS mengajar',
                      tone: BadgeTone.neutral,
                    ),
                    StatusBadge(
                      label: '$asuhanCount asuhan',
                      tone: overload ? BadgeTone.danger : BadgeTone.success,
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
                        '$bkd Total $totalSks SKS — informasi, '
                        'bukan pemblokir.',
                  ),
                ],
                if (overload) ...[
                  const SizedBox(height: 8),
                  StatusBanner(
                    tone: StatusBannerTone.danger,
                    icon: Icons.groups_2_outlined,
                    message:
                        'Jumlah asuhan $asuhanCount melebihi '
                        '${AdminThresholds.asuhanOverload} mahasiswa.',
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'Riwayat SKS per periode mengikuti data akademik admin; '
                  'halaman ini hanya menampilkan ringkasan periode aktif.',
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
          subtitle: '${kelas.length} kelas · $totalSks SKS.',
        ),
        if (kelas.isEmpty)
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
                  for (final k in kelas)
                    AdminListRow(
                      title: Text('${k.kode} · ${k.nama}'),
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
