import 'package:dart_frog/dart_frog.dart';

import 'package:sia_backend_core/sia_backend_core.dart';
import 'package:sia_web_server/http_helpers.dart';

double? _score(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  final text = value.toString().trim();
  return text.isEmpty ? null : double.tryParse(text);
}

Future<Response> onRequest(RequestContext context) async {
  final actor = await requireUser(context);
  final dosen = services(context).dosen;
  switch (context.request.method) {
    case HttpMethod.get:
      final kelasId = context.request.uri.queryParameters['kelas_id'] ?? '';
      final data = await dosen.nilaiKelas(actor, kelasId);
      return ok(data.toJson());
    case HttpMethod.put:
      final body = await jsonBody(context);
      final kelasId = body['kelas_id']?.toString().trim() ?? '';
      if (kelasId.isEmpty) {
        throw const ValidationException('kelas_id wajib diisi.');
      }
      final rawItems = body['items'];
      if (rawItems is! List) {
        throw const ValidationException('items harus berupa array.');
      }
      final items = <NilaiKomponenInput>[];
      for (final raw in rawItems) {
        if (raw is! Map) {
          throw const ValidationException('Item nilai harus berupa objek.');
        }
        final map = raw.map((k, v) => MapEntry(k.toString(), v));
        final krsId = map['krs_id']?.toString().trim() ?? '';
        if (krsId.isEmpty) {
          throw const ValidationException('krs_id wajib diisi.');
        }
        final tugas = _score(map['nilai_tugas']);
        final uts = _score(map['nilai_uts']);
        final uas = _score(map['nilai_uas']);
        if ((map['nilai_tugas'] != null &&
                map['nilai_tugas'].toString().trim().isNotEmpty &&
                tugas == null) ||
            (map['nilai_uts'] != null &&
                map['nilai_uts'].toString().trim().isNotEmpty &&
                uts == null) ||
            (map['nilai_uas'] != null &&
                map['nilai_uas'].toString().trim().isNotEmpty &&
                uas == null)) {
          throw const ValidationException('Komponen nilai harus angka.');
        }
        items.add(
          NilaiKomponenInput(
            krsId: krsId,
            nilaiTugas: tugas,
            nilaiUts: uts,
            nilaiUas: uas,
          ),
        );
      }
      final data = await dosen.simpanNilai(
        actor,
        SimpanNilaiInput(kelasId: kelasId, items: items),
      );
      return ok(data.toJson());
    default:
      return Response.json(
        statusCode: 405,
        body: {'error': 'Method not allowed'},
      );
  }
}
