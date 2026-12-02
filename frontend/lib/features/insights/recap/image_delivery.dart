/// Imagens geradas pelo app (retrospectiva).
///
/// [deliverImages] compartilha: no Android, a folha de compartilhar.
/// [saveImages] guarda: no Android, direto na galeria (álbum Bergastream).
/// No Windows/Linux os dois salvam em Imagens/Bergastream (ou Downloads);
/// no navegador, os dois baixam.
///
/// Devolvem uma mensagem curta para mostrar (ou nulo se nada a dizer).
library;

export 'image_delivery_io.dart'
    if (dart.library.js_interop) 'image_delivery_web.dart';
