import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../admin/widgets/admin_page.dart';
import '../../admin/widgets/bezel_card.dart';
import '../../admin/widgets/section_header.dart';
import '../../admin/widgets/status_badge.dart';
import '../../admin/rules/admin_thresholds.dart';
import '../../app/widgets/status_banner.dart';
import '../../shared/api_client.dart';
import '../models/dosen_api.dart';
import '../models/dosen_data.dart';
import '../widgets/dosen_kpi_grid.dart';
import '../widgets/dosen_ui.dart';

/// Beranda dosen (`fitur_dosen/01`, `08` ringkas) — memuat dashboard dari API
/// dan jatuh ke seed Admin bila API tidak tersedia/gagal (mode demo & tes).
class DosenHomePage extends StatefulWidget {
  final String nidn;
  final ApiClient? apiClient;

  const DosenHomePage({super.key, required this.nidn, this.apiClient});

  @override
  State<DosenHomePage> createState() => _DosenHomePageState();
}

class _DosenHomePageState extends State<DosenHomePage> {
  late final DosenDashboard _seed = dashboardDosen(widget.nidn);
  ApiDashboard? _api;
  ApiWaliAsuhanList? _apiAsuhan;
  bool _fromApi = false;
  bool _loading = false;
  String? _apiError;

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
        _apiError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _fromApi = false;
        _api = null;
        _loading = false;
        _apiError = errorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final seed = _seed;
    final api = _fromApi ? _api : null;

    final nama = api?.profile?.nama ?? seed.profile?.nama;
    final prodi =
        api?.profile?.prodi ?? seed.profile?.prodi ?? 'Program studi belum tertaut';
    final status =
        api?.profile?.status ?? seed.profile?.status ?? 'AKTIF';
    final periode = api?.periodeNama ?? seed.periode?.nama ?? 'Periode aktif';

    final kelas = api != null
        ? [
            for (final k in api.kelas)
              _KelasVm(
                kode: k.kode,
                namaMk: k.namaMk,
                sks: k.sks,
                utama: k.pengampuUtama,
                pesertaAktif: k.pesertaAktif,
                pertemuan: k.pertemuan,
                nilaiStatus: k.nilaiStatus,
              ),
          ]
        : [
            for (final k in seed.kelas)
              _KelasVm(
                kode: k.kode,
                namaMk: k.namaMk,
                sks: k.sks,
                utama: k.utama,
                pesertaAktif: k.pesertaAktif,
                pertemuan: k.pertemuan,
                nilaiStatus: k.nilai?.status ?? 'KOSONG',
              ),
          ];

    final jadwal = api != null
        ? [
            for (final j in api.jadwal)
              _JadwalVm(
                hari: hariLabel(j.hari),
                jam: '${j.jamMulai}–${j.jamSelesai}',
                judul: '${j.kelasKode} · ${j.namaMk}',
                ruang: j.ruang ?? 'Ruangan belum ditentukan',
              ),
          ]
        : [
            for (final j in seed.jadwal)
              _JadwalVm(
                hari: j.slot.hari == 0 ? '—' : j.hariLabel,
                jam: j.jamLabel,
                judul: '${j.kelas.kode} · ${j.kelas.namaMk}',
                ruang: j.ruangLabel,
              ),
          ];

    final totalSks =
        api?.totalSks ?? kelas.fold<int>(0, (sum, k) => sum + k.sks);
    final totalPertemuan = kelas.fold<int>(0, (sum, k) => sum + k.pertemuan);
    final asuhanCount =
        api != null ? (_apiAsuhan?.items.length ?? 0) : seed.asuhan.length;
    final antrean =
        api != null ? (_apiAsuhan?.antrean ?? 0) : seed.antreanApproval;
    final kelasBelumFinal =
        api?.kelasBelumFinal ?? seed.kelasBelumFinal;
    final bkd = bkdWarningFor(totalSks);
    final overload = asuhanCount > AdminThresholds.asuhanOverload;

    final kpi = <DosenKpiItem>[
      DosenKpiItem(
        icon: Icons.class_outlined,
        label: 'Kelas Diampu',
        value: '${kelas.length}',
        sub: '$totalPertemuan pertemuan tercatat',
      ),
      DosenKpiItem(
        icon: Icons.menu_book_outlined,
        label: 'SKS Mengajar',
        value: '$totalSks',
        sub:
            'Rentang BKD ${AdminThresholds.bkdMin}–${AdminThresholds.bkdMax} SKS',
      ),
      if (asuhanCount > 0) ...[
        DosenKpiItem(
          icon: Icons.supervisor_account_outlined,
          label: 'Mahasiswa Asuhan',
          value: '$asuhanCount',
          sub: 'Dosen wali / PA',
        ),
        DosenKpiItem(
          icon: Icons.pending_actions_outlined,
          label: 'Antrean Approval',
          value: '$antrean',
          sub: 'KRS menunggu persetujuan',
        ),
      ],
    ];

