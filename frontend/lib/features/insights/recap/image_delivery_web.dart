import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<String?> deliverImages(
  List<({String name, Uint8List bytes})> files, {
  String? text,
}) async {
  for (final f in files) {
    final blob = web.Blob(
      [f.bytes.toJS].toJS,
      web.BlobPropertyBag(type: 'image/png'),
    );
    final url = web.URL.createObjectURL(blob);
    (web.document.createElement('a') as web.HTMLAnchorElement)
      ..href = url
      ..download = f.name
      ..click();
    web.URL.revokeObjectURL(url);
  }
  return files.length == 1
      ? 'Imagem baixada'
      : '${files.length} imagens baixadas';
}

/// No navegador, salvar é baixar.
Future<String?> saveImages(List<({String name, Uint8List bytes})> files) =>
    deliverImages(files);
