import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/network/api_error.dart';
import '../../core/platform/app_layout.dart';
import '../../core/theme/berga_colors.dart';
import '../../core/theme/berga_sizes.dart';
import '../../core/theme/berga_text.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models/search_result.dart';
import '../artist/artist_tracks_pager.dart';
import '../player/player_controller.dart';
import '../player/shuffle_seed.dart';
import '../playlists/playlist_store.dart';
import 'shuffle_history.dart';

/// Ajustes → "Aleatórios recentes": as seeds do aleatório, com o que tocou
/// em cada uma, "Tocar de novo" (a mesma ordem, na mesma playlist ou álbum),
/// favoritar (não some em 30 dias) e apagar.
class ShuffleHistoryScreen extends ConsumerStatefulWidget {
  const ShuffleHistoryScreen({super.key});

  @override
  ConsumerState<ShuffleHistoryScreen> createState() =>
      _ShuffleHistoryScreenState();
}

class _ShuffleHistoryScreenState extends ConsumerState<ShuffleHistoryScreen> {
  String? _open;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(shuffleHistoryProvider.notifier).refresh());
  }

  @override
  Widget build(BuildContext context) {
    final c = BergaColors.of(context);
    final mu = BergaText.secondary.copyWith(color: c.mu);
    final entries = ref.watch(shuffleHistoryProvider);
    final playing = ref.watch(playerProvider.select((s) => s.seed));
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          color: c.gr,
          onRefresh: () => ref.read(shuffleHistoryProvider.notifier).refresh(),
          child: ListView(
            padding: AppLayout.screenPadding(context),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: GestureDetector(
                  onTap: () => context.canPop()
                      ? context.pop()
                      : context.go(AppRoutes.settings),
                  child: Text('‹ Ajustes', style: mu),
                ),
              ),
              const SizedBox(height: 10),
              const ScreenTitle('Aleatórios recentes', bottom: 4),
              Text(
                'Cada aleatório tem uma seed, o código que define a ordem. '
                '"Tocar de novo" refaz a mesma ordem, na mesma playlist ou '
                'álbum. Somem 30 dias depois do último uso; os favoritos ficam.',
                style: mu,
              ),
              const SizedBox(height: 12),
              if (entries.isEmpty)
                Text(
                  'Nenhum aleatório ainda. Ligue o aleatório numa playlist ou '
                  'num álbum.',
                  style: mu,
                ),
              for (final e in entries)
                _SeedTile(
                  entry: e,
                  playing: e.seed == playing,
                  open: _open == e.seed,
                  onToggle: () =>
                      setState(() => _open = _open == e.seed ? null : e.seed),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeedTile extends ConsumerWidget {
  const _SeedTile({
    required this.entry,
    required this.playing,
    required this.open,
    required this.onToggle,
  });

  final SeedEntry entry;
  final bool playing;
  final bool open;
  final VoidCallback onToggle;

  static String _date(DateTime d) {
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)} ${two(l.hour)}:${two(l.minute)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = BergaColors.of(context);
    final mu = BergaText.secondary.copyWith(color: c.mu);
    final history = ref.read(shuffleHistoryProvider.notifier);
    final e = entry;
    final plays = e.plays == 1 ? '1 música' : '${e.plays} músicas';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: onToggle,
              child: Row(
                children: [
                  Icon(
                    e.origin.isPlaylist ? Icons.queue_music : Icons.album,
                    color: playing ? c.gr : c.mu,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.origin.name.isEmpty
                              ? (e.origin.isPlaylist ? 'Playlist' : 'Álbum')
                              : e.origin.name,
                          style: BergaText.trackTitle.copyWith(
                            color: playing ? c.gr : c.tx,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${_date(e.lastUsedAt)} · $plays · '
                          '${ShuffleSeed.display(e.seed)}'
                          '${playing ? ' · tocando' : ''}',
                          style: mu,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: e.favorite ? 'Desfavoritar' : 'Favoritar',
                    icon: Icon(
                      e.favorite ? Icons.star : Icons.star_border,
                      color: e.favorite ? c.gr : c.mu,
                    ),
                    onPressed: () => _act(
                      context,
                      () => history.setFavorite(e.seed, !e.favorite),
                    ),
                  ),
                ],
              ),
            ),
            if (open) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: BergaSizes.chipGap,
                runSpacing: 8,
                children: [
                  AppChip(
                    label: 'Tocar de novo',
                    icon: Icons.replay,
                    active: true,
                    onTap: () => playAgain(context, ref, e),
                  ),
                  AppChip(
                    label: 'Copiar código',
                    onTap: () async {
                      await Clipboard.setData(
                        ClipboardData(text: ShuffleSeed.display(e.seed)),
                      );
                      if (context.mounted) {
                        AppToast.show(context, 'Código copiado');
                      }
                    },
                  ),
                  AppChip(
                    label: 'Apagar',
                    onTap: () => _act(
                      context,
                      () => history.remove(e.seed),
                      done: 'Aleatório apagado',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _PlayedTracks(seed: e.seed, plays: e.plays),
            ],
          ],
        ),
      ),
    );
  }

  static Future<void> _act(
    BuildContext context,
    Future<void> Function() action, {
    String? done,
  }) async {
    try {
      await action();
      if (done != null && context.mounted) AppToast.show(context, done);
    } on ApiException catch (e) {
      if (context.mounted) AppToast.show(context, e.message);
    }
  }
}

