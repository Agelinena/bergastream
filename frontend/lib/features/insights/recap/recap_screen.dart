import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_error.dart';
import '../../../core/theme/berga_text.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/models/insights.dart';
import '../../../data/repositories/insights_repository.dart';
import '../../../data/repositories/playback_repository.dart';
import '../../auth/session.dart';
import '../../player/player_controller.dart';
import '../insights_providers.dart';
import 'image_delivery.dart';
import 'recap_motion.dart';
import 'recap_soundtrack.dart';
import 'recap_slides.dart';

/// Retrospectiva em telas (stories): avança sozinha, toque à direita
/// avança, à esquerda volta, segurar pausa. Cada tela vira imagem 1080×1920.
class RecapScreen extends ConsumerWidget {
  const RecapScreen({
    super.key,
    required this.year,
    this.month,
    this.household = false,
  });

  final int year;
  final int? month;
  final bool household;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(
      recapProvider((year: year, month: month, household: household)),
    );
    return Scaffold(
      backgroundColor: RecapPalette.ink,
      body: SafeArea(
        child: switch (async) {
          AsyncData(:final value) => RecapStories(recap: value),
          AsyncError(:final error) => _Message(
            text: error is ApiException
                ? error.message
                : 'Não deu para abrir a retrospectiva.',
          ),
          _ => const _Message(text: 'Montando a sua retrospectiva…'),
        },
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: BergaText.body.copyWith(color: RecapPalette.paper),
      ),
    ),
  );
}

/// O player das telas (separado para os testes e a prévia).
class RecapStories extends ConsumerStatefulWidget {
  const RecapStories({
    super.key,
    required this.recap,
    this.autoplay = true,
    this.music = true,
  });

  final Recap recap;
  final bool autoplay;

  /// Toca trechos das músicas mais ouvidas enquanto as telas passam.
  final bool music;

  @override
  ConsumerState<RecapStories> createState() => _RecapStoriesState();
}

