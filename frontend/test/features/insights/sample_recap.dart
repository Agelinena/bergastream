import 'package:bergastream/data/models/insights.dart';

/// Retrospectiva de exemplo, no formato JSON do servidor (testes).
Map<String, dynamic> sampleRecapJson({String kind = 'year', int? listeners}) {
  Map<String, dynamic> track(int i) => {
    'provider': 'deezer',
    'external_id': 't$i',
    'title': 'Música $i',
    'artist': 'Artista $i',
    'album': 'Álbum $i',
    'duration_seconds': 200,
    'cover_url': null,
    'release_year': 1990 + i,
    'plays': 50 - i,
    'seconds': (50 - i) * 200,
  };
  Map<String, dynamic> artist(int i) => {
    'name': 'Artista $i',
    'image_url': null,
    'plays': 90 - i,
    'seconds': (90 - i) * 200,
  };
  return {
    'kind': kind,
    'year': 2026,
    'month': kind == 'year' ? null : 11,
    'title': kind == 'year' ? 'Seu 2026' : 'Novembro de 2026',
    'final': false,
    'summary': {
      'start': '2026-01-01T03:00:00Z',
      'end': '2027-01-01T03:00:00Z',
      'totals': {
        'plays': 4281,
        'seconds': 1004520,
        'estimated': false,
        'tracks': 1123,
        'artists': 402,
        'albums': 517,
        'days': 318,
        'skips': 611,
      },
      'previous': {'plays': 3602, 'seconds': 812300},
      'top_tracks': [for (var i = 0; i < 12; i++) track(i)],
      'top_artists': [for (var i = 0; i < 10; i++) artist(i)],
      'top_albums': [
        for (var i = 0; i < 5; i++)
          {
            'title': 'Álbum $i',
            'artist': 'Artista $i',
            'plays': 30 - i,
            'seconds': 6000,
          },
      ],
      'top_playlists': [
        {'id': 'p1', 'name': 'Estrada', 'plays': 610, 'seconds': 140000},
      ],
      'top_genres': [
        {'name': 'mpb', 'plays': 1500, 'share': 0.31},
        {'name': 'indie', 'plays': 900, 'share': 0.19},
      ],
      'by_month': [
        for (var m = 1; m <= 11; m++)
          {
            'key': '2026-${m.toString().padLeft(2, '0')}',
            'plays': 300,
            'seconds': 80000,
          },
      ],
      'by_weekday': [
        for (var d = 1; d <= 7; d++)
          {'key': '$d', 'plays': 500, 'seconds': 120000},
      ],
      'by_hour': [
        for (var h = 0; h < 24; h++)
          {'key': '$h', 'plays': 100, 'seconds': 20000 + h},
      ],
      'biggest_day': {'key': '2026-03-14', 'plays': 96, 'seconds': 19800},
      'first': {'track': track(3), 'played_at': '2026-01-01T03:12:00Z'},
      'discoveries': [artist(7), artist(8)],
      'discoveries_count': 143,
      'decades': {
        'buckets': [
          {'key': '1990s', 'plays': 900, 'seconds': 1},
          {'key': '2000s', 'plays': 300, 'seconds': 1},
        ],
        'median_year': 1998,
        'coverage': 0.93,
      },
      'streak_days': 41,
    },
    'race': [
      for (var m = 1; m <= 3; m++)
        {
          'month': '2026-0$m',
          'ranking': [
            for (var i = 0; i < 5; i++)
              {'name': 'Artista $i', 'plays': 10 * m - i},
          ],
        },
    ],
    'time_machine': [
      {'year': 2025, 'plays': 3602, 'seconds': 812300, 'top_artist': artist(1)},
      {
        'year': 2026,
        'plays': 4281,
        'seconds': 1004520,
        'top_artist': artist(0),
      },
    ],
    'listener': {
      'kind': 'explorador',
      'top5_share': 0.28,
      'discovery_share': 0.42,
      'genres': 5,
      'peak_hour': 21,
      'night_share': 0.22,
    },
    'fans': [
      {'artist': 'Artista 0', 'rank': 1, 'listeners': 4, 'plays': 261},
    ],
    'twin': {
      'name': 'Marina',
      'similarity': 0.82,
      'shared': ['Artista 0', 'Artista 2'],
    },
    'listeners': listeners,
  };
}

Recap sampleRecap({String kind = 'year'}) =>
    Recap.fromJson(sampleRecapJson(kind: kind));
