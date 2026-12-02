import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/berga_text.dart';
import '../../../core/widgets/cover.dart';
import '../../../data/models/insights.dart';
import '../charts.dart';
import '../insights_format.dart';
import '../insights_providers.dart';
import 'recap_motion.dart';

/// Tamanho lógico de cada tela da retrospectiva (9:16). Exportada com
/// pixelRatio 3: 1080×1920, o formato de stories.
const slideSize = Size(360, 640);

/// Paleta das retrospectivas (as cores do Bergastream, mais fortes).
abstract final class RecapPalette {
  static const ink = Color(0xFF0B0B0A);
  static const paper = Color(0xFFF2F1EC);
  static const orange = Color(0xFFFF7A1A);
  static const green = Color(0xFF3FCF6E);
  static const amber = Color(0xFFFFB547);
  static const deepGreen = Color(0xFF0E3B22);
  static const deepOrange = Color(0xFF3D1800);
  static const muted = Color(0xFF8E8D84);
  static const race = [orange, green, amber, paper, Color(0xFF7FD3FF)];
}

/// Uma tela da retrospectiva.
class RecapSlide {
  const RecapSlide(this.id, this.builder, {this.interactive = false});

  final String id;
  final Widget Function() builder;

  /// Espera a pessoa (quiz): o tempo não passa sozinho.
  final bool interactive;
}

/// As telas de [r], na ordem. Só entram as que têm dados.
List<RecapSlide> buildSlides(Recap r) {
  final s = r.summary;
  final t = s.totals;
  if (t.plays == 0) return [RecapSlide('vazio', () => _Empty(recap: r))];
  return [
    RecapSlide('intro', () => _Intro(recap: r)),
    if (s.first != null) RecapSlide('primeira', () => _First(recap: r)),
    RecapSlide('tempo', () => _Minutes(recap: r)),
    if (s.topGenres.isNotEmpty) RecapSlide('generos', () => _Genres(recap: r)),
    if (s.topArtists.isNotEmpty) ...[
      RecapSlide('artista', () => _TopArtist(recap: r)),
      RecapSlide('artistas', () => _TopArtists(recap: r)),
    ],
    if (r.race.length > 1) RecapSlide('corrida', () => _Race(recap: r)),
    if (s.topTracks.isNotEmpty) ...[
      if (r.isYear && s.topTracks.length >= 4 && !r.isHousehold)
        RecapSlide('quiz', () => _Quiz(recap: r), interactive: true),
      RecapSlide('musica', () => _TopTrackSlide(recap: r)),
      RecapSlide('musicas', () => _TopTracks(recap: r)),
    ],
    if (s.topAlbums.isNotEmpty)
      RecapSlide('album', () => _TopAlbumSlide(recap: r)),
    if (r.listener != null) RecapSlide('ouvinte', () => _Listener(recap: r)),
    if (s.discoveriesCount > 0)
      RecapSlide('descobertas', () => _Discoveries(recap: r)),
    if (s.decades.medianYear != null)
      RecapSlide('decadas', () => _Decades(recap: r)),
    if (r.fans.any((f) => f.rank == 1 && f.listeners > 1))
      RecapSlide('fas', () => _Fans(recap: r)),
    if (r.twin != null) RecapSlide('gemeo', () => _TwinSlide(recap: r)),
    if (r.timeMachine.length > 1)
      RecapSlide('tempo-maquina', () => _TimeMachine(recap: r)),
    RecapSlide('recibo', () => _Receipt(recap: r)),
    RecapSlide('resumo', () => RecapSummaryCard(recap: r)),
  ];
}

// ── Peças comuns ──────────────────────────────────────────────

TextStyle _big(Color c, double size) => BergaText.h1.copyWith(
  color: c,
  fontSize: size,
  height: 1.0,
  letterSpacing: -1.5,
);

TextStyle _mid(Color c, double size) => BergaText.h2.copyWith(
  color: c,
  fontSize: size,
  height: 1.15,
  fontWeight: FontWeight.w800,
);

TextStyle _small(Color c, [double size = 14]) =>
    BergaText.body.copyWith(color: c, fontSize: size, height: 1.3);

