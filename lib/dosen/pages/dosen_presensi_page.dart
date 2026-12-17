import 'package:flutter/material.dart';

import '../../admin/models/attendance.dart';
import '../../admin/models/attendance_seed.dart';
import '../../admin/rules/admin_thresholds.dart';
import '../../admin/widgets/admin_page.dart';
import '../../admin/widgets/bezel_card.dart';
import '../../admin/widgets/status_badge.dart';
import '../../app/widgets/status_banner.dart';
import '../../shared/api_client.dart';
import '../models/dosen_api.dart';
import '../models/dosen_data.dart';
import '../models/dosen_pdf.dart';
import '../models/pdf_saver.dart';
import '../widgets/dosen_ui.dart';

/// Presensi perkuliahan (`fitur_dosen/03`) + cetak rekap (`fitur_dosen/09`).
///
/// Mode API: pilih kelas → daftar pertemuan → buat pertemuan, absen massal
/// (HADIR/IZIN/SAKIT/ALPHA; DISPENSASI hanya-baca), skrining <75%, PDF.
/// Bila API tidak tersedia/gagal, jatuh ke rekap seed (mode baca-saja).
class DosenPresensiPage extends StatefulWidget {
  final String nidn;
  final ApiClient? apiClient;

  const DosenPresensiPage({super.key, required this.nidn, this.apiClient});

  @override
  State<DosenPresensiPage> createState() => _DosenPresensiPageState();
}

