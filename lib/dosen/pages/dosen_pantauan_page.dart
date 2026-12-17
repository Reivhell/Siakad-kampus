import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../admin/models/attendance.dart';
import '../../admin/models/attendance_seed.dart';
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

/// Pantauan mahasiswa / early warning (`fitur_dosen/08`) — read-only.
///
/// Menggabungkan flag kehadiran kelas ampuan, IPS/SP asuhan, dan distribusi
/// huruf kelas. Tidak menulis data apa pun; aksi hanya berpindah ke modul
/// sumber (presensi, nilai, bimbingan). Fallback ke seed Admin bila API gagal.
class DosenPantauanPage extends StatefulWidget {
  final String nidn;
  final ApiClient? apiClient;

  const DosenPantauanPage({super.key, required this.nidn, this.apiClient});

  @override
  State<DosenPantauanPage> createState() => _DosenPantauanPageState();
}

class _DosenPantauanPageState extends State<DosenPantauanPage> {
  ApiPantauan? _api;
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
    try {
      final data = await DosenApi(client).pantauan();
      if (!mounted) return;
      setState(() {
        _api = data;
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
    final api = _fromApi ? _api : null;
    final perhatian = api != null
        ? [
            for (final p in api.perhatian)
              _PerhatianVm(
                npm: p.npm,
                nama: p.nama,
                konteks: p.konteks,
                sinyal: p.sinyal,
                jenis: p.jenis,
                tingkat: p.tingkat,
              ),
          ]
        : _seedPerhatian();
    final distribusi = api != null
        ? [
            for (final d in api.distribusi)
              _DistribusiVm(
                kodeKelas: d.kodeKelas,
                namaMk: d.namaMk,
                sementara: d.sementara,
                terisi: d.terisi,
                distribusi: d.distribusi,
              ),
          ]
        : _seedDistribusi();
    final asuhan = api != null
        ? [
            for (final a in api.asuhan)
              _AsuhanVm(
                npm: a.npm,
                nama: a.nama,
                prodi: a.prodi,
                semester: a.semester,
                totalSks: a.totalSks,
                ips: a.ipsTerakhir,
                sp: a.spLevel,
                bimbinganTerakhir: a.bimbinganTerakhir,
              ),
          ]
        : _seedAsuhan();

    return AdminPageBody(
      eyebrow: 'Pantauan',
      title: 'Pantauan Mahasiswa',
      subtitle:
          'Flag kehadiran, IPS/SP asuhan, dan distribusi nilai kelas yang '
          'diampu. Hanya-baca — pilih aksi untuk membuka modul sumber.',
      action: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          StatusBadge(
            label: '${perhatian.length} perhatian',
            tone: perhatian.isEmpty ? BadgeTone.success : BadgeTone.pending,
          ),
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: _loading ? null : _loadApi,
            icon: const Icon(Icons.refresh),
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
        SectionHeader(
          eyebrow: 'Perhatian',
          title: 'Daftar perhatian',
          subtitle:
              'Gabungan sinyal kelas dan asuhan, terurut tingkat risiko. '
              'Ambang kehadiran '
              '${AdminThresholds.uasMinPct.toStringAsFixed(0)}% dan IPS '
              '< ${AdminThresholds.atRiskIps.toStringAsFixed(1)}.',
        ),
        if (perhatian.isEmpty)
          const AdminEmpty(
            icon: Icons.verified_outlined,
            title: 'Tidak ada mahasiswa berisiko',
            subtitle:
                'Belum ada sinyal kehadiran rendah atau IPS berisiko pada '
                'kelas ampuan dan asuhan Anda.',
          )
        else
          for (final p in perhatian) _PerhatianCard(perhatian: p, onAksi: _bukaModul),
        SectionHeader(
          eyebrow: 'Distribusi',
          title: 'Distribusi nilai kelas',
          subtitle: 'Informatif — distribusi sementara bila nilai belum final.',
        ),
        if (distribusi.isEmpty)
          const AdminEmpty(
            icon: Icons.bar_chart_outlined,
            title: 'Belum ada distribusi nilai',
            subtitle: 'Distribusi tampil setelah nilai kelas terisi.',
          )
        else
          for (final d in distribusi) _DistribusiCard(data: d),
        SectionHeader(
          eyebrow: 'Asuhan',
          title: 'Mahasiswa asuhan',
          subtitle: 'IPS terakhir, tren, dan penanda SP (bahan pembinaan).',
        ),
        if (asuhan.isEmpty)
          const AdminEmpty(
            icon: Icons.supervisor_account_outlined,
            title: 'Tidak memiliki mahasiswa asuhan',
            subtitle: 'Plotting dosen wali dilakukan admin akademik.',
          )
        else
          for (final a in asuhan) _AsuhanRingkasCard(asuhan: a),
      ],
    );
  }

  void _bukaModul(_PerhatianVm p) => context.go(p.aksiPath);

  List<_PerhatianVm> _seedPerhatian() {
    final kelas = kelasAmpuanFor(widget.nidn);
    final kodeByKelas = {for (final k in kelas) k.kelas.id: k.kode};
    final out = <_PerhatianVm>[];
    for (final s in seedSkrining()) {
      final kode = kodeByKelas[s.kelasId];
      if (kode == null) continue;
      final e = evaluateUas(
        total: s.total,
        hadir: s.hadir,
        dispensasi: s.dispensasi,
      );
      if (e.eligible) continue;
      out.add(
        _PerhatianVm(
          npm: s.npm,
          nama: s.nama,
          konteks: [kode],
          sinyal: ['Hadir ${e.percentage.toStringAsFixed(0)}%'],
          jenis: 'kehadiran',
          tingkat: 1,
        ),
      );
    }
    final asuhan = dashboardDosen(widget.nidn).asuhan;
    for (final a in asuhan) {
      final ipk = a.mahasiswa.ipk;
      if (ipk >= AdminThresholds.atRiskIps) continue;
      out.add(
        _PerhatianVm(
          npm: a.mahasiswa.npm,
          nama: a.mahasiswa.nama,
          konteks: const ['Asuhan'],
          sinyal: ['IPS ${ipk.toStringAsFixed(2)}'],
          jenis: 'ips',
          tingkat: 2,
        ),
      );
    }
    out.sort((a, b) {
      final t = b.tingkat.compareTo(a.tingkat);
      return t != 0 ? t : a.nama.compareTo(b.nama);
    });
    return out;
  }

  List<_DistribusiVm> _seedDistribusi() {
    final out = <_DistribusiVm>[];
    for (final k in kelasAmpuanFor(widget.nidn)) {
      final nilai = nilaiKelasFor(k.kelas.id);
      out.add(
        _DistribusiVm(
          kodeKelas: k.kode,
          namaMk: k.namaMk,
          sementara: nilai?.status != 'FINAL',
          terisi: nilai?.terisi ?? 0,
          distribusi: null,
        ),
      );
    }
    return out;
  }

  List<_AsuhanVm> _seedAsuhan() {
    final out = <_AsuhanVm>[];
    for (final a in dashboardDosen(widget.nidn).asuhan) {
      final m = a.mahasiswa;
      out.add(
        _AsuhanVm(
          npm: m.npm,
          nama: m.nama,
          prodi: a.prodi,
          semester: a.semester,
          totalSks: a.sks,
          ips: m.ipk,
          sp: null,
          bimbinganTerakhir: null,
        ),
      );
    }
    return out;
  }
}

class _PerhatianVm {
  const _PerhatianVm({
    required this.npm,
    required this.nama,
    required this.konteks,
    required this.sinyal,
    required this.jenis,
    required this.tingkat,
  });

