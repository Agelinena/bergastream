import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_error.dart';
import '../../core/platform/app_platform.dart';
import '../../core/storage/key_value_store.dart';
import '../../data/models/search_result.dart';
import '../../data/repositories/shuffle_seed_repository.dart';
import '../auth/session.dart';
import '../player/shuffle_seed.dart';

/// Uma seed do histórico ("Aleatórios recentes").
class SeedEntry {
  const SeedEntry({
    required this.seed,
    required this.origin,
    required this.startedAt,
    required this.lastUsedAt,
    this.favorite = false,
    this.plays = 0,
    this.tracks = const [],
  });

  factory SeedEntry.fromJson(Map<String, dynamic> json) => SeedEntry(
    seed: json['seed'] as String,
    origin: ShuffleOrigin.fromJson(json),
    startedAt: DateTime.parse(json['started_at'] as String),
    lastUsedAt: DateTime.parse(json['last_used_at'] as String),
    favorite: json['favorite'] as bool? ?? false,
    plays: (json['plays'] as num?)?.toInt() ?? 0,
    tracks: [
      for (final t in json['tracks'] as List? ?? const [])
        SearchResult.fromJson(t as Map<String, dynamic>),
    ],
  );

  final String seed;
  final ShuffleOrigin origin;
  final DateTime startedAt;
  final DateTime lastUsedAt;
  final bool favorite;

  /// Quantas músicas tocaram nela (contadas como no histórico: 30 s ou a
  /// metade).
  final int plays;

  /// O que tocou, guardado no aparelho (sem conta, ou sem conexão). Com
  /// conta, a lista completa vem do servidor.
  final List<SearchResult> tracks;

  SeedEntry copyWith({
    ShuffleOrigin? origin,
    DateTime? lastUsedAt,
    bool? favorite,
    int? plays,
    List<SearchResult>? tracks,
  }) => SeedEntry(
    seed: seed,
    origin: origin ?? this.origin,
    startedAt: startedAt,
    lastUsedAt: lastUsedAt ?? this.lastUsedAt,
    favorite: favorite ?? this.favorite,
    plays: plays ?? this.plays,
    tracks: tracks ?? this.tracks,
  );

  Map<String, dynamic> toJson() => {
    'seed': seed,
    ...origin.toJson(),
    'started_at': startedAt.toUtc().toIso8601String(),
    'last_used_at': lastUsedAt.toUtc().toIso8601String(),
    'favorite': favorite,
    'plays': plays,
    'tracks': [for (final t in tracks) t.toJson()],
  };
}

/// Histórico das seeds do aleatório, por usuário.
///
/// Guardado no aparelho (funciona sem conta e sem conexão) e, com conta, no
/// servidor: ao listar, o servidor manda. Some 30 dias depois do último
/// uso, menos as favoritas.
final shuffleHistoryProvider =
    NotifierProvider<ShuffleHistory, List<SeedEntry>>(ShuffleHistory.new);

class ShuffleHistory extends Notifier<List<SeedEntry>> {
  static const retention = Duration(days: 30);

  /// No aparelho, por seed (o servidor guarda todas).
  static const maxLocalTracks = 300;
  static const maxEntries = 200;

  late Future<void> ready;

  String get _key {
    final platform = ref.read(appPlatformProvider);
    final session = ref.read(sessionProvider);
    // Uma lista por conta (e uma para o modo sem conta). Não depende de o
    // servidor estar no ar: offline, a lista é a mesma.
    final who = session.isLoggedIn
        ? '${Uri.tryParse(session.server ?? '')?.host ?? ''}.${session.username}'
        : 'local';
    return '${platform.simulated ? 'sim_android.' : ''}shuffle.seeds.$who';
  }

  KeyValueStore get _store => ref.read(keyValueStoreProvider);

  bool get _online => ref.read(sessionProvider).canUseServer;

  ShuffleSeedRepository get _repo => ref.read(shuffleSeedRepositoryProvider);

  @override
  List<SeedEntry> build() {
    // Trocou de conta (ou entrou/saiu): outra lista.
    ref.watch(
      sessionProvider.select((s) => (s.isLoggedIn, s.server, s.username)),
    );
    ready = _load();
    return const [];
  }

  Future<void> _load() async {
    try {
      final raw = await _store.read(_key);
      if (raw == null || !ref.mounted) return;
      state = _prune([
        for (final e in jsonDecode(raw) as List)
          SeedEntry.fromJson(e as Map<String, dynamic>),
      ]);
    } on Object catch (e) {
      debugPrint('Histórico de seeds ilegível: $e');
    }
  }