class _DosenPresensiPageState extends State<DosenPresensiPage> {
  ApiDashboard? _dash;
  ApiPresensiKelas? _presensi;
  ApiNilaiKelas? _nilaiPeserta;
  String? _kelasId;
  bool _fromApi = false;
  bool _loading = false;
  bool _loadingKelas = false;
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
    final api = DosenApi(client);
    try {
      final dash = await api.dashboard();
      if (!mounted) return;
      setState(() {
        _dash = dash;
        _fromApi = true;
        _loading = false;
        _apiError = null;
      });
      if (dash.kelas.isNotEmpty) {
        await _pilihKelas(dash.kelas.first.id);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _fromApi = false;
        _dash = null;
        _loading = false;
        _apiError = errorMessage(e);
      });
    }
  }

  Future<void> _pilihKelas(String id) async {
    final client = widget.apiClient;
    if (client == null) return;
    setState(() {
      _kelasId = id;
      _loadingKelas = true;
      _presensi = null;
      _nilaiPeserta = null;
    });
    final api = DosenApi(client);
    try {
      final pres = await api.presensiKelas(id);
      ApiNilaiKelas? nilai;
      try {
        nilai = await api.nilaiKelas(id);
      } catch (_) {
        nilai = null;
      }
      if (!mounted || _kelasId != id) return;
      setState(() {
        _presensi = pres;
        _nilaiPeserta = nilai;
        _loadingKelas = false;
      });
    } catch (e) {
      if (!mounted || _kelasId != id) return;
      setState(() => _loadingKelas = false);
      showAdminSnack(
        context,
        'Gagal memuat presensi: ${errorMessage(e)}',
        error: true,
      );
    }
  }

  Future<void> _reloadKelas() async {
    final id = _kelasId;
    if (id == null) return;
    await _pilihKelas(id);
  }

  List<_AbsenPeserta> _pesertaAktif(ApiPertemuan p) {
    final nilai = _nilaiPeserta;
    if (nilai != null && nilai.peserta.isNotEmpty) {
      return [
        for (final e in nilai.peserta)
          if (e.krsId.isNotEmpty)
            _AbsenPeserta(krsId: e.krsId, npm: e.npm, nama: e.namaLengkap),
      ];
    }
    if (p.rekap.isNotEmpty) {
      return [
        for (final r in p.rekap)
          if (r.krsId.isNotEmpty)
            _AbsenPeserta(krsId: r.krsId, npm: r.npm, nama: r.namaLengkap),
      ];
    }
    return const [];
  }

  List<_SkriningVm> _skriningApi() {
    final pres = _presensi;
    if (pres == null) return const [];
    final seen = <String, _AbsenPeserta>{};
    final nilai = _nilaiPeserta;
    if (nilai != null) {
      for (final e in nilai.peserta) {
        if (e.krsId.isNotEmpty) {
          seen[e.krsId] = _AbsenPeserta(
            krsId: e.krsId,
            npm: e.npm,
            nama: e.namaLengkap,
          );
        }
      }
    }
    for (final p in pres.items) {
      for (final r in p.rekap) {
        if (r.krsId.isEmpty || seen.containsKey(r.krsId)) continue;
        seen[r.krsId] = _AbsenPeserta(
          krsId: r.krsId,
          npm: r.npm,
          nama: r.namaLengkap,
        );
      }
    }
    final rows = <_SkriningVm>[];
    for (final mhs in seen.values) {
      var hadir = 0;
      var izin = 0;
      var sakit = 0;
      var alpha = 0;
      var dispensasi = 0;
      var total = 0;
      for (final p in pres.items) {
        for (final r in p.rekap) {
          if (r.krsId != mhs.krsId) continue;
          total++;
          switch (r.status) {
            case 'HADIR':
              hadir++;
            case 'IZIN':
              izin++;
            case 'SAKIT':
              sakit++;
            case 'DISPENSASI':
              dispensasi++;
            default:
              alpha++;
          }
          break;
        }
      }
      final e = evaluateUas(total: total, hadir: hadir, dispensasi: dispensasi);
      rows.add(
        _SkriningVm(
          krsId: mhs.krsId,
          npm: mhs.npm,
          nama: mhs.nama,
          hadir: hadir,
          izin: izin,
          sakit: sakit,
          alpha: alpha,
          dispensasi: dispensasi,
          total: total,
          pct: e.percentage,
          berisiko: total > 0 && !e.eligible,
        ),
      );
    }
    rows.sort((a, b) {
      final c = a.pct.compareTo(b.pct);
      return c != 0 ? c : a.nama.compareTo(b.nama);
    });
    return rows;
  }

  Future<void> _buatPertemuan(ApiKelas kelas) async {
    final client = widget.apiClient;
    if (client == null) return;
    final created = await showDialog<ApiPertemuan>(
      context: context,
      builder: (_) => _BuatPertemuanDialog(
        api: DosenApi(client),
        kelasId: kelas.id,
      ),
    );
    if (created == null || !mounted) return;
    showAdminSnack(context, 'Pertemuan ke-${created.pertemuanKe} dibuat.');
    await _reloadKelas();
    if (!mounted) return;
    await _bukaAbsen(created);
  }

  Future<void> _bukaAbsen(ApiPertemuan p) async {
    final client = widget.apiClient;
    if (client == null) return;
    final peserta = _pesertaAktif(p);
    if (peserta.isEmpty) {
      showAdminSnack(
        context,
        'Belum ada peserta KRS AKTIF / daftar peserta belum dimuat.',
        error: true,
      );
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _AbsenDialog(
        pertemuan: p,
        peserta: peserta,
        onSimpan: (items) =>
            DosenApi(client).simpanRekap(p.id, items).then((_) {}),
      ),
    );
    if (saved != true || !mounted) return;
    showAdminSnack(context, 'Rekap presensi tersimpan.');
    await _reloadKelas();
  }

  Future<void> _cetakPresensi({
    required String kodeKelas,
    required String namaMk,
    required String dosen,
    String? periode,
    required int pertemuan,
    required List<_SkriningVm> rows,
  }) async {
    setState(() => _busy = true);
    try {
      final bytes = await buildRekapPresensiPdf(
        RekapPresensiData(
          kodeKelas: kodeKelas,
          namaMk: namaMk,
          dosen: dosen,
          periode: periode,
          pertemuan: pertemuan,
          rows: [
            for (final r in rows)
              RekapPresensiRow(
                npm: r.npm,
                nama: r.nama,
                hadir: r.hadir,
                izin: r.izin,
                sakit: r.sakit,
                alpha: r.alpha,
                dispensasi: r.dispensasi,
                total: r.total,
                persentase: r.pct,
              ),
          ],
        ),
      );
      final saved = await savePdfBytes(
        bytes,
        pdfFileName('presensi_${kodeKelas}_$periode'),
      );
      if (!mounted) return;
      showAdminSnack(context, 'PDF rekap presensi disimpan: $saved');
    } catch (e) {
      if (!mounted) return;
      showAdminSnack(context, 'Gagal membuat PDF: ${errorMessage(e)}', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final seed = dashboardDosen(widget.nidn);
    final api = _fromApi ? _dash : null;
    final seedPertemuan = seed.kelas.fold<int>(
      0,
      (sum, k) => sum + k.pertemuan,
    );
    final apiPertemuan = api == null
        ? 0
        : api.kelas.fold<int>(0, (sum, k) => sum + k.pertemuan);
    final totalPertemuan = api != null ? apiPertemuan : seedPertemuan;
    final totalTarget = (api != null ? api.kelas.length : seed.kelas.length) *
        AdminThresholds.meetingsTarget;

    return AdminPageBody(
      eyebrow: 'Presensi',
      title: 'Presensi Perkuliahan',
      subtitle:
          'Progres pertemuan, absen massal, dan rekap kehadiran kelas yang '
          'diampu. Ambang skrining ${AdminThresholds.uasMinPct.toStringAsFixed(0)}%.',
      action: StatusBadge(
        label: '$totalPertemuan/$totalTarget',
        tone: BadgeTone.neutral,
      ),
      children: [
        if (_loading || _busy)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: LinearProgressIndicator(),
          ),
        if (_fromApi && api != null)
          ..._buildApi(context, api)
        else
          ..._buildSeed(context, seed),
      ],
    );
  }

  List<Widget> _buildSeed(BuildContext context, DosenDashboard seed) {
    return [
      if (widget.apiClient != null && !_loading)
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
      if (seed.kelas.isEmpty)
        const AdminEmpty(
          icon: Icons.fact_check_outlined,
          title: 'Belum ada kelas',
          subtitle: 'Presensi hanya untuk kelas yang Anda ampu.',
        )
      else
        for (final k in seed.kelas) _PresensiSeedCard(kelas: k, onCetak: _cetakSeed),
    ];
  }

  Future<void> _cetakSeed(KelasAmpuan k) async {
    final skrining = skriningKelasFor(k.kelas.id);
    final rows = [
      for (final s in skrining)
        _SkriningVm(
          npm: s.mahasiswa.npm,
          nama: s.mahasiswa.nama,
          hadir: s.mahasiswa.hadir,
          izin: 0,
          sakit: 0,
          alpha: (s.mahasiswa.total -
                  s.mahasiswa.hadir -
                  s.mahasiswa.dispensasi)
              .clamp(0, 1 << 30),
          dispensasi: s.mahasiswa.dispensasi,
          total: s.mahasiswa.total,
          pct: s.eligibility.percentage,
          berisiko: s.berisiko,
        ),
    ];
    final seed = dashboardDosen(widget.nidn);
    await _cetakPresensi(
      kodeKelas: k.kode,
      namaMk: k.namaMk,
      dosen: seed.profile?.nama ?? widget.nidn,
      periode: seed.periode?.nama,
      pertemuan: k.pertemuan,
      rows: rows,
    );
  }

  List<Widget> _buildApi(BuildContext context, ApiDashboard dash) {
    if (dash.kelas.isEmpty) {
      return const [
        AdminEmpty(
          icon: Icons.fact_check_outlined,
          title: 'Belum ada kelas',
          subtitle: 'Presensi hanya untuk kelas yang Anda ampu.',
        ),
      ];
    }
    final kelasId = _kelasId ?? dash.kelas.first.id;
    final kelas = dash.kelas.firstWhere(
      (k) => k.id == kelasId,
      orElse: () => dash.kelas.first,
    );
    final skrining = _skriningApi();
    final pres = _presensi;
    final pertemuanCount = pres?.items.length ?? kelas.pertemuan;
    final berisiko = skrining.where((s) => s.berisiko).length;

    return [
      BezelCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Kelas diampu', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 6),
            DropdownButton<String>(
              value: kelas.id,
              isExpanded: true,
              items: [
                for (final k in dash.kelas)
                  DropdownMenuItem(
                    value: k.id,
                    child: Text(
                      '${k.kode} · ${k.namaMk} (${k.sks} SKS)',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _loadingKelas
                  ? null
                  : (v) {
                      if (v != null && v != _kelasId) _pilihKelas(v);
                    },
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (_loadingKelas)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(child: CircularProgressIndicator()),
        )
      else ...[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(kelas.kode, style: Theme.of(context).textTheme.titleMedium),
            Text(
              kelas.namaMk,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            StatusBadge(
              label: '$pertemuanCount/${AdminThresholds.meetingsTarget}',
              tone: BadgeTone.neutral,
            ),
            StatusBadge(
              label: kelas.pengampuUtama ? 'Pengampu utama' : 'Co-dosen',
              tone: kelas.pengampuUtama ? BadgeTone.info : BadgeTone.neutral,
            ),
            if (berisiko > 0)
              StatusBadge(
                label:
                    '$berisiko < ${AdminThresholds.uasMinPct.toStringAsFixed(0)}%',
                tone: BadgeTone.danger,
              ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : () => _buatPertemuan(kelas),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Buat pertemuan'),
            ),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _cetakPresensi(
                      kodeKelas: kelas.kode,
                      namaMk: kelas.namaMk,
                      dosen: dash.profile?.nama ?? widget.nidn,
                      periode: dash.periodeNama,
                      pertemuan: pres?.items.length ?? 0,
                      rows: skrining,
                    ),
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
              label: const Text('Cetak PDF'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (pres == null)
          const AdminEmpty(
            icon: Icons.event_note_outlined,
            title: 'Presensi belum dimuat',
            subtitle: 'Pilih kelas atau muat ulang halaman.',
          )
        else ...[
          Text(
            'Pertemuan (${pres.items.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (pres.items.isEmpty)
            const AdminEmpty(
              icon: Icons.event_busy_outlined,
              title: 'Belum ada pertemuan',
              subtitle: 'Buat pertemuan pertama lalu isi absen massal peserta.',
            )
          else
            for (final p in pres.items)
              _PertemuanApiCard(
                pertemuan: p,
                onAbsen: () => _bukaAbsen(p),
              ),
          const SizedBox(height: 12),
          Text(
            'Skrining kehadiran (${skrining.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (skrining.isEmpty)
            Text(
              'Belum ada peserta KRS AKTIF / rekap tersimpan pada kelas ini.',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else
            for (final s in skrining)
              AdminListRow(
                dense: true,
                leading: CircleAvatar(
                  radius: 16,
                  child: Text(
                    s.nama.isEmpty ? '?' : s.nama.substring(0, 1).toUpperCase(),
                  ),
                ),
                title: Text(s.nama),
                subtitle: Text(
                  '${s.npm} · H ${s.hadir} · I ${s.izin} · S ${s.sakit} · '
                  'A ${s.alpha} · D ${s.dispensasi} · '
                  '${s.pct.toStringAsFixed(1)}%',
                ),
                trailing: StatusBadge(
                  label: s.berisiko ? 'Berisiko' : 'Memenuhi',
                  tone: s.berisiko ? BadgeTone.danger : BadgeTone.success,
                ),
              ),
        ],
      ],
    ];
  }
}

class _SkriningVm {
  const _SkriningVm({
    required this.npm,
    required this.nama,
    required this.hadir,
    required this.izin,
    required this.sakit,
    required this.alpha,
    required this.dispensasi,
    required this.total,
    required this.pct,
    required this.berisiko,
    this.krsId = '',
  });
  final String krsId;
  final String npm;
  final String nama;
  final int hadir;
  final int izin;
  final int sakit;
  final int alpha;
  final int dispensasi;
  final int total;
  final double pct;
  final bool berisiko;
}

class _AbsenPeserta {
  const _AbsenPeserta({
    required this.krsId,
    required this.npm,
    required this.nama,
  });
  final String krsId;
  final String npm;
  final String nama;
}

class _PertemuanApiCard extends StatelessWidget {
  final ApiPertemuan pertemuan;
  final VoidCallback onAbsen;

  const _PertemuanApiCard({required this.pertemuan, required this.onAbsen});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final jam = pertemuan.jamMulai == null && pertemuan.jamSelesai == null
        ? null
        : '${pertemuan.jamMulai ?? '-'}–${pertemuan.jamSelesai ?? '-'}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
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
                    'Pertemuan ke-${pertemuan.pertemuanKe}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  StatusBadge(label: pertemuan.metode, tone: BadgeTone.neutral),
                  StatusBadge(
                    label: pertemuan.sudahTercatat
                        ? '${pertemuan.rekap.length} tercatat'
                        : 'Belum diisi',
                    tone: pertemuan.sudahTercatat
                        ? BadgeTone.success
                        : BadgeTone.pending,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${formatTanggal(pertemuan.tanggal)}'
                '${jam == null ? '' : ' · $jam'}'
                '${pertemuan.topik == null || pertemuan.topik!.isEmpty ? '' : ' · ${pertemuan.topik}'}',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onAbsen,
                  icon: Icon(
                    pertemuan.sudahTercatat ? Icons.edit_outlined : Icons.checklist,
                    size: 18,
                  ),
                  label: Text(
                    pertemuan.sudahTercatat ? 'Ubah presensi' : 'Isi presensi',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BuatPertemuanDialog extends StatefulWidget {
  final DosenApi api;
  final String kelasId;

  const _BuatPertemuanDialog({required this.api, required this.kelasId});

  @override
  State<_BuatPertemuanDialog> createState() => _BuatPertemuanDialogState();
}

class _BuatPertemuanDialogState extends State<_BuatPertemuanDialog> {
  final _topik = TextEditingController();
  final _jamMulai = TextEditingController();
  final _jamSelesai = TextEditingController();
  DateTime _tanggal = DateTime.now();
  String _metode = 'LURING';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _topik.dispose();
    _jamMulai.dispose();
    _jamSelesai.dispose();
    super.dispose();
  }

  Future<void> _pilihTanggal() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _tanggal,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) setState(() => _tanggal = picked);
  }

  Future<void> _simpan() async {
    final mulai = _jamMulai.text.trim();
    final selesai = _jamSelesai.text.trim();
    final re = RegExp(r'^\d{2}:\d{2}$');
    if ((mulai.isNotEmpty && !re.hasMatch(mulai)) ||
        (selesai.isNotEmpty && !re.hasMatch(selesai))) {
      setState(() => _error = 'Format jam harus HH:MM, mis. 08:00.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final created = await widget.api.buatPertemuan(
        kelasId: widget.kelasId,
        tanggal: _tanggal,
        topik: _topik.text.trim().isEmpty ? null : _topik.text.trim(),
        metode: _metode,
        jamMulai: mulai.isEmpty ? null : mulai,
        jamSelesai: selesai.isEmpty ? null : selesai,
      );
      if (!mounted) return;
      Navigator.of(context).pop(created);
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
      title: const Text('Buat pertemuan'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Nomor pertemuan diisi otomatis (berikutnya).',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _saving ? null : _pilihTanggal,
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text('Tanggal: ${formatTanggal(_tanggal)}'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _topik,
                enabled: !_saving,
                decoration: const InputDecoration(
                  labelText: 'Topik (opsional)',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _metode,
                decoration: const InputDecoration(
                  labelText: 'Metode',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(value: 'LURING', child: Text('Luring')),
                  DropdownMenuItem(value: 'DARING', child: Text('Daring')),
                  DropdownMenuItem(value: 'HYBRID', child: Text('Hybrid')),
                ],
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _metode = v ?? 'LURING'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _jamMulai,
                      enabled: !_saving,
                      keyboardType: TextInputType.datetime,
                      decoration: const InputDecoration(
                        labelText: 'Jam mulai',
                        hintText: '08:00',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _jamSelesai,
                      enabled: !_saving,
                      keyboardType: TextInputType.datetime,
                      decoration: const InputDecoration(
                        labelText: 'Jam selesai',
                        hintText: '09:40',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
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

class _AbsenDialog extends StatefulWidget {
  final ApiPertemuan pertemuan;
  final List<_AbsenPeserta> peserta;
  final Future<void> Function(List<Map<String, Object?>> items) onSimpan;

  const _AbsenDialog({
    required this.pertemuan,
    required this.peserta,
    required this.onSimpan,
  });

  @override
  State<_AbsenDialog> createState() => _AbsenDialogState();
}

class _AbsenDialogState extends State<_AbsenDialog> {
  final Map<String, String> _status = {};
  final Map<String, String?> _keterangan = {};
  final Map<String, bool> _dispensasi = {};
  bool _saving = false;
  String? _error;

  static const _editable = ['HADIR', 'IZIN', 'SAKIT', 'ALPHA'];

  @override
  void initState() {
    super.initState();
    final existing = <String, ApiRekapItem>{
      for (final r in widget.pertemuan.rekap) r.krsId: r,
    };
    for (final p in widget.peserta) {
      final prev = existing[p.krsId];
      _keterangan[p.krsId] = prev?.keterangan;
      if (prev?.status == 'DISPENSASI') {
        _dispensasi[p.krsId] = true;
        _status[p.krsId] = 'DISPENSASI';
      } else {
        _dispensasi[p.krsId] = false;
        final s = prev?.status;
        _status[p.krsId] = s != null && _editable.contains(s) ? s : 'HADIR';
      }
    }
  }

  Future<void> _simpan() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final items = <Map<String, Object?>>[
      for (final p in widget.peserta)
        {
          'krs_id': p.krsId,
          'status': _status[p.krsId] ?? 'HADIR',
          'keterangan': _keterangan[p.krsId],
        },
    ];
    try {
      await widget.onSimpan(items);
      if (!mounted) return;
      Navigator.of(context).pop(true);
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
    final jumlahTercatat = _status.values
        .where((s) => s == 'HADIR')
        .length;
    return AlertDialog(
      title: Text('Presensi pertemuan ke-${widget.pertemuan.pertemuanKe}'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${formatTanggal(widget.pertemuan.tanggal)} · '
              '${widget.pertemuan.metode} · ${widget.peserta.length} peserta '
              'KRS AKTIF. DISPENSASI hanya dapat diberikan/dicabut admin.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: widget.peserta.length,
                itemBuilder: (_, i) {
                  final p = widget.peserta[i];
                  final locked = _dispensasi[p.krsId] == true;
                  final status = _status[p.krsId] ?? 'HADIR';
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.nama,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                              Text(
                                p.npm,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (locked)
                          const StatusBadge(
                            label: 'DISPENSASI',
                            tone: BadgeTone.info,
                          )
                        else
                          Container(
                            width: 124,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              border: Border.all(color: cs.outline),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: status,
                                isExpanded: true,
                                isDense: true,
                                items: [
                                  for (final s in _editable)
                                    DropdownMenuItem(
                                      value: s,
                                      child: Text(s),
                                    ),
                                ],
                                onChanged: _saving
                                    ? null
                                    : (v) {
                                        if (v != null) {
                                          setState(() => _status[p.krsId] = v);
                                        }
                                      },
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (_error != null) ...[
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
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _saving ? null : _simpan,
          child: Text(
            _saving ? 'Menyimpan...' : 'Simpan ($jumlahTercatat hadir)',
          ),
        ),
      ],
    );
  }
}

class _PresensiSeedCard extends StatelessWidget {
  final KelasAmpuan kelas;
  final Future<void> Function(KelasAmpuan) onCetak;

  const _PresensiSeedCard({required this.kelas, required this.onCetak});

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
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  onPressed: () => onCetak(kelas),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: const Text('Cetak PDF'),
                ),
              ),
              const SizedBox(height: 6),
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
    'TERLAMBAT 1-2' => BadgeTone.pending,
    _ => BadgeTone.danger,
  };
}
