import 'dart:js_interop';

import 'package:web/web.dart' as web;

Future<bool> systemShare(String text) async {
  final data = web.ShareData(text: text);
  try {
    if (!web.window.navigator.canShare(data)) return false;
  } on Object {
    return false; // Navegador sem Web Share.
  }
  try {
    await web.window.navigator.share(data).toDart;
    return true;
  } on Object catch (e) {
    // Fechou a central sem escolher: ela abriu (não copia por cima). Outro
    // erro (ex.: NotAllowedError, quando o navegador recusa) cai em copiar.
    return isAbort(e);
  }
}

/// A promessa do `navigator.share` foi rejeitada com AbortError.
bool isAbort(Object error) {
  if (error case final JSObject js when js.isA<web.DOMException>()) {
    return (js as web.DOMException).name == 'AbortError';
  }
  return error.toString().contains('AbortError');
}
