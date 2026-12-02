import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/key_value_store.dart';
import '../../data/models/insights.dart';
import '../../data/repositories/insights_repository.dart';
import '../auth/session.dart';
import '../player/player_texts.dart';

/// Estatísticas de um período (com filtros).
final insightsProvider = FutureProvider.autoDispose
    .family<InsightSummary, InsightQuery>(
      (ref, query) => ref.read(insightsRepositoryProvider).period(query),
    );

/// Retrospectivas disponíveis (mais nova primeiro).
final recapsProvider = FutureProvider.autoDispose<List<RecapInfo>>((ref) {
  if (!ref.watch(sessionProvider.select((s) => s.canUseServer))) {
    return const [];
  }
  return ref.read(insightsRepositoryProvider).recaps();
});

/// Uma retrospectiva: (ano, mês ou nulo, da casa?).
final recapProvider = FutureProvider.autoDispose
    .family<Recap, ({int year, int? month, bool household})>((ref, key) {
      final repo = ref.read(insightsRepositoryProvider);
      return key.household
          ? repo.household(key.year, month: key.month)
          : repo.recap(key.year, month: key.month);
    });

/// Retrospectivas já vistas (o banner do Início só mostra a nova).
final seenRecapsProvider = NotifierProvider<SeenRecaps, Set<String>>(
  SeenRecaps.new,
);

class SeenRecaps extends Notifier<Set<String>> {
  static const _key = 'recaps.seen';

  @override
  Set<String> build() {
    _load();
    return const {};
  }

  Future<void> _load() async {
    final raw = await ref.read(keyValueStoreProvider).read(_key);
    if (raw != null && ref.mounted) state = raw.split(',').toSet();
  }

  Future<void> markSeen(String key) async {
    state = {...state, key};
    await ref.read(keyValueStoreProvider).write(_key, state.join(','));
  }
}

/// Imagem de capa/foto: relativa ao servidor (capa de playlist) ou absoluta.
ImageProvider? insightImage(WidgetRef ref, String? url) {
  if (url == null || url.isEmpty) return null;
  if (url.startsWith('/')) {
    final server = ref.read(sessionProvider).server ?? '';
    return imageFor('$server$url');
  }
  return imageFor(url);
}

/// Períodos prontos da tela de estatísticas.
enum PeriodPreset { thisMonth, lastMonth, thisYear, lastYear, all }

InsightQuery queryFor(PeriodPreset p, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  return switch (p) {
    PeriodPreset.thisMonth => InsightQuery(
      from: DateTime(now.year, now.month),
      to: today,
    ),
    PeriodPreset.lastMonth => InsightQuery(
      from: DateTime(now.year, now.month - 1),
      to: DateTime(now.year, now.month, 0),
    ),
    PeriodPreset.thisYear => InsightQuery(from: DateTime(now.year), to: today),
    PeriodPreset.lastYear => InsightQuery(
      from: DateTime(now.year - 1),
      to: DateTime(now.year - 1, 12, 31),
    ),
    PeriodPreset.all => InsightQuery(from: DateTime(2020), to: today),
  };
}

/// Um ano inteiro.
InsightQuery yearQuery(int year) =>
    InsightQuery(from: DateTime(year), to: DateTime(year, 12, 31));