    return AdminPageBody(
      eyebrow: 'Beranda',
      title: nama == null ? 'Dasbor Dosen' : 'Halo, $nama',
      subtitle: '${widget.nidn} · $prodi · $periode',
      action: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          StatusBadge(
            label: status,
            tone: status == 'AKTIF' ? BadgeTone.success : BadgeTone.danger,
          ),
          FilledButton.tonalIcon(
            onPressed: () => context.go('/dosen/pantauan'),
            icon: const Icon(Icons.monitor_heart_outlined, size: 18),
            label: const Text('Pantauan'),
          ),
        ],
      ),
      children: [
        if (_loading)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: LinearProgressIndicator(),
          ),
        if (!_fromApi && widget.apiClient != null && !_loading)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: StatusBanner(
              tone: StatusBannerTone.info,
              icon: Icons.offline_bolt_outlined,
              message:
                  'Mode data contoh (seed Admin): data backend belum dapat '
                  'dimuat.${_apiError == null ? '' : ' ${_apiError!}'}',
            ),
          ),
        DosenKpiGrid(items: kpi),
        if (kelas.isEmpty)
          const StatusBanner(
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
                'Beban mengajar $bkd Total $totalSks SKS — informasi, '
                'bukan pemblokir.',
          ),
        if (overload)
          StatusBanner(
            tone: StatusBannerTone.danger,
            icon: Icons.groups_2_outlined,
            message:
                'Beban asuhan $asuhanCount mahasiswa melebihi '
                '${AdminThresholds.asuhanOverload}. Koordinasikan dengan admin.',
          ),
        if (kelasBelumFinal > 0)
          StatusBanner(
            tone: StatusBannerTone.warning,
            icon: Icons.grading_outlined,
            message:
                '$kelasBelumFinal kelas belum finalisasi nilai. '
                'Buka menu Nilai untuk memeriksa draft.',
            actionLabel: 'Nilai',
            onAction: () => context.go('/dosen/nilai'),
          ),
        SectionHeader(
          eyebrow: 'Kelas',
          title: 'Kelas saya',
          subtitle: 'Periode aktif · hanya kelas yang Anda ampu.',
        ),
        if (kelas.isEmpty)
          const AdminEmpty(
            icon: Icons.class_outlined,
            title: 'Belum ada kelas',
            subtitle: 'Plotting kelas dilakukan oleh admin akademik.',
          )
        else
          for (final k in kelas) _KelasProgresCard(kelas: k),
        SectionHeader(
          eyebrow: 'Jadwal',
          title: 'Jadwal minggu ini',
          subtitle: 'Slot mengajar dari jadwal kelas yang diampu.',
        ),
        if (jadwal.isEmpty)
          const AdminEmpty(
            icon: Icons.event_busy_outlined,
            title: 'Belum ada jadwal',
            subtitle: 'Jadwal akan tampil setelah admin memploting kelas.',
          )
        else
          for (final j in jadwal) _JadwalCard(jadwal: j),
      ],
    );
  }
}

class _KelasVm {
  const _KelasVm({
    required this.kode,
    required this.namaMk,
    required this.sks,
    required this.utama,
    required this.pesertaAktif,
    required this.pertemuan,
    required this.nilaiStatus,
  });
  final String kode;
  final String namaMk;
  final int sks;
  final bool utama;
  final int pesertaAktif;
  final int pertemuan;
  final String nilaiStatus;
}

class _JadwalVm {
  const _JadwalVm({
    required this.hari,
    required this.jam,
    required this.judul,
    required this.ruang,
  });
  final String hari;
  final String jam;
  final String judul;
  final String ruang;
}

class _KelasProgresCard extends StatelessWidget {
  final _KelasVm kelas;

  const _KelasProgresCard({required this.kelas});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final progres = (kelas.pertemuan / AdminThresholds.meetingsTarget)
        .clamp(0.0, 1.0)
        .toDouble();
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
                    label: kelas.utama ? 'Pengampu utama' : 'Co-dosen',
                    tone: kelas.utama ? BadgeTone.info : BadgeTone.neutral,
                  ),
                  StatusBadge(
                    label: '${kelas.sks} SKS',
                    tone: BadgeTone.neutral,
                  ),
                  StatusBadge(
                    label: kelas.nilaiStatus,
                    tone: _nilaiTone(kelas.nilaiStatus),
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
                child: LinearProgressIndicator(value: progres, minHeight: 8),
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
  final _JadwalVm jadwal;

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
                    jadwal.hari,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  Text(
                    jadwal.jam,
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
                      jadwal.judul,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(
                      jadwal.ruang,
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
