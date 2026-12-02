/// Entrega imagens geradas pelo app (retrospectiva): compartilha ou salva.
///
/// - Android: folha de compartilhar, com as imagens anexadas.
/// - Windows/Linux: salva em Imagens/Bergastream (ou Downloads).
/// - Navegador: baixa os arquivos.
///
/// Devolve uma mensagem curta para mostrar (ou nulo se nada a dizer).
library;

export 'image_delivery_io.dart'
    if (dart.library.js_interop) 'image_delivery_web.dart';
