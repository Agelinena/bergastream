import 'dart:async';

import '../../data/models/search_result.dart';
import '../player/audio_engine.dart';

/// Aparelho na rede que toca no lugar do celular/computador (Chromecast,
/// TV por DLNA). Busca a música direto do servidor pela URL com token curto.
abstract interface class RemoteRenderer implements AudioEngine {
  /// Nome do aparelho ("TV da sala").
  String get name;

  /// "Chromecast", "DLNA".
  String get kind;

  /// Título, artista e capa da próxima música (o aparelho mostra na tela).
  void describe(SearchResult track);

  /// A conexão com o aparelho caiu (desligou, saiu da rede).
  Stream<void> get lostStream;
}

/// O motor que o player usa: o do aparelho ou, ao "Tocar em" um Chromecast ou
/// TV, o remoto. Os streams são sempre os mesmos (o player assina uma vez) e
/// passam a vir do motor ativo.
class OutputEngine implements AudioEngine {
  /// [spare] cria o segundo motor do aparelho, o da troca cruzada
  /// (crossfade): a próxima música carrega nele e as duas tocam juntas por
  /// um instante. Sem ele, não há troca cruzada.
  OutputEngine(AudioEngine local, {AudioEngine Function()? spare})
    : _local = local,
      _makeSpare = spare {
    _bind(local);
  }

  AudioEngine _local;
  final AudioEngine Function()? _makeSpare;
  AudioEngine? _spare;
  RemoteRenderer? _remote;

  /// Motor que ainda toca o fim da música anterior, descendo (crossfade).
  AudioEngine? _tail;
  Timer? _tailFade;

  /// Último volume pedido ao motor ativo (de onde o fim da anterior desce).
  double _volume = 1;

  /// O motor do aparelho em uso.
  AudioEngine get local => _local;

  /// O aparelho remoto em uso (nulo = toca aqui).
  RemoteRenderer? get remote => _remote;

  AudioEngine get _active => _remote ?? _local;

  /// Dá para fazer troca cruzada (tocando aqui, com motor reserva).
  bool get canCrossfade => _remote == null && _makeSpare != null;

  /// Carrega a próxima música no motor reserva, parado.
  Future<void> preload({Uri? url, String? path}) async {
    final make = _makeSpare;
    if (make == null) throw StateError('sem motor reserva');
    final spare = _spare ??= make();
    // Faixa curta: o reserva ainda descia a anterior.
    if (identical(spare, _tail)) _endTail();
    await spare.pause();
    if (path != null) {
      await spare.setFile(path);
    } else {
      await spare.setUrl(url!);
    }
  }

  /// Troca cruzada: o reserva (já carregado por [preload]) começa a tocar
  /// mudo e vira o motor ativo (quem chama sobe o volume); o que tocava
  /// continua sozinho e desce até o silêncio em [fade], depois para.
  void crossfade(Duration fade) {
    final spare = _spare;
    if (spare == null || _remote != null) throw StateError('sem reserva');
    _endTail();
    final old = _local;
    unawaited(spare.setVolume(0));
    // Toca antes de assinar: o "tocando" que o motor repete a quem assina
    // já é verdadeiro (não parece uma pausa do sistema).
    spare.play();
    _local = spare;
    _spare = old;
    _bind(spare);
    _tail = old;
    final start = _volume;
    _volume = 0;
    final steps = (fade.inMilliseconds / 25).ceil().clamp(1, 2000);
    var i = 0;
    _tailFade = Timer.periodic(
      Duration(milliseconds: fade.inMilliseconds ~/ steps),
      (t) {
        i++;
        unawaited(old.setVolume(start * (1 - i / steps).clamp(0.0, 1.0)));
        if (i >= steps) _endTail();
      },
    );
  }

  /// Para o fim da música anterior (fade acabou ou foi interrompido).
  void _endTail() {
    _tailFade?.cancel();
    _tailFade = null;
    final tail = _tail;
    _tail = null;
    if (tail != null) unawaited(tail.pause());
  }

  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration?>.broadcast();
  final _completed = StreamController<void>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _errors = StreamController<Object>.broadcast();
  final _lost = StreamController<void>.broadcast();
  final _subs = <StreamSubscription<Object?>>[];

  /// O aparelho remoto saiu (conexão caiu): o player volta a tocar aqui.
  Stream<void> get lostStream => _lost.stream;

  void _bind(AudioEngine engine) {
    for (final s in _subs) {
      s.cancel();
    }
    _subs
      ..clear()
      ..add(engine.positionStream.listen(_position.add))
      ..add(engine.durationStream.listen(_duration.add))
      ..add(engine.completedStream.listen(_completed.add))
      ..add(engine.playingStream.listen(_playing.add))
      ..add(engine.errorStream.listen(_errors.add));
    if (engine is RemoteRenderer) {
      _subs.add(engine.lostStream.listen(_lost.add));
    }
  }

  /// Passa a tocar em [renderer] (nulo = volta para aqui). O motor que sai
  /// para; quem chama carrega a música atual no novo.
  Future<void> use(RemoteRenderer? renderer) async {
    if (identical(renderer, _remote)) return;
    final old = _remote;
    _endTail();
    if (old == null) {
      await _local.pause();
    } else {
      try {
        await old.stop();
      } on Object {
        // aparelho já fora
      }
      await old.dispose();
    }
    _remote = renderer;
    _bind(_active);
  }

  /// Metadados da música que vai tocar (só o aparelho remoto usa).
  void describe(SearchResult track) => _remote?.describe(track);

  @override
  Stream<Duration> get positionStream => _position.stream;

  @override
  Stream<Duration?> get durationStream => _duration.stream;

  @override
  Stream<void> get completedStream => _completed.stream;

  @override
  Stream<bool> get playingStream => _playing.stream;

  @override
  Stream<Object> get errorStream => _errors.stream;

  @override
  Duration get position => _active.position;

  @override
  Future<void> setUrl(Uri url) {
    _endTail();
    return _active.setUrl(url);
  }

  @override
  Future<void> setFile(String path) {
    _endTail();
    return _active.setFile(path);
  }

  @override
  void play() => _active.play();

  @override
  Future<void> pause() {
    _endTail();
    return _active.pause();
  }

  @override
  Future<void> setVolume(double volume) {
    if (_remote == null) _volume = volume;
    return _active.setVolume(volume);
  }

  @override
  Future<void> setBoost(double db) => _active.setBoost(db);

  @override
  double get maxBoostDb => _active.maxBoostDb;

  @override
  Future<void> seek(Duration position) => _active.seek(position);

  @override
  Future<void> stop() {
    _endTail();
    return _active.stop();
  }

  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _tailFade?.cancel();
    await _remote?.dispose();
    await _local.dispose();
    await _spare?.dispose();
    for (final c in [
      _position,
      _duration,
      _completed,
      _playing,
      _errors,
      _lost,
    ]) {
      await c.close();
    }
  }
}