/// O que tocou na seed, na ordem.
class _PlayedTracks extends ConsumerStatefulWidget {
  const _PlayedTracks({required this.seed, required this.plays});

  final String seed;
  final int plays;

  @override
  ConsumerState<_PlayedTracks> createState() => _PlayedTracksState();
}

class _PlayedTracksState extends ConsumerState<_PlayedTracks> {
  late Future<List<SearchResult>> _tracks = _load();

  Future<List<SearchResult>> _load() =>
      ref.read(shuffleHistoryProvider.notifier).tracksOf(widget.seed);

  @override
  void didUpdateWidget(covariant _PlayedTracks old) {
    super.didUpdateWidget(old);
    if (old.plays != widget.plays) _tracks = _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = BergaColors.of(context);
    final mu = BergaText.secondary.copyWith(color: c.mu);
    return FutureBuilder<List<SearchResult>>(
      future: _tracks,
      builder: (context, snap) {
        final tracks = snap.data;
        if (tracks == null) return Text('Carregando…', style: mu);
        if (tracks.isEmpty) {
          return Text('Nenhuma música contou como tocada ainda.', style: mu);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, t) in tracks.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  '${i + 1}. ${t.title} — ${t.artist}',
                  style: BergaText.secondary.copyWith(color: c.tx),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// "Tocar de novo": a mesma seed na mesma origem (a ordem se repete; música
/// adicionada depois entra no meio sem mexer nas outras).
Future<void> playAgain(
  BuildContext context,
  WidgetRef ref,
  SeedEntry entry,
) async {
  final origin = entry.origin;
  final player = ref.read(playerProvider.notifier);
  try {
    if (origin.isPlaylist) {
      // Mantém o detalhe vivo enquanto carrega (provider autoDispose).
      final sub = ref.listenManual(
        playlistDetailProvider(origin.id),
        (_, _) {},
      );
      try {
        final detail = await ref.read(playlistDetailProvider(origin.id).future);
        if (detail.tracks.isEmpty) throw StateError('vazia');
        await player.playShuffled(
          [for (final t in detail.tracks) t.asResult],
          context: detail.name,
          playlistId: detail.id,
          seed: entry.seed,
        );
      } finally {
        sub.close();
      }
    } else {
      final cut = origin.id.indexOf(':');
      if (cut < 0) throw StateError('álbum sem provider');
      final key = (origin.id.substring(0, cut), origin.id.substring(cut + 1));
      final sub = ref.listenManual(albumPageProvider(key), (_, _) {});
      try {
        final album = await ref.read(albumPageProvider(key).future);
        if (album.tracks.isEmpty) throw StateError('vazio');
        await player.playShuffled(
          album.tracks,
          context: album.title,
          origin: ShuffleOrigin.album(key.$1, key.$2, album.title),
          seed: entry.seed,
        );
      } finally {
        sub.close();
      }
    }
  } on ApiException catch (e) {
    if (context.mounted) AppToast.show(context, e.message);
  } on StateError {
    if (context.mounted) {
      AppToast.show(
        context,
        origin.isPlaylist
            ? 'A playlist não está mais disponível.'
            : 'O álbum não está mais disponível.',
      );
    }
  }
}
