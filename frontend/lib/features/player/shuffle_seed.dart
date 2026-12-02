import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Modo seed do aleatório.
///
/// Ligar o aleatório sorteia uma seed de 64 bits (16 caracteres hex). A
/// ordem vem do SHA-256 de "seed:música" de cada faixa: a mesma seed dá a
/// mesma ordem em qualquer aparelho (Android, web, desktop), e uma música
/// adicionada depois entra em algum ponto sem mudar a ordem das outras.
abstract final class ShuffleSeed {
  /// Seed nova, do gerador seguro do sistema (o mais aleatória possível).
  static String random([Random? random]) {
    final r = random ?? Random.secure();
    final bytes = List<int>.generate(8, (_) => r.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static final _valid = RegExp(r'^[0-9a-f]{16}$');

  static bool isValid(String seed) => _valid.hasMatch(seed);

  /// Código para mostrar: `7F3A-9C21-04BE-D518`.
  static String display(String seed) {
    final s = seed.toUpperCase();
    return [
      for (var i = 0; i < s.length; i += 4)
        s.substring(i, min(i + 4, s.length)),
    ].join('-');
  }

  /// [items] na ordem da [seed]. [keyOf] identifica a música (o id); a mesma
  /// música repetida na lista ganha a ocorrência na chave, para cada cópia
  /// ter o seu lugar.
  static List<T> order<T>(
    Iterable<T> items,
    String seed,
    String Function(T) keyOf,
  ) {
    final seen = <String, int>{};
    final keyed = <(List<int>, int, T)>[];
    var index = 0;
    for (final item in items) {
      final key = keyOf(item);
      final n = seen.update(key, (v) => v + 1, ifAbsent: () => 0);
      final hash = sha256.convert(utf8.encode('$seed:$key#$n')).bytes;
      keyed.add((hash, index++, item));
    }
    keyed.sort((a, b) {
      for (var i = 0; i < 8; i++) {
        final c = a.$1[i].compareTo(b.$1[i]);
        if (c != 0) return c;
      }
      return a.$2.compareTo(b.$2);
    });
    return [for (final k in keyed) k.$3];
  }
}

/// De onde o aleatório embaralhou: uma playlist ou um álbum. A seed fica
/// presa a ela ("tocar de novo" refaz a mesma ordem ali).
class ShuffleOrigin {
  const ShuffleOrigin({
    required this.kind,
    required this.id,
    required this.name,
  });

  const ShuffleOrigin.playlist(String id, String name)
    : this(kind: playlistKind, id: id, name: name);

  /// [provider] e [albumId] do álbum (id no servidor: `provider:albumId`).
  ShuffleOrigin.album(String provider, String albumId, String name)
    : this(kind: albumKind, id: '$provider:$albumId', name: name);

  factory ShuffleOrigin.fromJson(Map<String, dynamic> json) => ShuffleOrigin(
    kind: json['origin_kind'] as String,
    id: json['origin_id'] as String,
    name: json['origin_name'] as String? ?? '',
  );

  static const playlistKind = 'playlist';
  static const albumKind = 'album';

  final String kind;
  final String id;
  final String name;

  bool get isPlaylist => kind == playlistKind;

  Map<String, dynamic> toJson() => {
    'origin_kind': kind,
    'origin_id': id,
    'origin_name': name,
  };

  @override
  bool operator ==(Object other) =>
      other is ShuffleOrigin && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);
}

/// Uma reprodução tocada no aleatório: a seed e de onde ela embaralhou.
class PlayShuffle {
  const PlayShuffle(this.seed, this.origin);

  factory PlayShuffle.fromJson(Map<String, dynamic> json) =>
      PlayShuffle(json['seed'] as String, ShuffleOrigin.fromJson(json));

  final String seed;
  final ShuffleOrigin origin;

  Map<String, dynamic> toJson() => {'seed': seed, ...origin.toJson()};
}

/// Tempo de uma reprodução, para as estatísticas.
///
/// - Ao contar (30 s ou a metade): [clientId] novo e o tempo até ali.
/// - Ao sair da música: o mesmo [clientId] com o tempo final ([update]); o
///   servidor só atualiza os segundos.
/// - Pulada antes de contar: [skipped] (fica fora do histórico).
class PlayTiming {
  const PlayTiming({
    required this.clientId,
    required this.listenedSeconds,
    this.update = false,
    this.skipped = false,
  });

  final String clientId;
  final int listenedSeconds;
  final bool update;
  final bool skipped;
}
