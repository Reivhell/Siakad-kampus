import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../admin/models/grading.dart';
import '../../admin/rules/grade_scale.dart';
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

/// Nilai & finalisasi (`fitur_dosen/04`) + cetak rekap (`09`).
///
/// Mode API: grid komponen Tugas/UTS/UAS per peserta, preview NA/huruf
/// memakai aturan yang sama dengan server, simpan batch, finalisasi (pengampu
/// utama saja), distribusi & rata-rata, PDF. Setelah FINAL grid read-only.
class DosenNilaiPage extends StatefulWidget {
  final String nidn;
  final ApiClient? apiClient;

  const DosenNilaiPage({super.key, required this.nidn, this.apiClient});

  @override
  State<DosenNilaiPage> createState() => _DosenNilaiPageState();
}

class _DosenNilaiPageState extends State<DosenNilaiPage> {
  ApiDashboard? _dash;
  ApiNilaiKelas? _nilai;
  String? _kelasId;
  final Map<String, _NilaiEdit> _edits = {};
  bool _fromApi = false;
  bool _loading = false;
  bool _loadingKelas = false;
  bool _saving = false;
  String? _apiError;

  @override
  void initState() {
    super.initState();
    _loadApi();
  }

  @override
  void dispose() {
    for (final e in _edits.values) {
      e.dispose();
    }
    _edits.clear();
    super.dispose();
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

  void _gantiNilai(ApiNilaiKelas data) {
    final old = _edits.values.toList();
    _edits.clear();
    for (final p in data.peserta) {
      _edits[p.krsId] = _NilaiEdit(
        p.nilaiTugas,
        p.nilaiUts,
        p.nilaiUas,
      );
    }
    _nilai = data;
    if (old.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final c in old) {
          c.dispose();
        }
      });
    }
  }

  Future<void> _pilihKelas(String id) async {
    final client = widget.apiClient;
    if (client == null) return;
    setState(() {
      _kelasId = id;
      _loadingKelas = true;
      _nilai = null;
    });
    try {
      final data = await DosenApi(client).nilaiKelas(id);
      if (!mounted || _kelasId != id) return;
      setState(() {
        _gantiNilai(data);
        _loadingKelas = false;
      });
    } catch (e) {
      if (!mounted || _kelasId != id) return;
      setState(() => _loadingKelas = false);
      showAdminSnack(
        context,
        'Gagal memuat nilai: ${errorMessage(e)}',
        error: true,
      );
    }
  }

  double? _parse(String text) =>
      double.tryParse(text.trim().replaceAll(',', '.'));

  double? _previewNa(_NilaiEdit e, Map<String, double> bobot) {
    final t = _parse(e.tugas.text);
    final uts = _parse(e.uts.text);
    final uas = _parse(e.uas.text);
    if (t == null || uts == null || uas == null) return null;
    if (t < 0 || t > 100 || uts < 0 || uts > 100 || uas < 0 || uas > 100) {
      return null;
    }
    final weights = <String, double>{
      'tugas': bobot['tugas'] ?? 20,
      'uts': bobot['uts'] ?? 30,
      'uas': bobot['uas'] ?? 50,
    };
    try {
      return weightedFinal(weights, {'tugas': t, 'uts': uts, 'uas': uas});
    } catch (_) {
      return null;
    }
  }

  String? _validasiInput() {
    for (final entry in _edits.entries) {
      for (final pair in [
        ('Tugas', entry.value.tugas.text),
        ('UTS', entry.value.uts.text),
        ('UAS', entry.value.uas.text),
      ]) {
        final raw = pair.$2.trim();
        if (raw.isEmpty) continue;
        final v = _parse(raw);
        if (v == null) {
          return 'Nilai ${pair.$1} tidak berupa angka.';
        }
        if (v < 0 || v > 100) {
          return 'Nilai ${pair.$1} harus 0–100.';
        }
      }
    }
    return null;
  }

  Future<void> _simpan() async {
    final client = widget.apiClient;
    final data = _nilai;
    final id = _kelasId;
    if (client == null || data == null || id == null) return;
    final err = _validasiInput();
    if (err != null) {
      showAdminSnack(context, err, error: true);
      return;
    }
    final items = <Map<String, Object?>>[
      for (final p in data.peserta)
        if (_edits[p.krsId] != null)
          {
            'krs_id': p.krsId,
            'nilai_tugas': _parseOrNull(_edits[p.krsId]!.tugas.text),
            'nilai_uts': _parseOrNull(_edits[p.krsId]!.uts.text),
            'nilai_uas': _parseOrNull(_edits[p.krsId]!.uas.text),
          },
    ];
    if (items.isEmpty) {
      showAdminSnack(context, 'Tidak ada peserta untuk disimpan.', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final result = await DosenApi(client).simpanNilai(
        kelasId: id,
        items: items,
      );
      if (!mounted || _kelasId != id) return;
      setState(() {
        _gantiNilai(result);
        _saving = false;
      });
      showAdminSnack(
        context,
        'Nilai tersimpan. NA, huruf, dan bobot dihitung server.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAdminSnack(context, 'Gagal menyimpan nilai: ${errorMessage(e)}', error: true);
    }
  }

  double? _parseOrNull(String text) => _parse(text);

  Future<void> _finalisasi() async {
    final client = widget.apiClient;
    final data = _nilai;
    final id = _kelasId;
    if (client == null || data == null || id == null) return;
    if (!data.pengampuUtama) {
      showAdminSnack(
        context,
        'Hanya pengampu utama yang dapat memfinalisasi nilai.',
        error: true,
      );
      return;
    }
    final belum = data.peserta.where((p) => !p.lengkap).length;
    if (belum > 0) {
      showAdminSnack(
        context,
        'Masih ada $belum peserta dengan komponen belum lengkap. '
        'Lengkapi Tugas, UTS, dan UAS lalu simpan terlebih dahulu.',
        error: true,
      );
      return;
    }
    final ok = await dialogKonfirmasi(
      context,
      title: 'Finalisasi nilai ${data.kodeKelas}?',
      message:
          'Setelah final, komponen nilai terkunci untuk seluruh peserta. '
          'Koreksi hanya dapat dibuka kembali melalui proses admin. '
          'Pastikan semua nilai sudah benar.',
      confirmLabel: 'Finalisasi',
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      final result = await DosenApi(client).finalisasiNilai(id);
      if (!mounted || _kelasId != id) return;
      setState(() {
        _gantiNilai(result);
        _saving = false;
      });
      // Segarkan dashboard (kelas belum final) di latar.
      try {
        final dash = await DosenApi(client).dashboard();
        if (mounted) setState(() => _dash = dash);
      } catch (_) {
        // abaikan; status kelas tetap dari respons finalisasi
      }
      if (!mounted) return;
      showAdminSnack(context, 'Nilai kelas difinalisasi.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAdminSnack(context, 'Gagal finalisasi: ${errorMessage(e)}', error: true);
    }
  }

  Future<void> _cetakNilai(ApiNilaiKelas data, ApiDashboard dash) async {
    setState(() => _saving = true);
    try {
      final bytes = await buildRekapNilaiPdf(
        RekapNilaiData(
          kodeKelas: data.kodeKelas,
          namaMk: data.namaMk,
          sks: data.sks,
          dosen: dash.profile?.nama ?? widget.nidn,
          periode: dash.periodeNama,
          status: data.sudahFinal ? 'FINAL' : 'DRAFT',
          rows: [
            for (final p in data.peserta)
              RekapNilaiRow(
                npm: p.npm,
                nama: p.namaLengkap,
                tugas: p.nilaiTugas,
                uts: p.nilaiUts,
                uas: p.nilaiUas,
                na: p.nilaiAkhir,
                huruf: p.hurufNilai,
              ),
          ],
        ),
      );
      final saved = await savePdfBytes(
        bytes,
        pdfFileName('nilai_${data.kodeKelas}_${data.status}'),
      );
      if (!mounted) return;
      showAdminSnack(context, 'PDF rekap nilai disimpan: $saved');
    } catch (e) {
      if (!mounted) return;
      showAdminSnack(context, 'Gagal membuat PDF: ${errorMessage(e)}', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final seed = dashboardDosen(widget.nidn);
    final api = _fromApi ? _dash : null;
    final belumFinal = api?.kelasBelumFinal ?? seed.kelasBelumFinal;

    return AdminPageBody(
      eyebrow: 'Nilai',
      title: 'Nilai & Finalisasi',
      subtitle:
          'Input komponen Tugas/UTS/UAS, NA dan huruf dihitung server '
          '(bobot 20/30/50). Finalisasi hanya oleh pengampu utama.',
      action: StatusBadge(
        label: '$belumFinal belum final',
        tone: belumFinal == 0 ? BadgeTone.success : BadgeTone.pending,
      ),
      children: [
        if (_loading || _saving)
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
          icon: Icons.grade_outlined,
          title: 'Belum ada kelas',
          subtitle: 'Nilai hanya untuk kelas yang Anda ampu.',
        )
      else
        for (final k in seed.kelas) _NilaiSeedCard(kelas: k),
    ];
  }

  List<Widget> _buildApi(BuildContext context, ApiDashboard dash) {
    if (dash.kelas.isEmpty) {
      return const [
        AdminEmpty(
          icon: Icons.grade_outlined,
          title: 'Belum ada kelas',
          subtitle: 'Nilai hanya untuk kelas yang Anda ampu.',
        ),
      ];
    }
    final kelasId = _kelasId ?? dash.kelas.first.id;
    final kelas = dash.kelas.firstWhere(
      (k) => k.id == kelasId,
      orElse: () => dash.kelas.first,
    );
    final data = _nilai;
    final finalDoc = data?.sudahFinal ?? false;
    final canEdit = data != null && !finalDoc;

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
              onChanged: _loadingKelas || _saving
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
      else if (data == null)
        const AdminEmpty(
          icon: Icons.grading_outlined,
          title: 'Nilai belum dimuat',
          subtitle: 'Pilih kelas atau muat ulang halaman.',
        )
      else ...[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${data.kodeKelas} · ${data.namaMk}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            StatusBadge(
              label: data.status,
              tone: finalDoc
                  ? BadgeTone.success
                  : data.status == 'DRAFT'
                  ? BadgeTone.pending
                  : BadgeTone.neutral,
            ),
            StatusBadge(
              label: data.pengampuUtama ? 'Pengampu utama' : 'Co-dosen',
              tone: data.pengampuUtama ? BadgeTone.info : BadgeTone.neutral,
            ),
            StatusBadge(
              label: '${data.peserta.where((p) => p.lengkap).length}/'
                  '${data.peserta.length} lengkap',
              tone: BadgeTone.neutral,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (finalDoc)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: StatusBanner(
              tone: StatusBannerTone.success,
              icon: Icons.lock_outline,
              message:
                  'Nilai kelas sudah FINAL dan terkunci. Perbaikan hanya '
                  'melalui proses unlock manual admin (fitur P2 belum aktif).',
            ),
          )
        else if (!data.pengampuUtama)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: StatusBanner(
              tone: StatusBannerTone.info,
              icon: Icons.info_outline,
              message:
                  'Anda co-dosen: komponen nilai dapat diisi, tetapi '
                  'finalisasi hanya dapat dilakukan pengampu utama.',
            ),
          ),
        if (data.peserta.isEmpty)
          const AdminEmpty(
            icon: Icons.people_outline,
            title: 'Belum ada peserta KRS AKTIF',
            subtitle:
                'Nilai hanya untuk peserta dengan KRS berstatus AKTIF.',
          )
        else ...[
          for (final p in data.peserta)
            _PesertaNilaiCard(
              peserta: p,
              edit: _edits[p.krsId],
              bobot: data.bobot,
              canEdit: canEdit && !_saving,
              previewNa: _edits[p.krsId] == null
                  ? null
                  : _previewNa(_edits[p.krsId]!, data.bobot),
              onChanged: () => setState(() {}),
            ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: canEdit && !_saving && _edits.isNotEmpty
                  ? _simpan
                  : null,
              icon: const Icon(Icons.save_outlined, size: 18),
              label: const Text('Simpan nilai'),
            ),
            if (data.pengampuUtama && !finalDoc)
              OutlinedButton.icon(
                onPressed: _saving || !data.semuaLengkap ? null : _finalisasi,
                icon: const Icon(Icons.lock_outline, size: 18),
                label: const Text('Finalisasi'),
              ),
            OutlinedButton.icon(
              onPressed: _saving ? null : () => _cetakNilai(data, dash),
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
              label: const Text('Cetak PDF'),
            ),
          ],
        ),
        if (!finalDoc && !data.semuaLengkap)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Tombol finalisasi aktif setelah semua peserta memiliki '
              'nilai Tugas, UTS, dan UAS.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 14),
        _DistribusiCard(data: data),
      ],
    ];
  }
}

class _NilaiEdit {
  _NilaiEdit(double? tugas, double? uts, double? uas)
    : tugas = TextEditingController(text: _fmt(tugas)),
      uts = TextEditingController(text: _fmt(uts)),
      uas = TextEditingController(text: _fmt(uas));

  final TextEditingController tugas;
  final TextEditingController uts;
  final TextEditingController uas;

  static String _fmt(double? v) {
    if (v == null) return '';
    final s = v.toStringAsFixed(2);
    if (s.endsWith('.00')) return s.substring(0, s.length - 3);
    if (s.endsWith('0')) return s.substring(0, s.length - 1);
    return s;
  }

  void dispose() {
    tugas.dispose();
    uts.dispose();
    uas.dispose();
  }
}

class _PesertaNilaiCard extends StatelessWidget {
  final ApiNilaiPeserta peserta;
  final _NilaiEdit? edit;
  final Map<String, double> bobot;
  final bool canEdit;
  final double? previewNa;
  final VoidCallback onChanged;

  const _PesertaNilaiCard({
    required this.peserta,
    required this.edit,
    required this.bobot,
    required this.canEdit,
    required this.previewNa,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final na = previewNa ?? peserta.nilaiAkhir;
    String? huruf;
    if (previewNa != null) {
      try {
        huruf = convertScore(previewNa!).huruf;
      } catch (_) {
        huruf = null;
      }
    }
    huruf ??= peserta.hurufNilai;
    final editable = edit != null && canEdit;
    final formatters = [
      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
    ];

    Widget field(String label, TextEditingController? c) => TextField(
      controller: c,
      enabled: editable,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: formatters,
      textAlign: TextAlign.center,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 8,
          vertical: 10,
        ),
      ),
      onChanged: (_) => onChanged(),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
        width: double.infinity,
        child: BezelCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    child: Text(
                      peserta.namaLengkap.isEmpty
                          ? '?'
                          : peserta.namaLengkap.substring(0, 1).toUpperCase(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          peserta.namaLengkap,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        Text(
                          peserta.npm,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusBadge(
                    label: na == null ? 'NA —' : 'NA ${na.toStringAsFixed(1)}',
                    tone: BadgeTone.neutral,
                  ),
                  const SizedBox(width: 6),
                  StatusBadge(
                    label: huruf ?? '—',
                    tone: _gradeTone(huruf),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: field('Tugas', edit?.tugas)),
                  const SizedBox(width: 8),
                  Expanded(child: field('UTS', edit?.uts)),
                  const SizedBox(width: 8),
                  Expanded(child: field('UAS', edit?.uas)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                editable
                    ? 'Bobot Tugas ${bobot['tugas'] ?? 20}% · UTS '
                          '${bobot['uts'] ?? 30}% · UAS ${bobot['uas'] ?? 50}%'
                    : peserta.sudahFinal
                    ? 'Final — komponen terkunci.'
                    : 'Hanya baca.',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static BadgeTone _gradeTone(String? huruf) {
    if (huruf == null) return BadgeTone.neutral;
    if (isPassingGrade(huruf)) return BadgeTone.success;
    return BadgeTone.danger;
  }
}

class _DistribusiCard extends StatelessWidget {
  final ApiNilaiKelas data;

  const _DistribusiCard({required this.data});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dist = data.distribusi;
    final maxVal = dist.values.fold<int>(0, (a, b) => a > b ? a : b);
    final rata = data.rataRata;
    return SizedBox(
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
                  'Distribusi huruf',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                StatusBadge(
                  label: data.sudahFinal ? 'Final' : 'Sementara',
                  tone: data.sudahFinal
                      ? BadgeTone.success
                      : BadgeTone.pending,
                ),
                StatusBadge(
                  label: rata == null
                      ? 'Rata-rata —'
                      : 'Rata-rata ${rata.toStringAsFixed(2)}',
                  tone: BadgeTone.neutral,
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (maxVal == 0)
              Text(
                'Belum ada huruf tersimpan pada kelas ini.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              )
            else
              for (final h in const ['A', 'AB', 'B', 'BC', 'C', 'D', 'E'])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 34,
                        child: Text(
                          h,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: maxVal == 0 ? 0 : (dist[h] ?? 0) / maxVal,
                            minHeight: 8,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 28,
                        child: Text(
                          '${dist[h] ?? 0}',
                          textAlign: TextAlign.right,
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _NilaiSeedCard extends StatelessWidget {
  final KelasAmpuan kelas;

  const _NilaiSeedCard({required this.kelas});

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
