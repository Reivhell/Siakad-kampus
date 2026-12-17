import 'package:dart_frog/dart_frog.dart';

import 'package:sia_web_server/http_helpers.dart';

Future<Response> onRequest(RequestContext context) async {
  final actor = await requireUser(context);
  final dosen = services(context).dosen;
  if (context.request.method != HttpMethod.get) {
    return Response.json(
      statusCode: 405,
      body: {'error': 'Method not allowed'},
    );
  }
  final items = await dosen.waliAsuhan(actor);
  final antrean = await dosen.waliAntrean(actor);
  return ok({
    'items': items.map((e) => e.toJson()).toList(),
    'antrean': antrean.items.length,
  });
}
