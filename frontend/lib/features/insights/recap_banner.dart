import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/theme/berga_text.dart';
import 'insights_providers.dart';
import 'recap/recap_slides.dart';

/// Início: avisa quando sai uma retrospectiva que a pessoa ainda não viu
/// (a anual em dezembro, a mensal no dia 1º).
class RecapBanner extends ConsumerWidget {
  const RecapBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recaps = ref.watch(recapsProvider).value;
    final seen = ref.watch(seenRecapsProvider);
    final fresh = recaps?.where((r) => !seen.contains(r.key)).firstOrNull;
    if (fresh == null) return const SizedBox.shrink();
    final year = fresh.isYear;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () =>
            context.push(AppRoutes.recap(fresh.year, month: fresh.month)),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: year
                  ? const [RecapPalette.orange, RecapPalette.amber]
                  : const [RecapPalette.green, Color(0xFF9BE8B4)],
            ),
          ),
          child: Row(
            children: [
              const Icon(Icons.auto_awesome, color: RecapPalette.ink, size: 30),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      year
                          ? 'Sua retrospectiva de ${fresh.year} chegou'
                          : 'Seu ${fresh.title.toLowerCase()} em música',
                      style: BergaText.h2.copyWith(
                        color: RecapPalette.ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Artistas, músicas, minutos e muito mais. Toque para ver.',
                      style: BergaText.secondary.copyWith(
                        color: RecapPalette.ink,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: RecapPalette.ink),
            ],
          ),
        ),
      ),
    );
  }
}
