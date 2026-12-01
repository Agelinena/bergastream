import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_dio.dart';
import '../../core/network/api_error.dart';
import '../../features/player/shuffle_seed.dart';
import '../models/search_result.dart';

/// Uma seed guardada no servidor (/api/shuffle-seeds).
class ServerSeed {
  const ServerSeed({
    required this.seed,
    required this.origin,
    required this.startedAt,
    required this.lastUsedAt,
    required this.favorite,
    required this.plays,
  });

  factory ServerSeed.fromJson(Map<String, dynamic> json) => ServerSeed(
    seed: json['seed'] as String,
    origin: ShuffleOrigin.fromJson(json),
    startedAt: DateTime.parse(json['started_at'] as String),
    lastUsedAt: DateTime.parse(json['last_used_at'] as String),
    favorite: json['favorite'] as bool? ?? false,
    plays: (json['plays'] as num?)?.toInt() ?? 0,
  );

  final String seed;
  final ShuffleOrigin origin;
  final DateTime startedAt;
  final DateTime lastUsedAt;
  final bool favorite;
  final int plays;
}

abstract interface class ShuffleSeedRepository {
  /// Lança [ApiException] em todos.
  Future<List<ServerSeed>> list();

  /// Aleatório começou (ou "tocar de novo"): cria ou marca o uso.
  Future<void> started(String seed, ShuffleOrigin origin);

  Future<void> setFavorite(String seed, bool favorite);

  Future<void> remove(String seed);

  /// O que tocou na seed, na ordem.
  Future<List<SearchResult>> plays(String seed);
}

class HttpShuffleSeedRepository implements ShuffleSeedRepository {
  HttpShuffleSeedRepository(this._dio);

  final Dio _dio;

  Future<T> _call<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  @override
  Future<List<ServerSeed>> list() => _call(() async {
    final r = await _dio.get<List<dynamic>>('/api/shuffle-seeds');
    return [
      for (final s in r.data!) ServerSeed.fromJson(s as Map<String, dynamic>),
    ];
  });

  @override
  Future<void> started(String seed, ShuffleOrigin origin) => _call(
    () => _dio.put<void>('/api/shuffle-seeds/$seed', data: origin.toJson()),
  );

  @override
  Future<void> setFavorite(String seed, bool favorite) => _call(
    () => _dio.patch<void>(
      '/api/shuffle-seeds/$seed',
      data: {'favorite': favorite},
    ),
  );

  @override
  Future<void> remove(String seed) =>
      _call(() => _dio.delete<void>('/api/shuffle-seeds/$seed'));

  @override
  Future<List<SearchResult>> plays(String seed) => _call(() async {
    final r = await _dio.get<List<dynamic>>('/api/shuffle-seeds/$seed/plays');
    return [
      for (final p in r.data!) SearchResult.fromJson(p as Map<String, dynamic>),
    ];
  });
}

/// Em memória (testes).
class FakeShuffleSeedRepository implements ShuffleSeedRepository {
  FakeShuffleSeedRepository({this.failing = false});

  bool failing;
  final seeds = <String, ServerSeed>{};
  final playsOf = <String, List<SearchResult>>{};

  void _check() {
    if (failing) throw const ApiException(ApiErrorKind.semConexao);
  }

  @override
  Future<List<ServerSeed>> list() async {
    _check();
    return seeds.values.toList();
  }

  @override
  Future<void> started(String seed, ShuffleOrigin origin) async {
    _check();
    final now = DateTime.now();
    final old = seeds[seed];
    seeds[seed] = ServerSeed(
      seed: seed,
      origin: origin,
      startedAt: old?.startedAt ?? now,
      lastUsedAt: now,
      favorite: old?.favorite ?? false,
      plays: old?.plays ?? 0,
    );
  }

  @override
  Future<void> setFavorite(String seed, bool favorite) async {
    _check();
    final s = seeds[seed];
    if (s == null) return;
    seeds[seed] = ServerSeed(
      seed: s.seed,
      origin: s.origin,
      startedAt: s.startedAt,
      lastUsedAt: s.lastUsedAt,
      favorite: favorite,
      plays: s.plays,
    );
  }

  @override
  Future<void> remove(String seed) async {
    _check();
    seeds.remove(seed);
  }

  @override
  Future<List<SearchResult>> plays(String seed) async {
    _check();
    return playsOf[seed] ?? const [];
  }
}

final shuffleSeedRepositoryProvider = Provider<ShuffleSeedRepository>(
  (ref) => HttpShuffleSeedRepository(ref.watch(apiDioProvider)),
);
