import 'package:dart_frog/dart_frog.dart';

import 'package:sia_backend_core/sia_backend_core.dart';
import 'package:sia_web_server/http_helpers.dart';

Future<Response> onRequest(RequestContext context, String id) async {
  final actor = await requireUser(context);
  if (context.request.method != HttpMethod.put) {
    return Response.json(
      statusCode: 405,
      body: {'error': 'Method not allowed'},
    );
  }
  final body = await jsonBody(context);
  final rawItems = body['items'];
  if (rawItems is! List) {
    throw const ValidationException('items harus berupa array.');
  }
  final items = <RekapInputItem>[];
  for (final raw in rawItems) {
    if (raw is! Map) {
      throw const ValidationException('Item rekap harus berupa objek.');
    }
    final map = raw.map((k, v) => MapEntry(k.toString(), v));
    final krsId = map['krs_id']?.toString().trim() ?? '';
    final status = map['status']?.toString().trim() ?? '';
    if (krsId.isEmpty || status.isEmpty) {
      throw const ValidationException('krs_id dan status wajib diisi.');
    }
    items.add(
      RekapInputItem(
        krsId: krsId,
        status: status,
        keterangan: map['keterangan']?.toString(),
      ),
    );
  }
  final data = await services(context).dosen.simpanRekap(actor, id, items);
  return ok(data.toJson());
}
