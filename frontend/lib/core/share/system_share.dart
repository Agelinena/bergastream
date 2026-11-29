/// Central de compartilhamento do sistema, onde ela existe.
///
/// - Android: a folha de compartilhar do sistema.
/// - Windows: a central de compartilhamento do Windows (canal nativo no
///   runner, `windows/runner/flutter_window.cpp`).
/// - Navegador: a do navegador (Web Share; Chrome e Edge no Windows, Safari,
///   celulares).
/// - Linux: não há central padrão.
///
/// Devolve se abriu; se não, quem chama copia o texto.
library;

export 'system_share_io.dart'
    if (dart.library.js_interop) 'system_share_web.dart';
