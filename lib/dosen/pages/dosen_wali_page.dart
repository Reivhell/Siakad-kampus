import 'package:flutter/material.dart';

import '../../admin/models/advising.dart';
import '../../admin/models/krs.dart';
import '../../admin/models/krs_seed.dart';
import '../../admin/rules/admin_thresholds.dart';
import '../../admin/widgets/admin_page.dart';
import '../../admin/widgets/bezel_card.dart';
import '../../admin/widgets/section_header.dart';
import '../../admin/widgets/status_badge.dart';
import '../../app/widgets/status_banner.dart';
import '../../shared/api_client.dart';
import '../models/dosen_api.dart';
import '../models/dosen_data.dart';
import '../widgets/dosen_ui.dart';

/// Dosen wali (`fitur_dosen/05`) & bimbingan (`06`).
///
/// Mode API: antrean KRS menunggu persetujuan (validasi plafon SKS & bentrok
/// dari server), setujui/tolak bercatatan wajib, daftar asuhan dengan penanda
/// SP, riwayat bimbingan per mahasiswa, dan form catat bimbingan. Bila API
/// tidak tersedia/gagal, jatuh ke data seed Admin (mode baca-saja).
class DosenWaliPage extends StatefulWidget {
  final String nidn;
  final ApiClient? apiClient;

  const DosenWaliPage({super.key, required this.nidn, this.apiClient});

  @override
  State<DosenWaliPage> createState() => _DosenWaliPageState();
}

