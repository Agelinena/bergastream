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
  } on Object {
    // Fechou a central sem escolher: conta como aberta (não copia por cima).
  }
  return true;
}