  final String npm;
  final String nama;
  final List<String> konteks;
  final List<String> sinyal;
  final String jenis;
  final int tingkat;

  bool get _asuhan =>
      jenis == 'ips' ||
      jenis == 'sp' ||
      konteks.any((k) => k.toLowerCase() == 'asuhan');

  String get aksiLabel => _asuhan
      ? 'Bimbingan'
      : jenis == 'kehadiran'
      ? 'Presensi Kelas'
      : jenis == 'nilai'
      ? 'Nilai'
      : 'Tindak lanjut';

  String get aksiPath => _asuhan
      ? '/dosen/wali'
      : jenis == 'kehadiran'
      ? '/dosen/presensi'
      : jenis == 'nilai'
      ? '/dosen/nilai'
      : '/dosen/wali';

  String get jenisLabel => switch (jenis) {
    'kehadiran' => 'Kehadiran',
    'ips' => 'IPS',
    'sp' => 'SP',
    'nilai' => 'Nilai',
    _ => jenis.isEmpty ? 'Sinyal' : jenis[0].toUpperCase() + jenis.substring(1),
  };
}

class _DistribusiVm {
  const _DistribusiVm({
    required this.kodeKelas,
    required this.namaMk,
    required this.sementara,
    required this.terisi,
    required this.distribusi,
  });

