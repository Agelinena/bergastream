import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

/// Canal do runner do Windows.
const _windows = MethodChannel('bergastream/share');

Future<bool> systemShare(String text) async {
  switch (defaultTargetPlatform) {
    case TargetPlatform.android || TargetPlatform.iOS:
      await SharePlus.instance.share(ShareParams(text: text));
      return true;
    case TargetPlatform.windows:
      try {
        return await _windows.invokeMethod<bool>('share', text) ?? false;
      } on Object catch (e) {
        debugPrint('Central de compartilhamento do Windows: $e');
        return false;
      }
    default:
      // Linux e macOS: o share_plus só abriria um e-mail (mailto).
      return false;
  }
}
