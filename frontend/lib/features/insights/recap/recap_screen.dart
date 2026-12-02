import 'dart:async';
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
import '../insights_providers.dart';
import 'image_delivery.dart';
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
  const RecapStories({super.key, required this.recap, this.autoplay = true});

  final Recap recap;
  final bool autoplay;

  @override
  ConsumerState<RecapStories> createState() => _RecapStoriesState();
}

class _RecapStoriesState extends ConsumerState<RecapStories>
    with SingleTickerProviderStateMixin {
  static const slideTime = Duration(seconds: 7);

  late final List<RecapSlide> _slides = buildSlides(widget.recap);
  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: slideTime,
  )..addStatusListener(_onTick);
  final _boundary = GlobalKey();
  int _index = 0;
  bool _busy = false;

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
    _restart();
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  void _restart() {
    _progress.value = 0;
    if (widget.autoplay && !_slide.interactive && _index < _slides.length - 1) {
      _progress.forward();
    }
  }

  void _onTick(AnimationStatus status) {
    if (status == AnimationStatus.completed) _go(_index + 1);
  }

  void _go(int index) {
    if (index < 0 || index >= _slides.length) return;
    setState(() => _index = index);
    _restart();
  }

  Future<Uint8List?> _capture() async {
    final box =
        _boundary.currentContext?.findRenderObject() as RenderRepaintBoundary?;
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
    _progress.stop();
    final bytes = await _capture();
    if (bytes == null || !mounted) return;
    final msg = await deliverImages([
      (name: '$_baseName-${_slide.id}.png', bytes: bytes),
    ], text: 'Minha retrospectiva no Bergastream');
    if (msg != null && mounted) AppToast.show(context, msg);
  }

  /// Passa por todas as telas, capturando cada uma (as capas precisam
  /// carregar, por isso uma a uma e na tela).
  Future<void> _saveAll() async {
    if (_busy) return;
    setState(() => _busy = true);
    _progress.stop();
    final back = _index;
    final files = <({String name, Uint8List bytes})>[];
    try {
      for (var i = 0; i < _slides.length; i++) {
        setState(() => _index = i);
        await Future<void>.delayed(const Duration(milliseconds: 450));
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
    final msg = await deliverImages(
      files,
      text: 'Minha retrospectiva no Bergastream',
    );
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
            IconButton(
              tooltip: _progress.isAnimating ? 'Pausar' : 'Continuar',
              icon: Icon(
                _progress.isAnimating ? Icons.pause : Icons.play_arrow,
                color: RecapPalette.paper,
              ),
              onPressed: () => setState(
                () => _progress.isAnimating
                    ? _progress.stop()
                    : (_slide.interactive || last ? null : _progress.forward()),
              ),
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
            onLongPressStart: (_) => _progress.stop(),
            onLongPressEnd: (_) {
              if (!_slide.interactive && !last) _progress.forward();
            },
            onTapUp: (d) {
              if (_slide.interactive) return; // o quiz usa os toques
              final width = context.size?.width ?? 1;
              d.localPosition.dx < width / 3
                  ? _go(_index - 1)
                  : _go(_index + 1);
            },
            child: Center(
              child: FittedBox(
                child: RepaintBoundary(
                  key: _boundary,
                  child: KeyedSubtree(
                    key: ValueKey(_slide.id),
                    child: _slide.builder(),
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
                  label: 'Salvar todas as imagens',
                  icon: Icons.download,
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
