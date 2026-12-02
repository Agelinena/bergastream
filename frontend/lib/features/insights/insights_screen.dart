import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/network/api_error.dart';
import '../../core/platform/app_layout.dart';
import '../../core/theme/berga_colors.dart';
import '../../core/theme/berga_sizes.dart';
import '../../core/theme/berga_text.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models/insights.dart';
import '../../data/repositories/insights_repository.dart';
import '../player/player_controller.dart';
import '../player/player_texts.dart';
import '../player/track_menu.dart';
import 'charts.dart';
import 'insights_format.dart';
import 'insights_providers.dart';

/// Estatísticas: qualquer período (deste mês a "tudo"), com filtros por
/// playlist, artista e álbum, e as retrospectivas no topo.
class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({super.key, this.now});

  /// "Hoje" (testes).
  final DateTime? now;

  @override
  ConsumerState<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends ConsumerState<InsightsScreen> {
  late DateTime _now = widget.now ?? DateTime.now();
  late InsightQuery _query = queryFor(PeriodPreset.thisMonth, _now);
  String _label = 'Este mês';
  String? _playlistName;

  void _set(InsightQuery q, String label) => setState(() {
    _query = q;
    _label = label;
  });

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: _now,
      initialDateRange: DateTimeRange(start: _query.from, end: _query.to),
      helpText: 'Escolha o período',
    );
    if (picked == null) return;
    String d(DateTime x) => '${x.day}/${x.month}/${x.year}';
    _set(
      _query.copyWith(from: picked.start, to: picked.end),
      '${d(picked.start)} – ${d(picked.end)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = BergaColors.of(context);
    final mu = BergaText.secondary.copyWith(color: c.mu);
    final async = ref.watch(insightsProvider(_query));
    final recaps = ref.watch(recapsProvider).value ?? const <RecapInfo>[];
    final years = {
      for (final r in recaps)
        if (r.isYear) r.year,
    }.where((y) => y < _now.year - 1).toList()..sort((a, b) => b - a);
    final data = async.value;

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          color: c.gr,
          onRefresh: () async {
            _now = widget.now ?? DateTime.now();
            ref
              ..invalidate(recapsProvider)
              ..invalidate(insightsProvider(_query));
          },
          child: ListView(
            padding: AppLayout.screenPadding(context),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: GestureDetector(
                  onTap: () => context.canPop()
                      ? context.pop()
                      : context.go(AppRoutes.home),
                  child: Text('‹ Início', style: mu),
                ),
              ),
              const SizedBox(height: 10),
              const ScreenTitle('Estatísticas', bottom: 6),
              if (recaps.isNotEmpty) ...[
                _RecapShelf(recaps: recaps),
                const SizedBox(height: 8),
              ],
              Wrap(
                spacing: BergaSizes.chipGap,
                runSpacing: 8,
                children: [
                  for (final (preset, label) in [
                    (PeriodPreset.thisMonth, 'Este mês'),
                    (PeriodPreset.lastMonth, 'Mês passado'),
                    (PeriodPreset.thisYear, '${_now.year}'),
                    (PeriodPreset.lastYear, '${_now.year - 1}'),
                  ])
                    AppChip(
                      label: label,
                      active: _label == label,
                      onTap: () =>
                          _set(_keepFilters(queryFor(preset, _now)), label),
                    ),
                  for (final y in years)
                    AppChip(
                      label: '$y',
                      active: _label == '$y',
                      onTap: () => _set(_keepFilters(yearQuery(y)), '$y'),
                    ),
                  AppChip(
                    label: 'Tudo',
                    active: _label == 'Tudo',
                    onTap: () => _set(
                      _keepFilters(queryFor(PeriodPreset.all, _now)),
                      'Tudo',
                    ),
                  ),
                  AppChip(
                    label: 'Escolher…',
                    icon: Icons.date_range,
                    active: _label.contains('–'),
                    onTap: _pickRange,
                  ),
                ],
              ),
              if (_query.filtered) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: BergaSizes.chipGap,
                  runSpacing: 8,
                  children: [
                    if (_query.artist != null)
                      _FilterChip(
                        label: 'Artista: ${_query.artist}',
                        onClear: () => setState(
                          () => _query = _query.copyWith(artist: () => null),
                        ),
                      ),
                    if (_query.album != null)
                      _FilterChip(
                        label: 'Álbum: ${_query.album}',
                        onClear: () => setState(
                          () => _query = _query.copyWith(album: () => null),
                        ),
                      ),
                    if (_query.playlistId != null)
                      _FilterChip(
                        label: 'Playlist: ${_playlistName ?? ''}',
                        onClear: () => setState(
                          () =>
                              _query = _query.copyWith(playlistId: () => null),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              if (async.hasError && data == null)
                Text(
                  async.error is ApiException
                      ? (async.error! as ApiException).message
                      : 'Não deu para carregar as estatísticas.',
                  style: mu,
                ),
              if (data == null && !async.hasError)
                Text('Carregando…', style: mu),
              if (data != null) ..._content(context, data),
            ],
          ),
        ),
      ),
    );
  }

  InsightQuery _keepFilters(InsightQuery q) => q.copyWith(
    playlistId: () => _query.playlistId,
    artist: () => _query.artist,
    album: () => _query.album,
  );

  void _filterArtist(String name) =>
      setState(() => _query = _query.copyWith(artist: () => name));

  void _filterAlbum(String title) =>
      setState(() => _query = _query.copyWith(album: () => title));

  void _filterPlaylist(String id, String name) => setState(() {
    _playlistName = name;
    _query = _query.copyWith(playlistId: () => id);
  });

  List<Widget> _content(BuildContext context, InsightSummary s) {
    final c = BergaColors.of(context);
    final mu = BergaText.secondary.copyWith(color: c.mu);
    final t = s.totals;
    if (t.plays == 0) {
      return [
        Text(
          _query.filtered
              ? 'Nada com esse filtro nesse período.'
              : 'Nada tocou nesse período.',
          style: mu,
        ),
      ];
    }
    final delta = s.previous == null
        ? null
        : deltaLabel(t.seconds, s.previous!.seconds);
    final player = ref.read(playerProvider.notifier);
    final tracks = [for (final x in s.topTracks) x.track];
    final longPeriod = s.end.difference(s.start).inDays > 45;

    Widget stat(String value, String label) => SizedBox(
      width: 150,
      child: StatCard(value: value, label: label),
    );

    return [
      Wrap(
        spacing: BergaSizes.statGap,
        runSpacing: BergaSizes.statGap,
        children: [
          stat(
            minutesOf(t.seconds),
            t.estimated ? 'minutos (aprox.)' : 'minutos',
          ),
          stat(thousands(t.plays), 'reproduções'),
          stat(thousands(t.tracks), 'músicas diferentes'),
          stat(thousands(t.artists), 'artistas'),
          stat(thousands(t.days), 'dias com música'),
          if (s.streakDays > 1) stat('${s.streakDays}', 'dias seguidos'),
          if (s.discoveriesCount > 0)
            stat(thousands(s.discoveriesCount), 'artistas novos'),
          if (t.skips > 0) stat(thousands(t.skips), 'puladas'),
        ],
      ),
      if (delta != null) ...[
        const SizedBox(height: 8),
        Text('Tempo: $delta.', style: mu),
      ],
      if (s.biggestDay != null)
        Text(
          'Dia mais musical: ${dayLabel(s.biggestDay!.key)} '
          '(${hoursAndMinutes(s.biggestDay!.seconds)}).',
          style: mu,
        ),
      if (t.estimated)
        Text(
          'Antes da versão 0.10 o app não gravava o tempo exato: essas músicas '
          'contam a duração inteira.',
          style: mu.copyWith(fontSize: 12),
        ),
      if (longPeriod && s.byMonth.length > 1) ...[
        const SectionTitle('Por mês'),
        BarChart(
          bars: [
            for (final b in s.byMonth)
              (label: monthKeyShort(b.key), value: b.seconds.toDouble()),
          ],
          color: c.gr,
          muted: c.card,
          labelColor: c.mu,
        ),
      ],
      const SectionTitle('Dias da semana'),
      BarChart(
        bars: [
          for (var d = 1; d <= 7; d++)
            (
              label: weekdayShort[d - 1],
              value:
                  (s.byWeekday
                              .where((b) => b.key == '$d')
                              .firstOrNull
                              ?.seconds ??
                          0)
                      .toDouble(),
            ),
        ],
        color: c.ac,
        muted: c.card,
        labelColor: c.mu,
        height: 90,
      ),
      const SectionTitle('Hora do dia'),
      BarChart(
        bars: [
          for (var h = 0; h < 24; h++)
            (
              label: '${h}h',
              value:
                  (s.byHour.where((b) => b.key == '$h').firstOrNull?.seconds ??
                          0)
                      .toDouble(),
            ),
        ],
        color: c.gr,
        muted: c.card,
        labelColor: c.mu,
        height: 90,
        showEveryLabel: 6,
      ),
      if (s.topArtists.isNotEmpty) ...[
        const SectionTitle('Artistas'),
        HorizontalShelf(
          children: [
            for (final a in s.topArtists.take(20))
              ArtistCircle(
                id: a.name,
                name: a.name,
                image: insightImage(ref, a.imageUrl),
                onTap: () => _filterArtist(a.name),
              ),
          ],
        ),
        Text(
          'Toque num artista para filtrar.',
          style: mu.copyWith(fontSize: 12),
        ),
      ],
      if (tracks.isNotEmpty) ...[
        const SectionTitle('Músicas'),
        for (final (i, x) in s.topTracks.take(15).indexed)
          TrackRow(
            key: ValueKey('top-${x.track.id}'),
            id: x.track.id,
            title: '${i + 1}. ${x.track.title}',
            artist:
                '${x.track.artist} · ${thousands(x.plays)}× · ${hoursAndMinutes(x.seconds)}',
            cover: coverImage(x.track),
            onTap: () => player.playList(tracks, i, context: 'Estatísticas'),
            onMore: () => showTrackMenu(context, ref, x.track),
            onQueue: () => queueTrack(context, ref, x.track),
          ),
      ],
      if (s.topAlbums.isNotEmpty) ...[
        const SectionTitle('Álbuns'),
        HorizontalShelf(
          children: [
            for (final a in s.topAlbums.take(20))
              AlbumTile(
                id: '${a.artist}:${a.title}',
                title: a.title,
                image: insightImage(ref, a.coverUrl),
                onTap: () => _filterAlbum(a.title),
              ),
          ],
        ),
      ],
      if (s.topPlaylists.isNotEmpty) ...[
        const SectionTitle('Playlists'),
        for (final p in s.topPlaylists.take(8))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              p.name,
              style: BergaText.trackTitle.copyWith(color: c.tx),
            ),
            subtitle: Text('${thousands(p.plays)} reproduções', style: mu),
            trailing: const Icon(Icons.filter_alt_outlined),
            onTap: () => _filterPlaylist(p.id, p.name),
          ),
      ],
      if (s.topGenres.isNotEmpty) ...[
        const SectionTitle('Gêneros'),
        ShareBars(
          items: [
            for (final g in s.topGenres.take(8))
              (
                label: genreLabel(g.name),
                share: g.share,
                value: '${(g.share * 100).round()}%',
              ),
          ],
          color: c.gr,
          track: c.card,
          textColor: c.tx,
          valueColor: c.mu,
        ),
      ],
      if (s.decades.medianYear != null) ...[
        const SectionTitle('Décadas'),
        Text(
          'Sua música tem cara de ${s.decades.medianYear}. '
          '${musicalAgeLine(s.decades.medianYear!)}',
          style: mu,
        ),
        const SizedBox(height: 6),
        ShareBars(
          items: [
            for (final b in s.decades.buckets.reversed)
              (
                label: 'anos ${b.key.replaceAll('s', '')}',
                share: b.plays.toDouble(),
                value: thousands(b.plays),
              ),
          ],
          color: c.ac,
          track: c.card,
          textColor: c.tx,
          valueColor: c.mu,
        ),
        if (s.decades.coverage < 0.9)
          Text(
            'Ano conhecido de ${(s.decades.coverage * 100).round()}% das músicas '
            '(o servidor completa aos poucos).',
            style: mu.copyWith(fontSize: 12),
          ),
      ],
      if (s.discoveries.isNotEmpty) ...[
        const SectionTitle('Descobertas'),
        HorizontalShelf(
          children: [
            for (final a in s.discoveries)
              ArtistCircle(
                id: a.name,
                name: a.name,
                image: insightImage(ref, a.imageUrl),
                onTap: () => _filterArtist(a.name),
              ),
          ],
        ),
      ],
      if (s.first != null) ...[
        const SectionTitle('A primeira do período'),
        TrackRow(
          id: s.first!.track.id,
          title: s.first!.track.title,
          artist: s.first!.track.artist,
          cover: coverImage(s.first!.track),
          onTap: () =>
              player.playList([s.first!.track], 0, context: 'Estatísticas'),
          onMore: () => showTrackMenu(context, ref, s.first!.track),
        ),
      ],
      const SizedBox(height: 24),
    ];
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.onClear});

  final String label;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) =>
      AppChip(label: '$label  ✕', active: true, onTap: onClear);
}

