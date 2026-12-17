import 'dart:io';
import 'dart:typed_data';

Future<String> savePdfBytes(Uint8List bytes, String filename) async {
  final dir = Directory(
    '${Directory.systemTemp.path}${Platform.pathSeparator}siakad_dosen',
  );
  await dir.create(recursive: true);
  final file = File('${dir.path}${Platform.pathSeparator}$filename');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
