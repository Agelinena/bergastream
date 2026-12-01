import 'dart:convert';

import 'package:bergastream/app/routes.dart';
import 'package:bergastream/core/platform/app_platform.dart';
import 'package:bergastream/core/storage/key_value_store.dart';
import 'package:bergastream/data/repositories/shuffle_seed_repository.dart';
import 'package:bergastream/features/auth/session.dart';
import 'package:bergastream/features/player/player_controller.dart';
import 'package:bergastream/features/player/shuffle_seed.dart';
import 'package:bergastream/features/shuffle/shuffle_history.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../app_harness.dart';
import '../../fake_player.dart';

void main() {
  const origin = ShuffleOrigin.playlist('p1', 'Roadtrip');

  Map<String, dynamic> entry(
    String seed,
    int daysAgo, {
    bool favorite = false,
  }) {
    final at = DateTime.now().subtract(Duration(days: daysAgo));
    return SeedEntry(
      seed: seed,
      origin: origin,
      startedAt: at,
      lastUsedAt: at,
      favorite: favorite,
    ).toJson();
  }

  ProviderContainer local(MemoryKeyValueStore store, {SessionState? session}) {
    final c = ProviderContainer(
      overrides: [
        appPlatformProvider.overrideWithValue(const AppPlatform.app()),
        keyValueStoreProvider.overrideWithValue(store),
        initialSessionProvider.overrideWithValue(
          session ??
              const SessionState(
                status: SessionStatus.deslogado,
                localMode: true,
              ),
        ),
        shuffleSeedRepositoryProvider.overrideWithValue(
          FakeShuffleSeedRepository(failing: true),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('sem conta: some em 30 dias, menos as favoritas', () async {
    final store = MemoryKeyValueStore({
      'shuffle.seeds.local': jsonEncode([
        entry('aaaaaaaaaaaaaaaa', 2),
        entry('bbbbbbbbbbbbbbbb', 31),
        entry('cccccccccccccccc', 90, favorite: true),
      ]),
    });
    final c = local(store);
    c.read(shuffleHistoryProvider);
    await c.read(shuffleHistoryProvider.notifier).ready;
    expect(
      [for (final e in c.read(shuffleHistoryProvider)) e.seed],
      ['cccccccccccccccc', 'aaaaaaaaaaaaaaaa'],
      reason: 'favorita primeiro; a de 31 dias saiu',
    );
  });

  test('sem conta: o que tocou fica no aparelho', () async {
    final c = local(MemoryKeyValueStore());
    final history = c.read(shuffleHistoryProvider.notifier);
    await history.started('dddddddddddddddd', origin);
    await history.played('dddddddddddddddd', origin, song('A'));
    await history.played('dddddddddddddddd', origin, song('B'));
    final e = c.read(shuffleHistoryProvider).single;
    expect(e.plays, 2);
    expect(
      [for (final t in await history.tracksOf('dddddddddddddddd')) t.title],
      ['A', 'B'],
    );
  });

  testWidgets('Aleatórios recentes: tocar de novo usa a mesma seed', (
    tester,
  ) async {
    const seed = '0123456789abcdef';
    final seeds = FakeShuffleSeedRepository();
    await seeds.started(seed, origin);
    final container = await pumpBergastream(
      tester,
      initialLocation: AppRoutes.shuffleHistory,
      seeds: seeds,
      size: const Size(400, 1400),
    );
    await tester.pumpAndSettle();
    expect(find.text('Roadtrip'), findsOneWidget);
    expect(find.textContaining('0123-4567-89AB-CDEF'), findsOneWidget);
    await tester.tap(find.text('Roadtrip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tocar de novo'));
    await tester.pumpAndSettle();
    final state = container.read(playerProvider);
    expect(state.seed, seed);
    expect(state.context, 'Roadtrip');
    expect(state.playlistId, 'p1');
  });
}
