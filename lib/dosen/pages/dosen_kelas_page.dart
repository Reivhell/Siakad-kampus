import 'package:flutter/material.dart';

import '../../admin/models/master_seed.dart';
import '../../admin/rules/admin_thresholds.dart';
import '../../admin/widgets/admin_page.dart';
import '../../admin/widgets/bezel_card.dart';
import '../../admin/widgets/status_badge.dart';
import '../../app/widgets/status_banner.dart';
import '../../shared/api_client.dart';
import '../models/dosen_api.dart';
import '../models/dosen_data.dart';
import '../widgets/dosen_ui.dart';

/// Kelas & jadwal mengajar (`fitur_dosen/02`) — read-only, data API dengan
/// fallback seed Admin saat backend tidak tersedia.
class DosenKelasPage extends StatefulWidget {
  final String nidn;
  final ApiClient? apiClient;

  const DosenKelasPage({super.key, required this.nidn, this.apiClient});

  @override
  State<DosenKelasPage> createState() => _DosenKelasPageState();
}

class _DosenKelasPageState extends State<DosenKelasPage> {
  ApiDashboard? _api;
  final Map<String, List<ApiPeserta>> _pesertaApi = {};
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
      final peserta = <String, List<ApiPeserta>>{};
      for (final k in dash.kelas) {
        try {
          peserta[k.id] = (await api.pesertaKelas(k.id)).items;
        } catch (_) {
          peserta[k.id] = const [];
        }
      }
      if (!mounted) return;
      setState(() {
        _api = dash;
        _pesertaApi
          ..clear()
          ..addAll(peserta);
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
    final seed = dashboardDosen(widget.nidn);
    final api = _fromApi ? _api : null;
    final periode = api?.periodeNama ?? seed.periode?.nama ?? 'Periode aktif';

    final kelas = api != null
        ? [
            for (final k in api.kelas)
              _KelasVm(
                kode: k.kode,
                namaMk: k.namaMk,
                sks: k.sks,
                utama: k.pengampuUtama,
                kapasitas: k.kapasitas,
                terdaftar: k.terdaftar,
                pesertaAktif: k.pesertaAktif,
                krsDraft: k.krsDraft,
                krsMenunggu: k.krsMenunggu,
                pertemuan: k.pertemuan,
                nilaiStatus: k.nilaiStatus,
                peserta: [
                  for (final p in _pesertaApi[k.id] ?? const <ApiPeserta>[])
                    _PesertaVm(npm: p.npm, nama: p.nama, prodi: p.prodi),
                ],
                jadwal: [
                  for (final j in api.jadwal)
                    if (j.kelasId == k.id)
                      _JadwalVm(
                        teks:
                            '${hariLabel(j.hari)} · ${j.jamMulai}–'
                            '${j.jamSelesai} · '
                            '${j.ruang ?? 'Ruangan belum ditentukan'}',
                      ),
                ],
              ),
          ]
        : [
            for (final k in seed.kelas)
              _KelasVm(
                kode: k.kode,
                namaMk: k.namaMk,
                sks: k.sks,
                utama: k.utama,
                kapasitas: k.kapasitas,
                terdaftar: k.terdaftar,
                pesertaAktif: k.pesertaAktif,
                krsDraft: k.krsDraft,
                krsMenunggu: k.krsMenunggu,
                pertemuan: k.pertemuan,
                nilaiStatus: k.nilai?.status ?? 'KOSONG',
                peserta: [
                  for (final p in pesertaAktifKelas(k.kelas.id))
                    _PesertaVm(npm: p.npm, nama: p.nama, prodi: p.prodi),
                ],
                jadwal: [
                  for (final s in k.jadwal)
                    _JadwalVm(
                      teks:
                          '${_hari(s.hari)} · ${_jam(s.mulai)}–'
                          '${_jam(s.selesai)} · ${_ruang(s.ruangId)}',
                    ),
                ],
              ),
          ];

    return AdminPageBody(
      eyebrow: 'Kelas',
      title: 'Kelas Saya',
      subtitle: '$periode · hanya kelas yang diampu NIDN ${widget.nidn}.',
      action: StatusBadge(
        label: '${kelas.length} kelas',
        tone: BadgeTone.neutral,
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
        if (kelas.isEmpty)
          const AdminEmpty(
            icon: Icons.class_outlined,
            title: 'Belum ada kelas diampu',
            subtitle:
                'Pembukaan kelas dan plotting dosen adalah wewenang admin. '
                'Hubungi admin akademik bila plotting belum masuk.',
          )
        else
          for (final k in kelas) _KelasCard(kelas: k),
      ],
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

class _PesertaVm {
  const _PesertaVm({
    required this.npm,
    required this.nama,
    required this.prodi,
  });
  final String npm;
  final String nama;
  final String prodi;
}

class _JadwalVm {
  const _JadwalVm({required this.teks});
  final String teks;
}

class _KelasVm {
  const _KelasVm({
    required this.kode,
    required this.namaMk,
    required this.sks,
    required this.utama,
    required this.kapasitas,
    required this.terdaftar,
    required this.pesertaAktif,
    required this.krsDraft,
    required this.krsMenunggu,
    required this.pertemuan,
    required this.nilaiStatus,
    required this.peserta,
    required this.jadwal,
  });
  final String kode;
  final String namaMk;
  final int sks;
  final bool utama;
  final int kapasitas;
  final int terdaftar;
  final int pesertaAktif;
  final int krsDraft;
  final int krsMenunggu;
  final int pertemuan;
  final String nilaiStatus;
  final List<_PesertaVm> peserta;
  final List<_JadwalVm> jadwal;
}

class _KelasCard extends StatelessWidget {
  final _KelasVm kelas;

  const _KelasCard({required this.kelas});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final finalNilai = kelas.nilaiStatus == 'FINAL';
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
                    label: kelas.utama ? 'Pengampu utama' : 'Co-dosen',
                    tone: kelas.utama ? BadgeTone.info : BadgeTone.neutral,
                  ),
                  StatusBadge(
                    label: '${kelas.sks} SKS',
                    tone: BadgeTone.neutral,
                  ),
                  StatusBadge(
                    label: 'Nilai ${kelas.nilaiStatus}',
                    tone: finalNilai ? BadgeTone.success : BadgeTone.pending,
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
                'Peserta KRS AKTIF (${kelas.peserta.length})',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              if (kelas.peserta.isEmpty)
                Text(
                  'Belum ada peserta berstatus KRS AKTIF. '
                  'KRS draft/menunggu belum menjadi peserta sah.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                )
              else
                for (final p in kelas.peserta)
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
                            s.teks,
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
