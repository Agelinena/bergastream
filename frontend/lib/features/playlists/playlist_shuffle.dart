import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/app_platform.dart';
import '../../core/storage/key_value_store.dart';

/// Aleatório ligado ou não em cada playlist, guardado no aparelho. Vale
/// para o botão "Aleatório" da playlist e para o do player enquanto ela toca.
final playlistShuffleProvider =
    NotifierProvider.family<PlaylistShuffle, bool, String>(PlaylistShuffle.new);

class PlaylistShuffle extends Notifier<bool> {
  PlaylistShuffle(this.playlistId);

  final String playlistId;

  String get _key =>
      '${ref.read(appPlatformProvider).simulated ? 'sim_android.' : ''}'
      'playlist.shuffle.$playlistId';

  KeyValueStore get _store => ref.read(keyValueStoreProvider);

  /// Termina quando o valor salvo foi lido. Quem decide na hora (o carro,
  /// que costuma abrir o app do zero) espera por ele: antes disso o valor
  /// é `false`.
  late Future<void> ready;

  @override
  bool build() {
    _changed = false;
    ready = _load();
    return false;
  }

  /// Mudado antes de a leitura terminar: o valor novo vale.
  bool _changed = false;

  Future<void> _load() async {
    final saved = await _store.read(_key);
    if (saved != null && ref.mounted && !_changed) state = saved == 'true';
  }

  /// O valor salvo, esperando a leitura.
  Future<bool> load() async {
    await ready;
    return state;
  }

  Future<void> set(bool value) async {
    _changed = true;
    state = value;
    await _store.write(_key, '$value');
  }
}