  static List<SeedEntry> _prune(List<SeedEntry> entries) {
    final limit = DateTime.now().subtract(retention);
    final kept = [
      for (final e in entries)
        if (e.favorite || e.lastUsedAt.isAfter(limit)) e,
    ]..sort(_order);
    return kept.length > maxEntries ? kept.sublist(0, maxEntries) : kept;
  }

  /// Favoritas primeiro, depois a mais recente.
  static int _order(SeedEntry a, SeedEntry b) {
    if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
    return b.lastUsedAt.compareTo(a.lastUsedAt);
  }

  Future<void> _set(List<SeedEntry> entries) async {
    state = _prune(entries);
    await _store.write(_key, jsonEncode([for (final e in state) e.toJson()]));
  }

  SeedEntry? find(String seed) {
    for (final e in state) {
      if (e.seed == seed) return e;
    }
    return null;
  }

  /// O aleatório começou numa playlist ou num álbum (ou "tocar de novo").
  Future<void> started(String seed, ShuffleOrigin origin) async {
    await ready;
    final now = DateTime.now();
    final old = find(seed);
    await _set([
      for (final e in state)
        if (e.seed != seed) e,
      old?.copyWith(origin: origin, lastUsedAt: now) ??
          SeedEntry(
            seed: seed,
            origin: origin,
            startedAt: now,
            lastUsedAt: now,
          ),
    ]);
    if (_online) {
      try {
        await _repo.started(seed, origin);
      } on ApiException catch (e) {
        // A seed chega ao servidor com a primeira reprodução contada.
        debugPrint('Seed fica no aparelho: ${e.message}');
      }
    }
  }

  /// Uma música contou como tocada nesta seed (o servidor recebe pelo
  /// histórico de reprodução).
  Future<void> played(
    String seed,
    ShuffleOrigin origin,
    SearchResult track,
  ) async {
    await ready;
    final old = find(seed);
    final now = DateTime.now();
    final entry =
        old ??
        SeedEntry(seed: seed, origin: origin, startedAt: now, lastUsedAt: now);
    final tracks = [...entry.tracks, track];
    await _set([
      for (final e in state)
        if (e.seed != seed) e,
      entry.copyWith(
        lastUsedAt: now,
        plays: entry.plays + 1,
        tracks: tracks.length > maxLocalTracks
            ? tracks.sublist(tracks.length - maxLocalTracks)
            : tracks,
      ),
    ]);
  }

  /// Traz a lista do servidor (com conta). Sem conexão, fica a do aparelho.
  Future<void> refresh() async {
    await ready;
    if (!_online) return;
    final List<ServerSeed> remote;
    try {
      remote = await _repo.list();
    } on ApiException catch (e) {
      debugPrint('Seeds do servidor: ${e.message}');
      return;
    }
    final local = {for (final e in state) e.seed: e};
    final merged = <SeedEntry>[
      for (final r in remote)
        SeedEntry(
          seed: r.seed,
          origin: r.origin,
          startedAt: r.startedAt,
          lastUsedAt: r.lastUsedAt,
          favorite: r.favorite,
          plays: r.plays,
          tracks: local[r.seed]?.tracks ?? const [],
        ),
      // Ainda não chegaram ao servidor (criadas sem conexão).
      for (final e in state)
        if (!remote.any((r) => r.seed == e.seed)) e,
    ];
    await _set(merged);
  }

  Future<void> setFavorite(String seed, bool favorite) async {
    await ready;
    await _set([
      for (final e in state)
        e.seed == seed ? e.copyWith(favorite: favorite) : e,
    ]);
    if (_online) await _repo.setFavorite(seed, favorite);
  }

  Future<void> remove(String seed) async {
    await ready;
    await _set([
      for (final e in state)
        if (e.seed != seed) e,
    ]);
    if (_online) await _repo.remove(seed);
  }

  /// O que tocou na seed: do servidor (com conta), senão do aparelho.
  Future<List<SearchResult>> tracksOf(String seed) async {
    await ready;
    if (_online) {
      try {
        return await _repo.plays(seed);
      } on ApiException catch (e) {
        debugPrint('Músicas da seed: ${e.message}');
      }
    }
    return find(seed)?.tracks ?? const [];
  }
}