class _DosenWaliPageState extends State<DosenWaliPage> {
  ApiWaliKrs? _krsApi;
  ApiWaliAsuhanList? _asuhanApi;
  List<ApiBimbingan> _bimbingan = const [];
  String? _selectedNpm;
  bool _fromApi = false;
  bool _loading = false;
  bool _busy = false;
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
    try {
      await _reloadWali();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _apiError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _fromApi = false;
        _krsApi = null;
        _asuhanApi = null;
        _bimbingan = const [];
        _loading = false;
        _apiError = errorMessage(e);
      });
    }
  }

  Future<void> _reloadWali() async {
    final client = widget.apiClient;
    if (client == null) return;
    final api = DosenApi(client);
    final krs = await api.waliKrs();
    final asuhan = await api.waliAsuhan();
    final bimbingan = await api.bimbingan();
    if (!mounted) return;
    setState(() {
      _krsApi = krs;
      _asuhanApi = asuhan;
      _bimbingan = bimbingan.items;
      _fromApi = true;
      final selected = _selectedNpm;
      if (selected == null || !asuhan.items.any((a) => a.npm == selected)) {
        _selectedNpm = asuhan.items.isEmpty ? null : asuhan.items.first.npm;
      }
    });
  }

  Future<void> _putus(
    ApiWaliItem item, {
    required bool setujui,
    String? catatan,
  }) async {
    final client = widget.apiClient;
    if (client == null) return;
    if (item.periodeId.isEmpty) {
      showAdminSnack(
        context,
        'Periode KRS tidak diketahui; muat ulang halaman.',
        error: true,
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await DosenApi(client).putusKrs(
        npm: item.npm,
        periodeId: item.periodeId,
        setujui: setujui,
        catatan: catatan,
      );
      await _reloadWali();
      if (!mounted) return;
      showAdminSnack(
        context,
        setujui
            ? 'KRS ${item.nama} disetujui dan berstatus AKTIF.'
            : 'KRS ${item.nama} ditolak dengan catatan.',
      );
    } catch (e) {
      if (!mounted) return;
      showAdminSnack(
        context,
        'Gagal memproses KRS: ${errorMessage(e)}',
        error: true,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setujui(ApiWaliItem item) async {
    if (!item.canApprove) {
      showAdminSnack(
        context,
        'KRS tidak dapat disetujui: ${item.alasan.join(' ')}',
        error: true,
      );
      return;
    }
    final ok = await dialogKonfirmasi(
      context,
      title: 'Setujui KRS ${item.nama}?',
      message:
          'Total ${item.totalSks} SKS dari plafon ${item.plafonSks} SKS. '
          'KRS akan berstatus AKTIF dan ditandai disetujui PA. '
          'Keputusan tidak dapat diubah dari portal dosen.',
      confirmLabel: 'Setujui',
    );
    if (ok != true || !mounted) return;
    await _putus(item, setujui: true);
  }

  Future<void> _tolak(ApiWaliItem item) async {
    final catatan = await showDialog<String>(
      context: context,
      builder: (_) => _TolakDialog(nama: item.nama),
    );
    if (catatan == null || !mounted) return;
    await _putus(item, setujui: false, catatan: catatan);
  }

  Future<void> _catatBimbingan(String npm) async {
    final client = widget.apiClient;
    final asuhan = _asuhanApi?.items ?? const <ApiWaliAsuhan>[];
    if (client == null || asuhan.isEmpty) return;
    final entry = await showDialog<ApiBimbingan>(
      context: context,
      builder: (_) => _CatatBimbinganDialog(
        api: DosenApi(client),
        asuhan: asuhan,
        initialNpm: npm,
      ),
    );
    if (entry == null || !mounted) return;
    setState(() {
      _selectedNpm = entry.npm;
      _busy = true;
    });
    try {
      await _reloadWali();
      if (!mounted) return;
      showAdminSnack(context, 'Bimbingan dicatat untuk ${entry.namaMahasiswa}.');
    } catch (e) {
      if (!mounted) return;
      showAdminSnack(
        context,
        'Bimbingan tersimpan, tetapi daftar gagal dimuat ulang: '
        '${errorMessage(e)}',
        error: true,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final seed = dashboardDosen(widget.nidn);
    final api = _fromApi ? _asuhanApi : null;
    final krsApi = _fromApi ? _krsApi : null;

    final asuhan = api != null
        ? [
            for (final a in api.items)
              _AsuhanVm(
                npm: a.npm,
                nama: a.nama,
                prodi: a.prodi,
                semester: a.semester,
                totalSks: a.totalSks,
                ipsHistory: a.ipsHistory,
                sp: a.spLevel,
                status: a.status,
                bimbinganTerakhir: a.bimbinganTerakhir,
              ),
          ]
        : _seedAsuhan(seed);

    final antreanApi = krsApi?.items ?? const <ApiWaliItem>[];
    final seedPending = _fromApi ? const <KrsEntry>[] : _seedPending(seed);
    final antreanCount = _fromApi ? antreanApi.length : seedPending.length;
    final selectedNpm =
        _selectedNpm ?? (asuhan.isEmpty ? null : asuhan.first.npm);

    return AdminPageBody(
      eyebrow: 'Dosen Wali',
      title: 'Mahasiswa Asuhan',
      subtitle:
          'Antrean persetujuan KRS, daftar asuhan (penanda SP), dan catatan '
          'bimbingan. Hanya mahasiswa dengan dosen wali NIDN ${widget.nidn}.',
      action: StatusBadge(
        label: '$antreanCount menunggu',
        tone: antreanCount > 0 ? BadgeTone.pending : BadgeTone.neutral,
      ),
      children: [
        if (_loading || _busy)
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
                  'Mode data contoh (seed Admin): persetujuan KRS dan catat '
                  'bimbingan memerlukan koneksi backend. '
                  '${_apiError == null ? '' : _apiError!}',
            ),
          ),
        SectionHeader(
          eyebrow: 'Antrean',
          title: 'Persetujuan KRS',
          subtitle:
              'KRS MENUNGGU_APPROVAL mahasiswa asuhan. Total SKS, plafon IPS, '
              'dan bentrok jadwal divalidasi server.',
        ),
        if (!_fromApi && seedPending.isNotEmpty)
          for (final e in seedPending)
            _SeedAntreanCard(entry: e, asuhan: seed.asuhan)
        else if (antreanApi.isEmpty && seedPending.isEmpty)
          const AdminEmpty(
            icon: Icons.inbox_outlined,
            title: 'Tidak ada KRS menunggu persetujuan',
            subtitle:
                'KRS asuhan berstatus MENUNGGU_APPROVAL akan tampil di sini '
                'untuk disetujui atau ditolak bercatatan.',
          )
        else
          for (final item in antreanApi)
            _AntreanCard(
              item: item,
              busy: _busy,
              onSetujui: () => _setujui(item),
              onTolak: () => _tolak(item),
            ),
        SectionHeader(
          eyebrow: 'Asuhan',
          title: 'Daftar asuhan',
          subtitle:
              '${asuhan.length} mahasiswa · penanda SP adalah bahan pembinaan, '
              'bukan vonis.',
        ),
        if (asuhan.isEmpty)
          const AdminEmpty(
            icon: Icons.supervisor_account_outlined,
            title: 'Anda tidak memiliki mahasiswa asuhan',
            subtitle:
                'Plotting dosen wali dilakukan admin akademik. '
                'Halaman ini tetap tampil agar status PA jelas.',
          )
        else ...[
          if (overloadAsuhan(asuhan.length))
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: StatusBanner(
                tone: StatusBannerTone.danger,
                icon: Icons.groups_2_outlined,
                message:
                    'Beban asuhan melebihi '
                    '${AdminThresholds.asuhanOverload} mahasiswa. '
                    'Antrean approval tetap berjalan; koordinasikan dengan '
                    'admin.',
              ),
            ),
          for (final a in asuhan)
            _AsuhanCard(
              asuhan: a,
              selected: selectedNpm == a.npm,
              onSelect: () => setState(() => _selectedNpm = a.npm),
              riwayat: _fromApi
                  ? (_bimbingan.where((b) => b.npm == a.npm).toList()
                      ..sort((x, y) => y.tanggal.compareTo(x.tanggal)))
                  : const <ApiBimbingan>[],
              canCatat: _fromApi && widget.apiClient != null && !_busy,
              catatanSeed: !_fromApi,
              onCatat: () => _catatBimbingan(a.npm),
            ),
        ],
      ],
    );
  }

  List<_AsuhanVm> _seedAsuhan(DosenDashboard seed) {
    final out = <_AsuhanVm>[];
    for (final a in seed.asuhan) {
      final m = a.mahasiswa;
      final sp = spLevel(
        ipsHistory: const [],
        semester: a.semester,
        totalSks: a.sks,
        hasProposal: false,
      );
      out.add(
        _AsuhanVm(
          npm: m.npm,
          nama: m.nama,
          prodi: a.prodi,
          semester: a.semester,
          totalSks: a.sks,
          ipsHistory: const [],
          sp: sp,
          status: m.status,
          bimbinganTerakhir: null,
          seedIpk: m.ipk,
          seedKrs: a.krs,
        ),
      );
    }
    return out;
  }

  List<KrsEntry> _seedPending(DosenDashboard seed) {
    final npms = seed.asuhan.map((a) => a.mahasiswa.npm).toSet();
    return seedKrs()
        .where(
          (e) => e.status == 'MENUNGGU_APPROVAL' && npms.contains(e.npm),
        )
        .toList();
  }
}

class _AsuhanVm {
  const _AsuhanVm({
    required this.npm,
    required this.nama,
    required this.prodi,
    required this.semester,
    required this.totalSks,
    required this.ipsHistory,
    required this.sp,
    required this.status,
    required this.bimbinganTerakhir,
    this.seedIpk,
    this.seedKrs = const [],
  });

  final String npm;
  final String nama;
  final String prodi;
  final int semester;
  final int totalSks;
  final List<double> ipsHistory;
  final String? sp;
  final String status;
  final DateTime? bimbinganTerakhir;
  final double? seedIpk;
  final List<KrsEntry> seedKrs;

  double? get ipsTerakhir => ipsHistory.isEmpty ? null : ipsHistory.last;

  double? get nilaiIps => ipsTerakhir ?? seedIpk;
}

class _AntreanCard extends StatelessWidget {
  final ApiWaliItem item;
  final bool busy;
  final VoidCallback onSetujui;
  final VoidCallback onTolak;

  const _AntreanCard({
    required this.item,
    required this.busy,
    required this.onSetujui,
    required this.onTolak,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final lewatPlafon = item.totalSks > item.plafonSks;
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
                    radius: 20,
                    backgroundColor: cs.primary.withValues(alpha: 0.12),
                    child: Text(
                      item.nama.isEmpty
                          ? '?'
                          : item.nama.substring(0, 1).toUpperCase(),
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
                          item.nama,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          '${item.npm} · ${item.prodi} · Semester '
                          '${item.semester}'
                          '${item.periodeNama == null ? '' : ' · ${item.periodeNama}'}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  StatusBadge(
                    label: '${item.totalSks}/${item.plafonSks} SKS',
                    tone: lewatPlafon ? BadgeTone.danger : BadgeTone.info,
                  ),
                  StatusBadge(
                    label: item.ipsLalu == null
                        ? 'IPS lalu —'
                        : 'IPS lalu ${item.ipsLalu!.toStringAsFixed(2)}',
                    tone: BadgeTone.neutral,
                  ),
                  StatusBadge(
                    label: item.canApprove
                        ? 'Memenuhi syarat'
                        : 'Tidak memenuhi syarat',
                    tone: item.canApprove
                        ? BadgeTone.success
                        : BadgeTone.danger,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 6),
              Text(
                'Rencana KRS (${item.rows.length})',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              if (item.rows.isEmpty)
                Text(
                  'Rencana KRS kosong.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                )
              else
                for (final r in item.rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${r.kodeKelas} · ${r.namaMk}',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                              if (r.jadwalHari.isNotEmpty)
                                Text(
                                  'Jadwal: '
                                  '${r.jadwalHari.map(hariLabel).join(', ')}',
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(color: cs.onSurfaceVariant),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusBadge(
                          label: '${r.sks} SKS',
                          tone: BadgeTone.neutral,
                        ),
                      ],
                    ),
                  ),
              if (item.bentrok.isNotEmpty) ... [
                const SizedBox(height: 8),
                Text(
                  'Bentrok jadwal',
                  style: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(color: cs.error),
                ),
                for (final b in item.bentrok)
                  Text(
                    '• $b',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: cs.error),
                  ),
              ],
              if (item.alasan.isNotEmpty) ... [
                const SizedBox(height: 8),
                Text(
                  'Alasan belum memenuhi syarat',
                  style: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(color: cs.error),
                ),
                for (final a in item.alasan)
                  Text(
                    '• $a',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: cs.error),
                  ),
              ],
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: busy ? null : onTolak,
                    icon: const Icon(Icons.close, size: 18),
                    label: const Text('Tolak'),
                  ),
                  FilledButton.icon(
                    onPressed: busy || !item.canApprove ? null : onSetujui,
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('Setujui'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeedAntreanCard extends StatelessWidget {
  final KrsEntry entry;
  final List<AsuhanView> asuhan;

  const _SeedAntreanCard({required this.entry, required this.asuhan});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    String nama = entry.npm;
    for (final a in asuhan) {
      if (a.mahasiswa.npm == entry.npm) nama = a.mahasiswa.nama;
    }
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
                  Text(nama, style: Theme.of(context).textTheme.titleMedium),
                  StatusBadge(
                    label: statusKrsDosenLabel(entry.status),
                    tone: BadgeTone.pending,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${entry.npm} · ${kelasLabelFor(entry.kelasId)}',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              Text(
                'Mode data contoh: validasi plafon/bentrok dan tombol keputusan '
                'memerlukan koneksi backend.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AsuhanCard extends StatelessWidget {
  final _AsuhanVm asuhan;
  final bool selected;
  final VoidCallback onSelect;
  final List<ApiBimbingan> riwayat;
  final bool canCatat;
  final bool catatanSeed;
  final VoidCallback onCatat;

  const _AsuhanCard({
    required this.asuhan,
    required this.selected,
    required this.onSelect,
    required this.riwayat,
    required this.canCatat,
    required this.catatanSeed,
    required this.onCatat,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ip = asuhan.nilaiIps;
    final ipsRendah = ip != null && ip < AdminThresholds.atRiskIps;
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
                      asuhan.nama.isEmpty
                          ? '?'
                          : asuhan.nama.substring(0, 1).toUpperCase(),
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
                          asuhan.nama,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          '${asuhan.npm} · ${asuhan.prodi} · '
                          'Semester ${asuhan.semester}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  StatusBadge(
                    label: asuhan.status,
                    tone: asuhan.status == 'AKTIF'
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
                    label: ip == null
                        ? (asuhan.seedIpk != null ? 'IPK —' : 'IPS —')
                        : '${asuhan.seedIpk != null ? 'IPK' : 'IPS'} '
                              '${ip.toStringAsFixed(2)}',
                    tone: ipsRendah ? BadgeTone.danger : BadgeTone.neutral,
                  ),
                  StatusBadge(
                    label: '${asuhan.totalSks} SKS',
                    tone: BadgeTone.neutral,
                  ),
                  if (asuhan.sp != null)
                    StatusBadge(
                      label: asuhan.sp!,
                      tone: asuhan.sp == 'SP-1'
                          ? BadgeTone.pending
                          : BadgeTone.danger,
                    ),
                  StatusBadge(
                    label: asuhan.bimbinganTerakhir == null
                        ? 'Bimbingan —'
                        : 'Bimbingan '
                              '${formatTanggal(asuhan.bimbinganTerakhir!)}',
                    tone: BadgeTone.info,
                  ),
                ],
              ),
              if (asuhan.sp != null) ... [
                const SizedBox(height: 8),
                Text(
                  '${asuhan.sp} · ${_alasanSp(asuhan.sp!)}',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.error, fontWeight: FontWeight.w600),
                ),
              ],
              if (ipsRendah) ... [
                const SizedBox(height: 6),
                Text(
                  'IPS di bawah ${AdminThresholds.atRiskIps.toStringAsFixed(1)} '
                  '— perlu perhatian bimbingan.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.error, fontWeight: FontWeight.w600),
                ),
              ],
              if (asuhan.seedKrs.isNotEmpty || catatanSeed) ... [
                const SizedBox(height: 12),
                const Divider(),
                const SizedBox(height: 8),
                Text(
                  'KRS periode ini',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                if (asuhan.seedKrs.isEmpty)
                  Text(
                    'Belum ada KRS pada periode seed.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  )
                else
                  for (final e in asuhan.seedKrs)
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
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onSelect,
                  icon: Icon(
                    selected ? Icons.expand_less : Icons.history_edu_outlined,
                    size: 18,
                  ),
                  label: Text(selected ? 'Tutup riwayat' : 'Riwayat bimbingan'),
                ),
              ),
              if (selected) ... [
                const SizedBox(height: 4),
                const Divider(),
                const SizedBox(height: 8),
                Text(
                  'Riwayat bimbingan (${riwayat.length})',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                if (riwayat.isEmpty)
                  Text(
                    catatanSeed
                        ? 'Belum ada catatan bimbingan pada data contoh.'
                        : 'Belum ada catatan bimbingan untuk mahasiswa ini.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  )
                else
                  for (final b in riwayat)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${formatTanggal(b.tanggal)} · ${b.topik}',
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            b.catatan,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          if (b.solusi != null && b.solusi!.isNotEmpty) ... [
                            const SizedBox(height: 2),
                            Text(
                              'Rekomendasi: ${b.solusi}',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ],
                      ),
                    ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.tonalIcon(
                    onPressed: canCatat ? onCatat : null,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Catat bimbingan'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String _alasanSp(String sp) => switch (sp) {
    'SP-1' => 'IPS terakhir < ${AdminThresholds.ipkLulusMin.toStringAsFixed(1)}',
    'SP-2' =>
      'Dua semester beruntun < ${AdminThresholds.ipkLulusMin.toStringAsFixed(1)} '
          'atau semester ${AdminThresholds.spTengahSemester} & SKS < '
          '${AdminThresholds.spTengahSks}',
    'SP-3' => 'Semester ≥ ${AdminThresholds.masaStudiWarn} tanpa proposal',
    _ => 'Perlu pembinaan',
  };

  static BadgeTone _krsTone(String status) => switch (status) {
    'AKTIF' => BadgeTone.success,
    'MENUNGGU_APPROVAL' => BadgeTone.pending,
    'DRAFT' => BadgeTone.info,
    'BATAL' || 'MENGUNDURKAN_DIRI' => BadgeTone.danger,
    _ => BadgeTone.neutral,
  };
}

class _TolakDialog extends StatefulWidget {
  final String nama;

  const _TolakDialog({required this.nama});

  @override
  State<_TolakDialog> createState() => _TolakDialogState();
}

class _TolakDialogState extends State<_TolakDialog> {
  final _catatan = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _catatan.dispose();
    super.dispose();
  }

  void _kirim() {
    final text = _catatan.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Catatan penolakan wajib diisi.');
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Tolak KRS ${widget.nama}?'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Status KRS menjadi BATAL dan catatan ini dibaca mahasiswa. '
              'Penolakan tidak dapat diubah dari portal dosen.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _catatan,
              autofocus: true,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: 'Catatan untuk mahasiswa *',
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: _kirim,
          child: const Text('Tolak KRS'),
        ),
      ],
    );
  }
}

class _CatatBimbinganDialog extends StatefulWidget {
  final DosenApi api;
  final List<ApiWaliAsuhan> asuhan;
  final String initialNpm;

  const _CatatBimbinganDialog({
    required this.api,
    required this.asuhan,
    required this.initialNpm,
  });

  @override
  State<_CatatBimbinganDialog> createState() => _CatatBimbinganDialogState();
}

class _CatatBimbinganDialogState extends State<_CatatBimbinganDialog> {
  final _topik = TextEditingController();
  final _catatan = TextEditingController();
  final _solusi = TextEditingController();
  late String _npm;
  late DateTime _tanggal;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _npm = widget.initialNpm;
    final now = DateTime.now();
    _tanggal = DateTime(now.year, now.month, now.day);
  }

  @override
  void dispose() {
    _topik.dispose();
    _catatan.dispose();
    _solusi.dispose();
    super.dispose();
  }

  Future<void> _pilihTanggal() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _tanggal.isAfter(today) ? today : _tanggal,
      firstDate: DateTime(2000),
      lastDate: today,
    );
    if (picked != null && mounted) setState(() => _tanggal = picked);
  }

  Future<void> _simpan() async {
    final topik = _topik.text.trim();
    final catatan = _catatan.text.trim();
    if (topik.isEmpty) {
      setState(() => _error = 'Topik bimbingan wajib diisi.');
      return;
    }
    if (catatan.isEmpty) {
      setState(() => _error = 'Catatan dosen wajib diisi.');
      return;
    }
    if (_tanggal.isAfter(DateTime.now())) {
      setState(() => _error = 'Tanggal konsultasi tidak boleh masa depan.');
      return;
    }
    final solusi = _solusi.text.trim();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final entry = await widget.api.catatBimbingan(
        npm: _npm,
        topik: topik,
        catatan: catatan,
        solusi: solusi.isEmpty ? null : solusi,
        tanggal: _tanggal,
      );
      if (!mounted) return;
      Navigator.of(context).pop(entry);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = errorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Catat bimbingan'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _npm,
                decoration: const InputDecoration(
                  labelText: 'Mahasiswa asuhan',
                  isDense: true,
                ),
                items: [
                  for (final a in widget.asuhan)
                    DropdownMenuItem(
                      value: a.npm,
                      child: Text(
                        '${a.nama} (${a.npm})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (v) {
                        if (v != null) setState(() => _npm = v);
                      },
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _saving ? null : _pilihTanggal,
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text('Tanggal konsultasi: ${formatTanggal(_tanggal)}'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _topik,
                enabled: !_saving,
                decoration: const InputDecoration(
                  labelText: 'Topik bimbingan *',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _catatan,
                enabled: !_saving,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Catatan dosen *',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _solusi,
                enabled: !_saving,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Solusi / rekomendasi (opsional)',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Catatan bersifat append (tidak diedit); isi catatan sensitif '
                'tidak disalin ke log audit.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              if (_error != null) ... [
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _saving ? null : _simpan,
          child: Text(_saving ? 'Menyimpan...' : 'Simpan'),
        ),
      ],
    );
  }
}
