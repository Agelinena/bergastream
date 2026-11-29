import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/app_platform.dart';
import 'lyrics_marker.dart';
import 'player_controller.dart';

/// Windows/Linux: a barra de espaço toca/pausa em qualquer tela, como nos
/// players de desktop. Não age enquanto se digita (busca, nome de playlist)
/// e consome a tecla, para ela não "clicar" também o botão em foco.
class SpaceToPlay extends ConsumerStatefulWidget {
  const SpaceToPlay({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<SpaceToPlay> createState() => _SpaceToPlayState();
}

class _SpaceToPlayState extends ConsumerState<SpaceToPlay> {
  bool _registered = false;

  @override
  void initState() {
    super.initState();
    if (ref.read(appPlatformProvider).isDesktop) {
      HardwareKeyboard.instance.addHandler(_onKey);
      _registered = true;
    }
  }

  @override
  void dispose() {
    if (_registered) HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.space) return false;
    final focused = FocusManager.instance.primaryFocus?.context;
    // Digitando, ou numa tela que usa o espaço (marcar a letra).
    if (isTyping(focused) || usesSpace(focused)) return false;
    if (HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isAltPressed ||
        HardwareKeyboard.instance.isMetaPressed) {
      return false;
    }
    // Consome as três (descer, repetir, subir); só a descida age.
    if (event is KeyDownEvent) {
      unawaited(ref.read(playerProvider.notifier).togglePlay());
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// O foco está num campo de texto (o espaço é para digitar).
bool isTyping(BuildContext? focused) {
  if (focused == null) return false;
  if (focused.widget is EditableText) return true;
  return focused.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// O foco está numa tela com atalho próprio no espaço.
bool usesSpace(BuildContext? focused) =>
    focused?.findAncestorWidgetOfExactType<LyricsMarker>() != null;