class _RecapStoriesState extends ConsumerState<RecapStories>
    with TickerProviderStateMixin {
  static const slideTime = Duration(seconds: 8);

  late final List<RecapSlide> _slides = buildSlides(widget.recap);

  /// Tempo da tela (a barra de cima); no fim, a próxima.
  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: slideTime,
  )..addStatusListener(_onTick);

  /// Entrada das peças da tela (de 0 a 1).
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  /// Movimento contínuo do fundo e das fotos.
  late final AnimationController _ambient = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  )..repeat();

  /// Uma chave por tela (na troca, a que sai e a que entra coexistem).
  final _boundaries = <int, GlobalKey>{};
  RecapSoundtrack? _sound;
  PlayerController? _player;
  bool _resumePlayer = false;
  int _index = 0;
  bool _busy = false;
  bool _paused = false;

  RecapSlide get _slide => _slides[_index];

  @override
  void initState() {
    super.initState();
    final r = widget.recap;
    final key = r.month == null
        ? '${r.year}'
        : '${r.year}-${r.month.toString().padLeft(2, '0')}';
    // Depois do primeiro quadro: mudar um provider durante a montagem da
    // tela não é permitido.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(ref.read(seenRecapsProvider.notifier).markSeen(key));
      }
    });
    if (widget.music && ref.read(sessionProvider).canUseServer) {
      // A música da pessoa pausa durante a retrospectiva e volta depois.
      _player = ref.read(playerProvider.notifier);
      if (ref.read(playerProvider).isPlaying) {
        _resumePlayer = true;
        unawaited(_player!.togglePlay());
      }
      _sound = RecapSoundtrack(
        ref.read(playbackRepositoryProvider),
        ref.read(recapAudioFactoryProvider),
      );
    }
    _show();
  }

  @override
  void dispose() {
    _progress.dispose();
    _enter.dispose();
    _ambient.dispose();
    unawaited(_sound?.dispose());
    if (_resumePlayer) unawaited(_player?.togglePlay());
    super.dispose();
  }

  /// Mostra a tela atual: entrada, tempo e música.
  void _show() {
    _enter.forward(from: 0);
    _progress.value = 0;
    if (widget.autoplay &&
        !_paused &&
        !_slide.interactive &&
        _index < _slides.length - 1) {
      _progress.forward();
    }
    final sound = _sound;
    if (sound != null) {
      unawaited(sound.play(trackForSlide(_slide.id, widget.recap)));
      sound.prefetch([
        for (var i = _index + 1; i < min(_index + 3, _slides.length); i++)
          trackForSlide(_slides[i].id, widget.recap),
      ]);
    }
  }

  void _onTick(AnimationStatus status) {
    if (status == AnimationStatus.completed) _go(_index + 1);
  }

  void _go(int index) {
    if (index < 0 || index >= _slides.length) return;
    setState(() => _index = index);
    _show();
  }

  void _pause() {
    _progress.stop();
    unawaited(_sound?.pause());
  }

  void _resume() {
    if (!_slide.interactive && _index < _slides.length - 1) {
      _progress.forward();
    }
    _sound?.resume();
  }

  void _togglePause() => setState(() {
    _paused = !_paused;
    _paused ? _pause() : _resume();
  });

  GlobalKey _keyFor(int i) => _boundaries.putIfAbsent(i, GlobalKey.new);

  Future<Uint8List?> _capture() async {
    // A imagem sai com a tela inteira, sem a animação pela metade.
    _enter.value = 1;
    await WidgetsBinding.instance.endOfFrame;
    final box =
        _keyFor(_index).currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (box == null) return null;
    final image = await box.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  }

  String get _baseName {
    final r = widget.recap;
    final when = r.month == null
        ? '${r.year}'
        : '${r.year}-${r.month.toString().padLeft(2, '0')}';
    return 'bergastream-${r.isHousehold ? 'casa-' : ''}$when';
  }

  Future<void> _shareCurrent() async {
    _pause();
    final bytes = await _capture();
    if (bytes == null || !mounted) return;
    final msg = await deliverImages([
      (name: '$_baseName-${_slide.id}.png', bytes: bytes),
    ], text: 'Minha retrospectiva no Bergastream');
    if (msg != null && mounted) AppToast.show(context, msg);
  }

  /// Passa por todas as telas, capturando cada uma (as capas precisam
  /// carregar, por isso uma a uma e na tela), e salva na galeria.
  Future<void> _saveAll() async {
    if (_busy) return;
    setState(() => _busy = true);
    _pause();
    final back = _index;
    final files = <({String name, Uint8List bytes})>[];
    try {
      for (var i = 0; i < _slides.length; i++) {
        setState(() => _index = i);
        _enter.value = 1;
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final bytes = await _capture();
        if (bytes != null) {
          files.add((
            name:
                '$_baseName-${(i + 1).toString().padLeft(2, '0')}-${_slides[i].id}.png',
            bytes: bytes,
          ));
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _index = back;
          _busy = false;
        });
      }
    }
    final msg = await saveImages(files);
    if (msg != null && mounted) AppToast.show(context, msg);
  }

  Future<void> _saveCurrent() async {
    _pause();
    final bytes = await _capture();
    if (bytes == null || !mounted) return;
    final msg = await saveImages([
      (name: '$_baseName-${_slide.id}.png', bytes: bytes),
    ]);
    if (msg != null && mounted) AppToast.show(context, msg);
  }

  Future<void> _topPlaylist() async {
    final r = widget.recap;
    try {
      final p = await ref
          .read(insightsRepositoryProvider)
          .createTopPlaylist(r.year, month: r.month);
      if (!mounted) return;
      AppToast.show(context, 'Playlist "${p.name}" criada');
      context.go(AppRoutes.playlist(p.id));
    } on ApiException catch (e) {
      if (mounted) AppToast.show(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _index == _slides.length - 1;
    final sound = _sound;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
          child: Row(
            spacing: 3,
            children: [
              for (var i = 0; i < _slides.length; i++)
                Expanded(
                  child: AnimatedBuilder(
                    animation: _progress,
                    builder: (_, _) => LinearProgressIndicator(
                      value: i < _index
                          ? 1
                          : i > _index
                          ? 0
                          : (_slide.interactive || last ? 1 : _progress.value),
                      minHeight: 3,
                      color: RecapPalette.paper,
                      backgroundColor: const Color(0x44F2F1EC),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Row(
          children: [
            IconButton(
              tooltip: 'Fechar',
              icon: const Icon(Icons.close, color: RecapPalette.paper),
              onPressed: () => context.canPop()
                  ? context.pop()
                  : context.go(AppRoutes.insights),
            ),
            const Spacer(),
            if (sound != null)
              IconButton(
                tooltip: sound.muted ? 'Ligar o som' : 'Sem som',
                icon: Icon(
                  sound.muted ? Icons.volume_off : Icons.volume_up,
                  color: RecapPalette.paper,
                ),
                onPressed: () => setState(sound.toggleMute),
              ),
            IconButton(
              tooltip: _paused ? 'Continuar' : 'Pausar',
              icon: Icon(
                _paused ? Icons.play_arrow : Icons.pause,
                color: RecapPalette.paper,
              ),
              onPressed: _togglePause,
            ),
            IconButton(
              tooltip: 'Salvar esta tela',
              icon: const Icon(Icons.download, color: RecapPalette.paper),
              onPressed: _busy ? null : _saveCurrent,
            ),
            IconButton(
              tooltip: 'Compartilhar esta tela',
              icon: const Icon(Icons.ios_share, color: RecapPalette.paper),
              onPressed: _busy ? null : _shareCurrent,
            ),
          ],
        ),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onLongPressStart: (_) => _pause(),
            onLongPressEnd: (_) {
              if (!_paused) _resume();
            },
            // Esquerda volta, direita avança. No quiz também: os toques
            // nas opções ficam com as opções.
            onTapUp: (d) {
              final width = context.size?.width ?? 1;
              d.localPosition.dx < width / 3
                  ? _go(_index - 1)
                  : _go(_index + 1);
            },
            child: Center(
              child: FittedBox(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 450),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween(begin: 0.94, end: 1.0).animate(animation),
                      child: child,
                    ),
                  ),
                  child: RepaintBoundary(
                    key: _keyFor(_index),
                    child: RecapMotion(
                      enter: _enter,
                      ambient: _ambient,
                      child: KeyedSubtree(
                        key: ValueKey(_slide.id),
                        child: _slide.builder(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_slide.interactive)
          TextButton(
            onPressed: () => _go(_index + 1),
            child: Text(
              'Continuar ›',
              style: BergaText.button.copyWith(color: RecapPalette.paper),
            ),
          ),
        if (last)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                _Action(
                  label: 'Compartilhar resumo',
                  icon: Icons.ios_share,
                  onTap: _busy ? null : _shareCurrent,
                ),
                _Action(
                  label: 'Salvar todas na galeria',
                  icon: Icons.photo_library_outlined,
                  onTap: _busy ? null : _saveAll,
                ),
                if (!widget.recap.isHousehold)
                  _Action(
                    label: 'Criar playlist Top 100',
                    icon: Icons.playlist_add,
                    onTap: _topPlaylist,
                  ),
                _Action(
                  label: 'Ver estatísticas',
                  icon: Icons.bar_chart,
                  onTap: () => context.go(AppRoutes.insights),
                ),
                _Action(
                  label: 'Ver de novo',
                  icon: Icons.replay,
                  onTap: () => _go(0),
                ),
              ],
            ),
          ),
        if (_busy)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'Gerando as imagens…',
              style: BergaText.secondary.copyWith(color: RecapPalette.paper),
            ),
          ),
      ],
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.label, required this.icon, required this.onTap});

  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ActionChip(
    avatar: Icon(icon, size: 18, color: RecapPalette.ink),
    label: Text(label, style: BergaText.chip.copyWith(color: RecapPalette.ink)),
    backgroundColor: RecapPalette.paper,
    onPressed: onTap,
  );
}
