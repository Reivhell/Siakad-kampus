import 'package:dart_frog/dart_frog.dart';

import 'package:sia_web_server/http_helpers.dart';

Future<Response> onRequest(RequestContext context, String id) async {
  final actor = await requireUser(context);
  if (context.request.method != HttpMethod.get) {
    return Response.json(
      statusCode: 405,
      body: {'error': 'Method not allowed'},
    );
  }
  final items = await services(context).dosen.jadwalKelas(actor, id);
  return ok({'kelas_id': id, 'items': items.map((j) => j.toJson()).toList()});
}
