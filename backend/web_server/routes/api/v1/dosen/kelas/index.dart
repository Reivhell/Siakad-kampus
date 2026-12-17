import 'package:dart_frog/dart_frog.dart';

import 'package:sia_web_server/http_helpers.dart';

Future<Response> onRequest(RequestContext context) async {
  final actor = await requireUser(context);
  if (context.request.method != HttpMethod.get) {
    return Response.json(
      statusCode: 405,
      body: {'error': 'Method not allowed'},
    );
  }
  final data = await services(context).dosen
      .kelas(actor, periode: context.request.uri.queryParameters['periode']);
  return ok({
    'periode': data.periode.toJson(),
    'items': data.items.map((k) => k.toJson()).toList(),
  });
}
