import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/insights.dart';
import '../../../data/models/search_result.dart';
import '../../../data/repositories/playback_repository.dart';
import '../../player/audio_engine.dart';

/// Cria o motor de áudio da retrospectiva (separado do player: a fila da
/// pessoa não muda). Os testes trocam por um falso.
final recapAudioFactoryProvider = Provider<AudioEngine Function()>(
  (ref) => JustAudioEngine.new,
);

/// A música de cada tela, como no Wrapped: a do ano na tela da música, uma
/// do artista na tela do artista, a primeira do ano em "Tudo começou com"…
/// Nula: a tela fica em silêncio (o quiz, para não entregar a resposta).
SearchResult? trackForSlide(String slideId, Recap r) {
  final tops = [for (final t in r.summary.topTracks) t.track];
  if (tops.isEmpty) return null;
  SearchResult at(int i) => tops[i.clamp(0, tops.length - 1)];
  SearchResult byArtist(String? name, [int fallback = 0]) {
    if (name == null) return at(fallback);
    final key = name.toLowerCase();
    return tops.firstWhere(
      (t) => t.artist.toLowerCase().contains(key),
      orElse: () => at(fallback),
    );
  }

  final s = r.summary;
  return switch (slideId) {
    'intro' => at(4),
    'primeira' => s.first?.track ?? at(4),
    'tempo' => at(1),
    'generos' => at(2),
    'artista' || 'artistas' => byArtist(
      s.topArtists.isEmpty ? null : s.topArtists.first.name,
    ),
    'corrida' => byArtist(
      r.race.isEmpty ? null : r.race.last.ranking.first.name,
      3,
    ),
    'quiz' => null,
    'musica' || 'musicas' => at(0),
    'album' => tops.firstWhere(
      (t) => s.topAlbums.isNotEmpty && t.album == s.topAlbums.first.title,
      orElse: () => at(0),
    ),
    'ouvinte' => at(5),
    'descobertas' => byArtist(
      s.discoveries.isEmpty ? null : s.discoveries.first.name,
      6,
    ),
    'decadas' => () {
      final dated = [
        for (final t in s.topTracks)
          if (t.releaseYear != null) t,
      ]..sort((a, b) => a.releaseYear!.compareTo(b.releaseYear!));
      return dated.isEmpty ? at(7) : dated.first.track;
    }(),
    'fas' => byArtist(r.fans.isEmpty ? null : r.fans.first.artist, 3),
    'gemeo' => byArtist(
      r.twin == null || r.twin!.shared.isEmpty ? null : r.twin!.shared.first,
      2,
    ),
    'tempo-maquina' => () {
      final old = r.timeMachine.where((y) => y.year < r.year).toList();
      return old.isEmpty ? at(8) : (old.first.topTrack?.track ?? at(8));
    }(),
    'recibo' => at(6),
    'resumo' => at(0),
    _ => null,
  };
}

/// Toca trechos das músicas enquanto as telas passam.
///
/// Cada faixa é preparada no servidor antes de a tela chegar ([prefetch]);
/// o trecho começa no meio da música (onde costuma estar o refrão), entra
/// com fade e sai com fade na troca. A mesma música em telas seguidas
/// continua tocando, sem recomeçar.
class RecapSoundtrack {
  RecapSoundtrack(this._repository, AudioEngine Function() create)
    : _engine = create();

  final PlaybackRepository _repository;
  final AudioEngine _engine;

  final _prepared = <String, Future<String?>>{};
  int _generation = 0;
  String? _current;
  bool _muted = false;
  bool _paused = false;
  double _volume = 0;
  Timer? _fade;
  Completer<void>? _fadeDone;
  bool _disposed = false;

  bool get muted => _muted;

  /// Prepara (no servidor) as músicas das próximas telas.
  void prefetch(Iterable<SearchResult?> tracks) {
    for (final t in tracks) {
      if (t != null) unawaited(_prepare(t));
    }
  }

  Future<String?> _prepare(SearchResult track) =>
      _prepared.putIfAbsent(track.id, () async {
        try {
          final prepared = await _repository.prepare(track, prefetch: true);
          var readiness = prepared.readiness;
          final until = DateTime.now().add(const Duration(seconds: 25));
          while (readiness != TrackReadiness.pronta) {
            if (_disposed ||
                readiness == TrackReadiness.erro ||
                DateTime.now().isAfter(until)) {
              return null;
            }
            await Future<void>.delayed(const Duration(milliseconds: 800));
            readiness = await _repository.status(prepared.trackId);
          }
          return prepared.trackId;
        } on Object catch (e) {
          debugPrint('Trilha da retrospectiva: $e');
          return null;
        }
      });

  /// A tela mudou: toca [track] (ou silêncio).
  Future<void> play(SearchResult? track) async {
    if (_disposed) return;
    if (track == null) {
      _current = null;
      ++_generation;
      await _fadeTo(0, 400);
      if (_current == null) await _engine.pause();
      return;
    }
    if (track.id == _current) return;
    final generation = ++_generation;
    _current = track.id;
    await _fadeTo(0, 350);
    final id = await _prepare(track);
    if (id == null || generation != _generation || _disposed) return;
    try {
      final url = await _repository.streamUrl(id, quality: 'normal');
      if (generation != _generation || _disposed) return;
      await _engine.setUrl(url);
      final d = track.durationSeconds;
      final start = d > 90 ? (d * 0.35).round().clamp(30, d - 60) : 0;
      if (start > 0) await _engine.seek(Duration(seconds: start));
      if (generation != _generation || _disposed) return;
      _setVolume(0);
      if (!_paused) _engine.play();
      unawaited(_fadeTo(_muted ? 0 : 1, 1400));
    } on Object catch (e) {
      debugPrint('Trilha da retrospectiva: $e');
    }
  }

  Future<void> pause() async {
    _paused = true;
    await _fadeTo(0, 250);
    if (_paused) await _engine.pause();
  }

  void resume() {
    if (!_paused || _disposed) return;
    _paused = false;
    if (_current == null) return;
    _engine.play();
    unawaited(_fadeTo(_muted ? 0 : 1, 500));
  }

  void toggleMute() {
    _muted = !_muted;
    unawaited(_fadeTo(_muted ? 0 : 1, 300));
  }

  void _setVolume(double v) {
    _volume = v;
    unawaited(_engine.setVolume(v));
  }

  Future<void> _fadeTo(double target, int ms) {
    // Um fade novo cancela o anterior; quem esperava por ele segue.
    _fade?.cancel();
    final pending = _fadeDone;
    if (pending != null && !pending.isCompleted) pending.complete();
    _fadeDone = null;
    if (ms <= 0 || _volume == target) {
      _setVolume(target);
      return Future.value();
    }
    final done = _fadeDone = Completer<void>();
    final start = _volume;
    const step = 30;
    final steps = (ms / step).ceil();
    var i = 0;
    _fade = Timer.periodic(const Duration(milliseconds: step), (t) {
      i++;
      _setVolume(start + (target - start) * (i / steps).clamp(0.0, 1.0));
      if (i >= steps) {
        t.cancel();
        if (!done.isCompleted) done.complete();
      }
    });
    return done.future;
  }

  Future<void> dispose() async {
    _disposed = true;
    ++_generation;
    _fade?.cancel();
    final pending = _fadeDone;
    if (pending != null && !pending.isCompleted) pending.complete();
    try {
      await _engine.stop();
      await _engine.dispose();
    } on Object catch (e) {
      debugPrint('Trilha da retrospectiva: $e');
    }
  }
}
