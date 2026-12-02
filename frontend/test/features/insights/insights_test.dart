import 'package:bergastream/app/routes.dart';
import 'package:bergastream/core/storage/key_value_store.dart';
import 'package:bergastream/core/theme/berga_theme.dart';
import 'package:bergastream/data/models/insights.dart';
import 'package:bergastream/data/repositories/insights_repository.dart';
import 'package:bergastream/features/insights/insights_format.dart';
import 'package:bergastream/features/insights/recap/recap_screen.dart';
import 'package:bergastream/features/insights/recap/recap_slides.dart';
import 'package:bergastream/features/insights/recap/recap_soundtrack.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../app_harness.dart';
import '../../fake_player.dart';
import 'sample_recap.dart';

void main() {
  test('lê a retrospectiva do servidor', () {
    final r = sampleRecap();
    expect(r.isYear, isTrue);
    expect(r.summary.totals.minutes, 16742);
    expect(r.summary.topTracks.first.track.title, 'Música 0');
    expect(r.summary.topTracks.first.releaseYear, 1990);
    expect(r.summary.first!.track.title, 'Música 3');
    expect(r.race.last.ranking.first, (name: 'Artista 0', plays: 30));
    expect(r.listener!.kind, 'explorador');
    expect(r.twin!.shared, ['Artista 0', 'Artista 2']);
    expect(r.timeMachine.first.topArtist!.name, 'Artista 1');
  });

  test('números e textos em pt-BR', () {
    expect(thousands(1004520), '1.004.520');
    expect(minutesOf(1004520), '16.742');
    expect(hoursAndMinutes(19800), '5 h 30 min');
    expect(dayLabel('2026-03-14'), '14 de março');
    expect(deltaLabel(1200, 1000), '+20% que o período anterior');
    expect(deltaLabel(800, 1000), '−20% que o período anterior');
    expect(genreLabel('electronic'), 'eletrônica');
  });

  test('anual tem todas as telas; mensal sem as que são só do ano', () {
    final year = [for (final s in buildSlides(sampleRecap())) s.id];
    expect(
      year,
      containsAll([
        'intro',
        'tempo',
        'artista',
        'corrida',
        'quiz',
        'musica',
        'ouvinte',
        'decadas',
        'fas',
        'gemeo',
        'tempo-maquina',
        'recibo',
        'resumo',
      ]),
    );
    final month = [
      for (final s in buildSlides(sampleRecap(kind: 'month'))) s.id,
    ];
    expect(month, isNot(contains('quiz')));
    expect(month.last, 'resumo');
  });

  Future<void> pumpSlide(WidgetTester tester, Widget slide) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: BergaTheme.dark,
          home: Material(child: slide),
        ),
      ),
    );
  }

  testWidgets('cada tela cabe no quadro 9:16 sem estourar', (tester) async {
    for (final s in buildSlides(sampleRecap())) {
      await pumpSlide(tester, s.builder());
      expect(tester.takeException(), isNull, reason: 'tela ${s.id}');
    }
  });

  testWidgets('quiz: tocar mostra a resposta', (tester) async {
    final quiz = buildSlides(sampleRecap()).firstWhere((s) => s.id == 'quiz');
    expect(quiz.interactive, isTrue);
    await pumpSlide(tester, quiz.builder());
    await tester.tap(find.text('Música 0'));
    await tester.pump();
    expect(find.textContaining('Acertou!'), findsOneWidget);
  });

  testWidgets('stories: toque avança e o fim mostra as ações', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          keyValueStoreProvider.overrideWithValue(MemoryKeyValueStore()),
        ],
        child: MaterialApp(
          theme: BergaTheme.dark,
          home: Scaffold(
            body: RecapStories(
              recap: sampleRecap(kind: 'month'),
              autoplay: false,
              music: false,
            ),
          ),
        ),
      ),
    );
    final total = buildSlides(sampleRecap(kind: 'month')).length;
    for (var i = 0; i < total - 1; i++) {
      await tester.tapAt(const Offset(350, 450));
      await tester.pump();
    }
    expect(find.text('Compartilhar resumo'), findsOneWidget);
    expect(find.text('Criar playlist Top 100'), findsOneWidget);
    await tester.tapAt(const Offset(30, 450));
    await tester.pump();
    expect(
      find.text('Compartilhar resumo'),
      findsNothing,
      reason: 'voltou uma tela',
    );
  });

  testWidgets('estatísticas: períodos e filtro por artista', (tester) async {
    final repo = FakeInsightsRepository(
      summary: sampleRecap().summary,
      available: [
        const RecapInfo(
          kind: 'year',
          year: 2026,
          title: 'Seu 2026',
          isFinal: false,
        ),
      ],
    );
    await pumpBergastream(
      tester,
      insights: repo,
      initialLocation: AppRoutes.insights,
      size: const Size(400, 3000),
    );
    await tester.pumpAndSettle();
    expect(find.text('Estatísticas'), findsOneWidget);
    expect(find.text('16.742'), findsOneWidget);
    expect(
      find.text('Até agora'),
      findsOneWidget,
      reason: 'retrospectiva disponível',
    );
    await tester.tap(find.text('Artista 0').first);
    await tester.pumpAndSettle();
    expect(repo.queries.last.artist, 'Artista 0');
    expect(find.textContaining('Artista: Artista 0'), findsOneWidget);
    await tester.tap(find.text('Mês passado'));
    await tester.pumpAndSettle();
    expect(repo.queries.last.artist, 'Artista 0', reason: 'o filtro continua');
  });

  testWidgets('quiz: dá para voltar à tela anterior', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          keyValueStoreProvider.overrideWithValue(MemoryKeyValueStore()),
        ],
        child: MaterialApp(
          theme: BergaTheme.dark,
          home: Scaffold(
            body: RecapStories(
              recap: sampleRecap(),
              autoplay: false,
              music: false,
            ),
          ),
        ),
      ),
    );
    final ids = [for (final s in buildSlides(sampleRecap())) s.id];
    for (var i = 0; i < ids.indexOf('quiz'); i++) {
      await tester.tapAt(const Offset(350, 450));
      for (var f = 0; f < 4; f++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }
    expect(find.text('Qual foi a sua música do ano?'), findsOneWidget);
    await tester.tapAt(const Offset(20, 450));
    for (var f = 0; f < 4; f++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Qual foi a sua música do ano?'), findsNothing);
    expect(find.text('A corrida do ano'), findsOneWidget, reason: 'voltou');
  });

  test('a música de cada tela', () {
    final r = sampleRecap();
    expect(trackForSlide('musica', r)!.title, 'Música 0');
    expect(trackForSlide('primeira', r)!.title, 'Música 3');
    expect(trackForSlide('artista', r)!.artist, 'Artista 0');
    expect(trackForSlide('quiz', r), isNull, reason: 'não entrega a resposta');
    expect(
      trackForSlide('decadas', r)!.title,
      'Música 0',
      reason: 'a mais antiga',
    );
  });

  test(
    'trilha: trecho no meio, mesma música continua, silêncio no quiz',
    () async {
      final engine = FakeAudioEngine();
      final repo = FakePlaybackRepository();
      final sound = RecapSoundtrack(repo, () => engine);
      final r = sampleRecap();
      await sound.play(trackForSlide('artista', r));
      expect(engine.urls, hasLength(1));
      expect(engine.log, contains('seek 70'), reason: '35% de 200 s');
      expect(engine.playing, isTrue);
      await sound.play(trackForSlide('artistas', r));
      expect(engine.urls, hasLength(1), reason: 'a mesma música segue');
      await sound.play(trackForSlide('musica', r));
      await sound.play(null);
      expect(engine.playing, isFalse);
      sound.prefetch([trackForSlide('recibo', r)]);
      await pumpEventQueue();
      expect(repo.prefetched, contains('Música 6'));
      await sound.dispose();
    },
  );
}