/// Retrospectivas disponíveis: a anual em destaque, as mensais depois e a
/// da casa.
class _RecapShelf extends StatelessWidget {
  const _RecapShelf({required this.recaps});

  final List<RecapInfo> recaps;

  @override
  Widget build(BuildContext context) {
    final c = BergaColors.of(context);
    final latestYear = recaps.where((r) => r.isYear).firstOrNull;
    return SizedBox(
      height: 120,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final r in recaps.take(13))
            _RecapCard(
              title: r.isYear ? '${r.year}' : r.title,
              subtitle: r.isYear
                  ? (r.isFinal ? 'Retrospectiva do ano' : 'Até agora')
                  : 'Retrospectiva do mês',
              color: r.isYear ? c.ac : c.gr,
              onTap: () =>
                  context.push(AppRoutes.recap(r.year, month: r.month)),
            ),
          if (latestYear != null)
            _RecapCard(
              title: 'A casa',
              subtitle: '${latestYear.year} no servidor',
              color: const Color(0xFFFFB547),
              onTap: () => context.push(
                AppRoutes.recap(latestYear.year, household: true),
              ),
            ),
        ],
      ),
    );
  }
}

class _RecapCard extends StatelessWidget {
  const _RecapCard({
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 10),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 150,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.auto_awesome, color: Color(0xFF0B0B0A), size: 20),
            const Spacer(),
            Text(
              title,
              style: BergaText.h2.copyWith(
                color: const Color(0xFF0B0B0A),
                fontWeight: FontWeight.w800,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              subtitle,
              style: BergaText.secondary.copyWith(
                color: const Color(0xFF0B0B0A),
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