  final String kodeKelas;
  final String namaMk;
  final bool sementara;
  final int terisi;
  final Map<String, int>? distribusi;
}

class _AsuhanVm {
  const _AsuhanVm({
    required this.npm,
    required this.nama,
    required this.prodi,
    required this.semester,
    required this.totalSks,
    required this.ips,
    required this.sp,
    required this.bimbinganTerakhir,
  });

  final String npm;
  final String nama;
  final String prodi;
  final int semester;
  final int totalSks;
  final double? ips;
  final String? sp;
  final DateTime? bimbinganTerakhir;
}

class _PerhatianCard extends StatelessWidget {
  final _PerhatianVm perhatian;
  final void Function(_PerhatianVm) onAksi;

  const _PerhatianCard({required this.perhatian, required this.onAksi});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tone = perhatian.tingkat >= 3
        ? BadgeTone.danger
        : perhatian.tingkat == 2
        ? BadgeTone.pending
        : BadgeTone.info;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
        width: double.infinity,
        child: BezelCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: cs.primary.withValues(alpha: 0.12),
                    child: Text(
                      perhatian.nama.isEmpty
                          ? '?'
                          : perhatian.nama.substring(0, 1).toUpperCase(),
                      style: TextStyle(
                        color: cs.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          perhatian.nama,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        Text(
                          perhatian.npm,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusBadge(
                    label: perhatian.jenisLabel,
                    tone: tone,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final k in perhatian.konteks)
                    StatusBadge(
                      label: k == 'Asuhan' ? 'Asuhan' : 'Kelas $k',
                      tone: BadgeTone.neutral,
                    ),
                  for (final s in perhatian.sinyal)
                    StatusBadge(label: s, tone: BadgeTone.danger),
                ],
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => onAksi(perhatian),
                  icon: const Icon(Icons.arrow_forward, size: 16),
                  label: Text(perhatian.aksiLabel),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DistribusiCard extends StatelessWidget {
  final _DistribusiVm data;

  const _DistribusiCard({required this.data});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dist = data.distribusi;
    final maxVal = dist == null
        ? 0
        : dist.values.fold<int>(0, (a, b) => a > b ? a : b);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
        width: double.infinity,
        child: BezelCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    data.kodeKelas,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Flexible(
                    child: Text(
                      data.namaMk,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                  StatusBadge(
                    label: data.sementara ? 'Sementara' : 'Final',
                    tone: data.sementara
                        ? BadgeTone.pending
                        : BadgeTone.success,
                  ),
                  StatusBadge(
                    label: '${data.terisi} terisi',
                    tone: BadgeTone.neutral,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (dist == null || maxVal == 0)
                Text(
                  data.terisi == 0
                      ? 'Belum ada nilai terisi pada kelas ini.'
                      : 'Rincian huruf belum tersedia pada data contoh. '
                            'Muat dari backend untuk melihat distribusi.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                )
              else
                for (final h in const ['A', 'AB', 'B', 'BC', 'C', 'D', 'E'])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 32,
                          child: Text(
                            h,
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: (dist[h] ?? 0) / maxVal,
                              minHeight: 7,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 26,
                          child: Text(
                            '${dist[h] ?? 0}',
                            textAlign: TextAlign.right,
                            style: Theme.of(context).textTheme.labelSmall,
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
}

class _AsuhanRingkasCard extends StatelessWidget {
  final _AsuhanVm asuhan;

  const _AsuhanRingkasCard({required this.asuhan});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ips = asuhan.ips;
    final ipsRendah = ips != null && ips < AdminThresholds.atRiskIps;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
        width: double.infinity,
        child: BezelCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 18,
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
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          asuhan.nama,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        Text(
                          '${asuhan.npm} · ${asuhan.prodi} · Semester '
                          '${asuhan.semester}',
                          style: Theme.of(context).textTheme.labelSmall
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
                    label: ips == null
                        ? 'IPS —'
                        : 'IPS ${ips.toStringAsFixed(2)}',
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
              if (ipsRendah) ... [
                const SizedBox(height: 8),
                Text(
                  'IPS di bawah ${AdminThresholds.atRiskIps.toStringAsFixed(1)} '
                  '— perlu perhatian bimbingan.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.error, fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