/// Fundo, margens, o cabeçalho ("BERGASTREAM · SEU 2026") e o rodapé.
class _Frame extends StatelessWidget {
  const _Frame({
    required this.recap,
    required this.background,
    required this.foreground,
    required this.child,
    this.decoration,
  });

  final Recap recap;
  final Color background;
  final Color foreground;
  final Widget child;

  /// Formas no fundo (atrás do conteúdo).
  final Widget? decoration;

  @override
  Widget build(BuildContext context) {
    final head = _small(
      foreground.withValues(alpha: 0.75),
      11,
    ).copyWith(letterSpacing: 2, fontWeight: FontWeight.w600);
    return SizedBox.fromSize(
      size: slideSize,
      child: DecoratedBox(
        decoration: BoxDecoration(color: background),
        child: Stack(
          children: [
            ?decoration,
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 30, 26, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'BERGASTREAM · ${recap.title.toUpperCase()}',
                    style: head,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 18),
                  Expanded(child: child),
                  Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: const BoxDecoration(
                          color: RecapPalette.orange,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'bergastream',
                        style: _small(
                          foreground.withValues(alpha: 0.8),
                          12,
                        ).copyWith(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Círculos grandes no fundo, como nos cartazes do Wrapped.
class _Blobs extends StatelessWidget {
  const _Blobs({required this.colors, this.seed = 1, this.top = 120});

  final List<Color> colors;
  final int seed;

  /// Onde começam (os da abertura ficam no alto, longe do texto).
  final double top;

  @override
  Widget build(BuildContext context) {
    final r = Random(seed);
    final spots = [
      for (final c in colors)
        (
          color: c,
          left: r.nextDouble() * 300 - 120,
          size: 220 + r.nextDouble() * 120,
          jitter: r.nextDouble() * 60,
        ),
    ];
    final ambient = RecapMotion.ambientOf(context);
    final enter = RecapMotion.enterOf(context);
    return AnimatedBuilder(
      animation: Listenable.merge([ambient, enter]),
      builder: (_, _) => Stack(
        children: [
          for (final (i, b) in spots.indexed)
            Positioned(
              left: b.left + floatOffset(ambient.value, i).dx,
              top: top + i * 170 + b.jitter + floatOffset(ambient.value, i).dy,
              child: Transform.scale(
                scale: 0.6 + 0.4 * phase(enter.value, 0, 0.6),
                child: Container(
                  width: b.size,
                  height: b.size,
                  decoration: BoxDecoration(
                    color: b.color,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Capa ou foto, com o gradiente do app quando não há imagem.
class _Art extends ConsumerWidget {
  const _Art({
    required this.url,
    required this.seed,
    required this.title,
    required this.size,
    this.circle = false,
    this.radius = 8,
  });

  final String? url;
  final String seed;
  final String title;
  final double size;
  final bool circle;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cover = Cover(
      seed: seed,
      title: title,
      size: size,
      circle: circle,
      radius: radius,
      image: insightImage(ref, url),
    );
    // As grandes se aproximam devagar (cortando o que passa da borda).
    if (size < 150) return cover;
    return ClipRRect(
      borderRadius: BorderRadius.circular(circle ? size : radius),
      child: Drift(child: cover),
    );
  }
}

class _RankRow extends StatelessWidget {
  const _RankRow({
    required this.rank,
    required this.art,
    required this.title,
    required this.subtitle,
    required this.fg,
    required this.accent,
  });

  final int rank;
  final Widget art;
  final String title;
  final String subtitle;
  final Color fg;
  final Color accent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        SizedBox(width: 30, child: Text('$rank', style: _mid(accent, 22))),
        art,
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: _mid(fg, 16),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                subtitle,
                style: _small(fg.withValues(alpha: 0.7), 12),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

String _period(Recap r) =>
    r.isYear ? 'em ${r.year}' : 'em ${monthNames[(r.month ?? 1) - 1]}';

// ── Telas ─────────────────────────────────────────────────────

class _Empty extends StatelessWidget {
  const _Empty({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) => _Frame(
    recap: recap,
    background: RecapPalette.ink,
    foreground: RecapPalette.paper,
    child: Center(
      child: Text(
        'Nada tocou ${_period(recap)}.\nBora mudar isso?',
        style: _mid(RecapPalette.paper, 26),
        textAlign: TextAlign.center,
      ),
    ),
  );
}

class _Intro extends StatelessWidget {
  const _Intro({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final r = recap;
    final big = r.isYear ? '${r.year}' : monthNames[(r.month ?? 1) - 1];
    return _Frame(
      recap: r,
      background: RecapPalette.ink,
      foreground: RecapPalette.paper,
      decoration: const _Blobs(
        colors: [RecapPalette.orange, RecapPalette.green],
        seed: 3,
        top: -150,
      ),
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text(
            r.isHousehold
                ? 'A retrospectiva\nda casa'
                : r.isYear
                ? 'Sua\nretrospectiva'
                : 'Seu mês\nem música',
            style: _mid(RecapPalette.paper, 30),
          ),
          const SizedBox(height: 8),
          FittedBox(child: Text(big, style: _big(RecapPalette.paper, 120))),
          const SizedBox(height: 10),
          Text(
            r.isFinal
                ? 'Aperta o play.'
                : 'Até agora. Continua valendo até 31/12.',
            style: _small(RecapPalette.paper, 15),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}

class _First extends StatelessWidget {
  const _First({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final f = recap.summary.first!;
    final at = recap.summary.firstAt?.toLocal();
    final when = at == null
        ? ''
        : '${at.day} de ${monthNames[at.month - 1]}, '
              '${at.hour.toString().padLeft(2, '0')}:'
              '${at.minute.toString().padLeft(2, '0')}';
    return _Frame(
      recap: recap,
      background: RecapPalette.deepGreen,
      foreground: RecapPalette.paper,
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Tudo começou com', style: _mid(RecapPalette.green, 26)),
          const SizedBox(height: 26),
          Center(
            child: _Art(
              url: f.track.coverUrl,
              seed: f.track.id,
              title: f.track.title,
              size: 230,
              radius: 14,
            ),
          ),
          const SizedBox(height: 22),
          Text(
            f.track.title,
            style: _mid(RecapPalette.paper, 26),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          Text(f.track.artist, style: _small(RecapPalette.paper, 16)),
          const Spacer(),
          Text(
            'A primeira música ${_period(recap)}${when.isEmpty ? '' : ' · $when'}',
            style: _small(RecapPalette.paper.withValues(alpha: 0.7), 13),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

class _Minutes extends StatelessWidget {
  const _Minutes({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final s = recap.summary;
    final t = s.totals;
    final delta = s.previous == null
        ? null
        : deltaLabel(t.seconds, s.previous!.seconds);
    final days = t.seconds / 86400;
    return _Frame(
      recap: recap,
      background: RecapPalette.orange,
      foreground: RecapPalette.ink,
      decoration: const _Blobs(colors: [Color(0x22FFFFFF)], seed: 7),
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            recap.isHousehold ? 'A casa ouviu' : 'Você ouviu',
            style: _mid(RecapPalette.ink, 26),
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: CountUp(
              value: (t.seconds / 60).round(),
              format: thousands,
              style: _big(RecapPalette.ink, 96),
            ),
          ),
          Text(
            t.estimated ? 'minutos (aprox.)' : 'minutos',
            style: _mid(RecapPalette.ink, 24),
          ),
          const SizedBox(height: 18),
          if (days >= 1)
            Text(
              'Isso dá ${days.toStringAsFixed(days >= 10 ? 0 : 1).replaceAll('.', ',')} '
              'dias inteiros de música.',
              style: _small(RecapPalette.ink, 16),
            ),
          if (delta != null) ...[
            const SizedBox(height: 6),
            Text(delta, style: _small(RecapPalette.ink, 16)),
          ],
          const Spacer(),
          if (s.biggestDay != null)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: RecapPalette.ink,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'O dia mais musical',
                    style: _small(RecapPalette.orange, 13),
                  ),
                  Text(
                    '${dayLabel(s.biggestDay!.key)} · '
                    '${hoursAndMinutes(s.biggestDay!.seconds)}',
                    style: _mid(RecapPalette.paper, 20),
                  ),
                  if (s.streakDays > 1)
                    Text(
                      '${s.streakDays} dias seguidos ouvindo, no máximo',
                      style: _small(
                        RecapPalette.paper.withValues(alpha: 0.7),
                        13,
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }
}

class _Genres extends StatelessWidget {
  const _Genres({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final g = recap.summary.topGenres.take(5).toList();
    return _Frame(
      recap: recap,
      background: RecapPalette.ink,
      foreground: RecapPalette.paper,
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Os sons que mais tocaram', style: _mid(RecapPalette.paper, 26)),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              genreLabel(g.first.name),
              style: _big(RecapPalette.green, 64),
            ),
          ),
          const SizedBox(height: 26),
          ShareBars(
            items: [
              for (final x in g)
                (
                  label: genreLabel(x.name),
                  share: x.share,
                  value: '${(x.share * 100).round()}%',
                ),
            ],
            color: RecapPalette.green,
            track: const Color(0x33F2F1EC),
            textColor: RecapPalette.paper,
          ),
        ],
      ),
    );
  }
}

class _TopArtist extends StatelessWidget {
  const _TopArtist({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final a = recap.summary.topArtists.first;
    return _Frame(
      recap: recap,
      background: RecapPalette.deepOrange,
      foreground: RecapPalette.paper,
      decoration: const _Blobs(colors: [Color(0x33FF7A1A)], seed: 11),
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            recap.isHousehold
                ? 'O artista da casa'
                : 'Seu artista ${_period(recap)}',
            style: _mid(RecapPalette.orange, 24),
          ),
          const SizedBox(height: 26),
          Center(
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: const BoxDecoration(
                color: RecapPalette.orange,
                shape: BoxShape.circle,
              ),
              child: _Art(
                url: a.imageUrl,
                seed: a.name,
                title: a.name,
                size: 240,
                circle: true,
              ),
            ),
          ),
          const SizedBox(height: 24),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(a.name, style: _big(RecapPalette.paper, 52)),
          ),
          const SizedBox(height: 6),
          Text(
            '${minutesOf(a.seconds)} minutos · ${plural(a.plays, 'música', 'músicas')} tocadas',
            style: _small(RecapPalette.paper, 15),
          ),
        ],
      ),
    );
  }
}

class _TopArtists extends StatelessWidget {
  const _TopArtists({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) => _Frame(
    recap: recap,
    background: RecapPalette.ink,
    foreground: RecapPalette.paper,
    child: StaggerColumn(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Top artistas', style: _big(RecapPalette.orange, 44)),
        const SizedBox(height: 18),
        for (final (i, a) in recap.summary.topArtists.take(5).indexed)
          _RankRow(
            rank: i + 1,
            art: _Art(
              url: a.imageUrl,
              seed: a.name,
              title: a.name,
              size: 56,
              circle: true,
            ),
            title: a.name,
            subtitle: '${minutesOf(a.seconds)} min',
            fg: RecapPalette.paper,
            accent: RecapPalette.orange,
          ),
      ],
    ),
  );
}

class _Race extends StatelessWidget {
  const _Race({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final names = [for (final e in recap.race.last.ranking) e.name];
    return _Frame(
      recap: recap,
      background: RecapPalette.ink,
      foreground: RecapPalette.paper,
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('A corrida do ano', style: _mid(RecapPalette.paper, 28)),
          Text(
            'Seus 5 artistas, mês a mês',
            style: _small(RecapPalette.muted, 14),
          ),
          const SizedBox(height: 18),
          RaceChart(
            steps: recap.race,
            colors: RecapPalette.race,
            textColor: RecapPalette.muted,
            gridColor: const Color(0x22F2F1EC),
            height: 250,
          ),
          const SizedBox(height: 16),
          for (final (i, n) in names.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: RecapPalette.race[i % RecapPalette.race.length],
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${i + 1}. $n',
                      style: _small(RecapPalette.paper, 14),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _TopTrackSlide extends StatelessWidget {
  const _TopTrackSlide({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final t = recap.summary.topTracks.first;
    return _Frame(
      recap: recap,
      background: RecapPalette.green,
      foreground: RecapPalette.ink,
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            recap.isYear ? 'A música do seu ano' : 'A música do seu mês',
            style: _mid(RecapPalette.ink, 24),
          ),
          const SizedBox(height: 24),
          Center(
            child: Transform.rotate(
              angle: -0.05,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x55000000),
                      blurRadius: 24,
                      offset: Offset(0, 12),
                    ),
                  ],
                ),
                child: _Art(
                  url: t.track.coverUrl,
                  seed: t.track.id,
                  title: t.track.title,
                  size: 250,
                  radius: 16,
                ),
              ),
            ),
          ),
          const SizedBox(height: 26),
          Text(
            t.track.title,
            style: _big(RecapPalette.ink, 38),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          Text(t.track.artist, style: _mid(RecapPalette.ink, 18)),
          const SizedBox(height: 8),
          Text(
            'Tocou ${thousands(t.plays)} vezes',
            style: _small(RecapPalette.ink, 15),
          ),
        ],
      ),
    );
  }
}

class _TopTracks extends StatelessWidget {
  const _TopTracks({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) => _Frame(
    recap: recap,
    background: RecapPalette.ink,
    foreground: RecapPalette.paper,
    child: StaggerColumn(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Top músicas', style: _big(RecapPalette.green, 44)),
        const SizedBox(height: 18),
        for (final (i, t) in recap.summary.topTracks.take(5).indexed)
          _RankRow(
            rank: i + 1,
            art: _Art(
              url: t.track.coverUrl,
              seed: t.track.id,
              title: t.track.title,
              size: 56,
            ),
            title: t.track.title,
            subtitle: '${t.track.artist} · ${thousands(t.plays)}×',
            fg: RecapPalette.paper,
            accent: RecapPalette.green,
          ),
      ],
    ),
  );
}

class _TopAlbumSlide extends StatelessWidget {
  const _TopAlbumSlide({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final a = recap.summary.topAlbums.first;
    final more = recap.summary.topAlbums.skip(1).take(3).toList();
    return _Frame(
      recap: recap,
      background: RecapPalette.paper,
      foreground: RecapPalette.ink,
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'O álbum que não saiu do repeat',
            style: _mid(RecapPalette.ink, 24),
          ),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _Art(
                url: a.coverUrl,
                seed: '${a.artist}:${a.title}',
                title: a.title,
                size: 170,
                radius: 12,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        thousands(a.plays),
                        style: _big(RecapPalette.orange, 44),
                      ),
                    ),
                    Text('reproduções', style: _mid(RecapPalette.orange, 16)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            a.title,
            style: _big(RecapPalette.ink, 34),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          Text(a.artist, style: _mid(RecapPalette.ink, 17)),
          const Spacer(),
          if (more.isNotEmpty) ...[
            Text('E também', style: _small(RecapPalette.muted, 13)),
            const SizedBox(height: 8),
            Row(
              spacing: 10,
              children: [
                for (final m in more)
                  _Art(
                    url: m.coverUrl,
                    seed: '${m.artist}:${m.title}',
                    title: m.title,
                    size: 70,
                  ),
              ],
            ),
            const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }
}

class _Listener extends StatelessWidget {
  const _Listener({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final l = recap.listener!;
    final text = listenerText(l);
    return _Frame(
      recap: recap,
      background: RecapPalette.ink,
      foreground: RecapPalette.paper,
      decoration: const _Blobs(
        colors: [RecapPalette.deepGreen, RecapPalette.deepOrange],
        seed: 5,
      ),
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Seu jeito de ouvir', style: _mid(RecapPalette.paper, 24)),
          const Spacer(),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(text.name, style: _big(RecapPalette.orange, 78)),
          ),
          const SizedBox(height: 14),
          Text(text.detail, style: _small(RecapPalette.paper, 17)),
          const SizedBox(height: 22),
          if (l.peakHour != null)
            Text(
              'Seu horário: por volta das ${l.peakHour}h',
              style: _small(RecapPalette.green, 15),
            ),
          const Spacer(),
        ],
      ),
    );
  }
}

class _Discoveries extends StatelessWidget {
  const _Discoveries({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final s = recap.summary;
    return _Frame(
      recap: recap,
      background: RecapPalette.deepGreen,
      foreground: RecapPalette.paper,
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Você descobriu', style: _mid(RecapPalette.paper, 26)),
          CountUp(
            value: s.discoveriesCount,
            format: thousands,
            style: _big(RecapPalette.green, 110),
          ),
          Text(
            s.discoveriesCount == 1 ? 'artista novo' : 'artistas novos',
            style: _mid(RecapPalette.paper, 24),
          ),
          const SizedBox(height: 22),
          for (final (i, a) in s.discoveries.take(3).indexed)
            _RankRow(
              rank: i + 1,
              art: _Art(
                url: a.imageUrl,
                seed: a.name,
                title: a.name,
                size: 50,
                circle: true,
              ),
              title: a.name,
              subtitle: '${minutesOf(a.seconds)} min',
              fg: RecapPalette.paper,
              accent: RecapPalette.green,
            ),
        ],
      ),
    );
  }
}

class _Decades extends StatelessWidget {
  const _Decades({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final d = recap.summary.decades;
    final year = d.medianYear!;
    final total = d.buckets.fold<int>(0, (s, b) => s + b.plays);
    return _Frame(
      recap: recap,
      background: RecapPalette.amber,
      foreground: RecapPalette.ink,
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Sua música tem cara de', style: _mid(RecapPalette.ink, 24)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            // Conta desde 1950 até o ano, como um relógio de máquina do tempo.
            child: CountUp(
              value: max(year - 1950, 0),
              format: (v) => '${year < 1950 ? year : 1950 + v}',
              style: _big(RecapPalette.ink, 120),
            ),
          ),
          Text(musicalAgeLine(year), style: _small(RecapPalette.ink, 16)),
          const SizedBox(height: 22),
          ShareBars(
            items: [
              for (final b in d.buckets.reversed.take(5))
                (
                  label: 'anos ${b.key.replaceAll('s', '')}',
                  share: total == 0 ? 0 : b.plays / total,
                  value: '${(total == 0 ? 0 : b.plays / total * 100).round()}%',
                ),
            ],
            color: RecapPalette.ink,
            track: const Color(0x330B0B0A),
            textColor: RecapPalette.ink,
          ),
        ],
      ),
    );
  }
}

class _Fans extends StatelessWidget {
  const _Fans({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final tops = recap.fans
        .where((f) => f.rank == 1 && f.listeners > 1)
        .toList();
    final f = tops.first;
    return _Frame(
      recap: recap,
      background: RecapPalette.orange,
      foreground: RecapPalette.ink,
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Fã número', style: _mid(RecapPalette.ink, 26)),
          Text('1', style: _big(RecapPalette.ink, 160)),
          Text(
            'Ninguém aqui no servidor ouviu mais ${f.artist} que você.',
            style: _mid(RecapPalette.ink, 22),
          ),
          const SizedBox(height: 8),
          Text(
            'Entre ${f.listeners} pessoas que ouviram.',
            style: _small(RecapPalette.ink, 15),
          ),
          const Spacer(),
          if (tops.length > 1) ...[
            Text('Também fã nº 1 de', style: _small(RecapPalette.ink, 13)),
            const SizedBox(height: 6),
            Text(
              tops.skip(1).map((x) => x.artist).join(', '),
              style: _mid(RecapPalette.ink, 17),
            ),
            const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }
}

class _TwinSlide extends StatelessWidget {
  const _TwinSlide({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final t = recap.twin!;
    return _Frame(
      recap: recap,
      background: RecapPalette.ink,
      foreground: RecapPalette.paper,
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Seu gêmeo musical', style: _mid(RecapPalette.paper, 26)),
          const SizedBox(height: 30),
          Center(
            child: SizedBox(
              width: 280,
              height: 160,
              child: Stack(
                children: [
                  const Positioned(
                    left: 10,
                    child: _Bubble(
                      label: 'Você',
                      color: RecapPalette.orange,
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                  Positioned(
                    right: 10,
                    child: _Bubble(
                      label: t.name.split(' ').first,
                      color: RecapPalette.green,
                      alignment: Alignment.centerRight,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(t.name, style: _big(RecapPalette.green, 48)),
          ),
          Text(
            '${(t.similarity * 100).round()}% de gosto em comum',
            style: _mid(RecapPalette.paper, 20),
          ),
          const SizedBox(height: 18),
          if (t.shared.isNotEmpty) ...[
            Text(
              'Vocês dois ouvem muito',
              style: _small(RecapPalette.muted, 13),
            ),
            const SizedBox(height: 4),
            Text(
              t.shared.take(4).join(' · '),
              style: _small(RecapPalette.paper, 16),
            ),
          ],
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.label,
    required this.color,
    this.alignment = Alignment.center,
  });

  final String label;
  final Color color;

  /// O rótulo fica do lado de fora da sobreposição.
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Container(
    width: 160,
    height: 160,
    padding: const EdgeInsets.symmetric(horizontal: 22),
    alignment: alignment,
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.85),
      shape: BoxShape.circle,
    ),
    child: Text(label, style: _mid(RecapPalette.ink, 20)),
  );
}

class _TimeMachine extends StatelessWidget {
  const _TimeMachine({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final years = recap.timeMachine.reversed.take(4).toList();
    return _Frame(
      recap: recap,
      background: RecapPalette.deepOrange,
      foreground: RecapPalette.paper,
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Máquina do tempo', style: _big(RecapPalette.orange, 40)),
          Text('Como o seu som mudou', style: _small(RecapPalette.paper, 15)),
          const SizedBox(height: 22),
          for (final y in years)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                children: [
                  SizedBox(
                    width: 74,
                    child: Text(
                      '${y.year}',
                      style: _mid(RecapPalette.orange, 22),
                    ),
                  ),
                  _Art(
                    url: y.topArtist?.imageUrl,
                    seed: y.topArtist?.name ?? '${y.year}',
                    title: y.topArtist?.name ?? '?',
                    size: 52,
                    circle: true,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          y.topArtist?.name ?? '—',
                          style: _mid(RecapPalette.paper, 16),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${minutesOf(y.seconds)} min no ano',
                          style: _small(
                            RecapPalette.paper.withValues(alpha: 0.7),
                            12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Quiz: "qual foi a sua música do ano?". Espera a resposta.
class _Quiz extends StatefulWidget {
  const _Quiz({required this.recap});

  final Recap recap;

  @override
  State<_Quiz> createState() => _QuizState();
}

class _QuizState extends State<_Quiz> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final tops = widget.recap.summary.topTracks;
    final options = [tops[0], tops[1], tops[2], tops[3]]
      ..shuffle(Random(widget.recap.year));
    final answered = _picked != null;
    return _Frame(
      recap: widget.recap,
      background: RecapPalette.ink,
      foreground: RecapPalette.paper,
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Quiz rápido', style: _small(RecapPalette.green, 15)),
          const SizedBox(height: 6),
          Text(
            'Qual foi a sua música do ano?',
            style: _mid(RecapPalette.paper, 28),
          ),
          const SizedBox(height: 22),
          for (final (i, o) in options.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: GestureDetector(
                onTap: answered ? null : () => setState(() => _picked = i),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: !answered
                        ? const Color(0x22F2F1EC)
                        : identical(o, tops[0])
                        ? RecapPalette.green
                        : i == _picked
                        ? RecapPalette.orange
                        : const Color(0x11F2F1EC),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      _Art(
                        url: o.track.coverUrl,
                        seed: o.track.id,
                        title: o.track.title,
                        size: 44,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          o.track.title,
                          style: _mid(
                            answered && identical(o, tops[0])
                                ? RecapPalette.ink
                                : RecapPalette.paper,
                            15,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          if (answered)
            Text(
              identical(options[_picked!], tops[0])
                  ? 'Acertou! ${thousands(tops[0].plays)} vezes.'
                  : 'Quase! Foi "${tops[0].track.title}", ${thousands(tops[0].plays)} vezes.',
              style: _mid(RecapPalette.paper, 18),
            )
          else
            Text('Toque numa opção.', style: _small(RecapPalette.muted, 14)),
        ],
      ),
    );
  }
}

/// "Recibo" com as listas (estilo Listening Receipts).
class _Receipt extends StatelessWidget {
  const _Receipt({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final s = recap.summary;
    final ink = RecapPalette.ink;
    final line = Row(
      children: List.generate(
        40,
        (i) => Expanded(
          child: Container(
            height: 1,
            color: i.isEven ? ink.withValues(alpha: 0.4) : Colors.transparent,
          ),
        ),
      ),
    );
    Widget row(String a, String b, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              a,
              style: _small(
                ink,
                12,
              ).copyWith(fontWeight: bold ? FontWeight.w800 : null),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            b,
            style: _small(
              ink,
              12,
            ).copyWith(fontWeight: bold ? FontWeight.w800 : null),
          ),
        ],
      ),
    );
    return _Frame(
      recap: recap,
      background: RecapPalette.ink,
      foreground: RecapPalette.paper,
      child: Center(
        child: Container(
          width: 290,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          color: RecapPalette.paper,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'BERGASTREAM',
                style: _mid(ink, 18).copyWith(letterSpacing: 3),
              ),
              Text('recibo de escuta · ${recap.title}', style: _small(ink, 11)),
              const SizedBox(height: 8),
              line,
              const SizedBox(height: 6),
              for (final (i, t) in s.topTracks.take(10).indexed)
                row(
                  '${(i + 1).toString().padLeft(2, '0')} ${t.track.title}',
                  '${t.plays}×',
                ),
              const SizedBox(height: 6),
              line,
              const SizedBox(height: 6),
              row('Músicas diferentes', thousands(s.totals.tracks)),
              row('Artistas', thousands(s.totals.artists)),
              row('Dias com música', thousands(s.totals.days)),
              if (s.totals.skips > 0) row('Puladas', thousands(s.totals.skips)),
              const SizedBox(height: 6),
              line,
              const SizedBox(height: 6),
              row('TOTAL', '${minutesOf(s.totals.seconds)} min', bold: true),
              const SizedBox(height: 10),
              Text('obrigado pela audiência!', style: _small(ink, 11)),
            ],
          ),
        ),
      ),
    );
  }
}

/// O cartão de resumo, o mais compartilhável (como o do Wrapped).
class RecapSummaryCard extends StatelessWidget {
  const RecapSummaryCard({super.key, required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final s = recap.summary;
    final artist = s.topArtists.isEmpty ? null : s.topArtists.first;
    final head = _small(
      RecapPalette.ink,
      12,
    ).copyWith(fontWeight: FontWeight.w800);
    Widget list(String title, List<String> items) => Expanded(
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: head),
          const SizedBox(height: 4),
          for (final (i, x) in items.take(5).indexed)
            Text(
              '${i + 1} $x',
              style: _mid(RecapPalette.ink, 14),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
    return _Frame(
      recap: recap,
      background: RecapPalette.green,
      foreground: RecapPalette.ink,
      child: StaggerColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (artist != null)
            Center(
              child: _Art(
                url: artist.imageUrl,
                seed: artist.name,
                title: artist.name,
                size: 210,
                radius: 20,
              ),
            ),
          const SizedBox(height: 22),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              list('Top artistas', [for (final a in s.topArtists) a.name]),
              const SizedBox(width: 12),
              list('Top músicas', [for (final t in s.topTracks) t.track.title]),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Minutos ouvidos', style: head),
                    Text(
                      minutesOf(s.totals.seconds),
                      style: _big(RecapPalette.ink, 34),
                    ),
                  ],
                ),
              ),
              if (s.topGenres.isNotEmpty)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Gênero', style: head),
                      Text(
                        genreLabel(s.topGenres.first.name),
                        style: _big(RecapPalette.ink, 30),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
