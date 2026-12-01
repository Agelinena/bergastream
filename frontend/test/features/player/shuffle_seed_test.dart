import 'package:bergastream/features/player/play_queue.dart';
import 'package:bergastream/features/player/shuffle_seed.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fake_player.dart';

void main() {
  List<String> titles(Iterable<QueueItem> items) => [
    for (final i in items) i.track.title,
  ];

  group('ordem pela seed', () {
    final ids = [for (var i = 0; i < 50; i++) 'm$i'];
    String key(String s) => s;

    test('a mesma seed dá a mesma ordem; outra seed, outra ordem', () {
      const seed = '0123456789abcdef';
      expect(
        ShuffleSeed.order(ids, seed, key),
        ShuffleSeed.order(ids, seed, key),
      );
      expect(
        ShuffleSeed.order(ids, 'fedcba9876543210', key),
        isNot(ShuffleSeed.order(ids, seed, key)),
      );
      expect(ShuffleSeed.order(ids, seed, key), isNot(ids));
    });

    test('música nova entra no meio sem mexer na ordem das outras', () {
      const seed = 'a1b2c3d4e5f60718';
      final before = ShuffleSeed.order(ids, seed, key);
      final after = ShuffleSeed.order([...ids, 'nova'], seed, key);
      expect([
        for (final s in after)
          if (s != 'nova') s,
      ], before);
      final removed = ShuffleSeed.order(ids.skip(1), seed, key);
      expect(removed, [
        for (final s in before)
          if (s != 'm0') s,
      ]);
    });

    test('a mesma música duas vezes: as duas cópias têm lugar', () {
      final out = ShuffleSeed.order(['a', 'b', 'a'], 'ffffffffffffffff', key);
      expect(out..sort(), ['a', 'a', 'b']);
    });

    test('playlist de 400: o começo varia de verdade entre seeds', () {
      final big = [for (var i = 0; i < 400; i++) 'm$i'];
      final counts = <String, int>{};
      for (var run = 0; run < 1000; run++) {
        for (final s in ShuffleSeed.order(
          big,
          ShuffleSeed.random(),
          key,
        ).take(10)) {
          counts[s] = (counts[s] ?? 0) + 1;
        }
      }
      // Uniforme: 10 vagas × 1000 / 400 = 25 por música.
      expect(counts.length, greaterThan(395), reason: 'quase todas aparecem');
      final max = counts.values.reduce((a, b) => a > b ? a : b);
      expect(max, lessThan(60), reason: 'nenhuma domina o começo');
    });

    test('seed: 16 hex, código para mostrar em blocos', () {
      final seed = ShuffleSeed.random();
      expect(ShuffleSeed.isValid(seed), isTrue);
      expect(ShuffleSeed.display('7f3a9c2104bed518'), '7F3A-9C21-04BE-D518');
      expect(ShuffleSeed.isValid('XYZ'), isFalse);
    });
  });

  group('fila no modo seed', () {
    final tracks = [for (var i = 0; i < 12; i++) song('M$i')];

    test('tocar de novo com a mesma seed refaz a mesma sequência', () {
      const seed = '00112233aabbccdd';
      final a = PlayQueue();
      final first = a.playShuffled(tracks, seed: seed);
      final b = PlayQueue();
      final again = b.playShuffled(tracks, seed: seed);
      expect(again.track.title, first.track.title);
      expect(titles(b.upNext), titles(a.upNext));
      expect(a.seed, seed);
      expect(a.shuffle, isTrue);
    });

    test('cada volta do "repetir tudo" tem uma seed nova', () {
      final q = PlayQueue()..repeat = PlayerRepeat.tudo;
      q.playShuffled(tracks);
      final firstSeed = q.seed;
      for (var i = 0; i < tracks.length; i++) {
        q.next(ended: true);
      }
      expect(q.seed, isNot(firstSeed));
      expect(q.upNext.length + 1, tracks.length, reason: 'a lista inteira');
    });

    test('ligar o aleatório sorteia seed nova; desligar some a seed', () {
      final q = PlayQueue()..playList(tracks, 0);
      expect(q.seed, isNull);
      q.setShuffle(true);
      final s1 = q.seed;
      expect(s1, isNotNull);
      q
        ..setShuffle(false)
        ..setShuffle(true);
      expect(q.seed, isNot(s1));
    });

    test('a seed volta com a fila guardada', () {
      final q = PlayQueue()..playShuffled(tracks, seed: '0f0f0f0f0f0f0f0f');
      final restored = PlayQueue()..restore(q.toJson());
      expect(restored.seed, '0f0f0f0f0f0f0f0f');
      expect(titles(restored.upNext), titles(q.upNext));
    });

    test('"sua fila" não é da lista embaralhada', () {
      final q = PlayQueue()..playShuffled(tracks);
      final added = q.add(song('Extra'));
      expect(q.fromSource(q.current!), isTrue);
      expect(q.fromSource(added), isFalse);
    });
  });
}
