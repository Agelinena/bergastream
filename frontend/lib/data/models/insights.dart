import 'search_result.dart';

/// Estatísticas de um período e retrospectivas (/api/me/statistics,
/// /api/me/recap). Espelha app/stats no servidor.

int _int(Object? v) => (v as num?)?.toInt() ?? 0;
double _dbl(Object? v) => (v as num?)?.toDouble() ?? 0;
List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) f) => [
  for (final e in v as List? ?? const []) f(e as Map<String, dynamic>),
];

class Totals {
  const Totals({
    this.plays = 0,
    this.seconds = 0,
    this.estimated = false,
    this.tracks = 0,
    this.artists = 0,
    this.albums = 0,
    this.days = 0,
    this.skips = 0,
  });

  factory Totals.fromJson(Map<String, dynamic> j) => Totals(
    plays: _int(j['plays']),
    seconds: _int(j['seconds']),
    estimated: j['estimated'] as bool? ?? false,
    tracks: _int(j['tracks']),
    artists: _int(j['artists']),
    albums: _int(j['albums']),
    days: _int(j['days']),
    skips: _int(j['skips']),
  );

  final int plays;
  final int seconds;
  final bool estimated;
  final int tracks;
  final int artists;
  final int albums;
  final int days;
  final int skips;

  int get minutes => seconds ~/ 60;
}

class TopTrack {
  const TopTrack({
    required this.track,
    this.plays = 0,
    this.seconds = 0,
    this.releaseYear,
  });

  factory TopTrack.fromJson(Map<String, dynamic> j) => TopTrack(
    track: SearchResult.fromJson(j),
    plays: _int(j['plays']),
    seconds: _int(j['seconds']),
    releaseYear: (j['release_year'] as num?)?.toInt(),
  );

  final SearchResult track;
  final int plays;
  final int seconds;
  final int? releaseYear;
}

class TopArtist {
  const TopArtist({
    required this.name,
    this.imageUrl,
    this.plays = 0,
    this.seconds = 0,
  });

  factory TopArtist.fromJson(Map<String, dynamic> j) => TopArtist(
    name: j['name'] as String,
    imageUrl: j['image_url'] as String?,
    plays: _int(j['plays']),
    seconds: _int(j['seconds']),
  );

  final String name;
  final String? imageUrl;
  final int plays;
  final int seconds;
}

class TopAlbum {
  const TopAlbum({
    required this.title,
    required this.artist,
    this.coverUrl,
    this.plays = 0,
    this.seconds = 0,
  });

  factory TopAlbum.fromJson(Map<String, dynamic> j) => TopAlbum(
    title: j['title'] as String,
    artist: j['artist'] as String,
    coverUrl: j['cover_url'] as String?,
    plays: _int(j['plays']),
    seconds: _int(j['seconds']),
  );

  final String title;
  final String artist;
  final String? coverUrl;
  final int plays;
  final int seconds;
}

class TopPlaylist {
  const TopPlaylist({
    required this.id,
    required this.name,
    this.coverUrl,
    this.plays = 0,
    this.seconds = 0,
  });

  factory TopPlaylist.fromJson(Map<String, dynamic> j) => TopPlaylist(
    id: j['id'] as String,
    name: j['name'] as String,
    coverUrl: j['cover_url'] as String?,
    plays: _int(j['plays']),
    seconds: _int(j['seconds']),
  );

  final String id;
  final String name;
  final String? coverUrl;
  final int plays;
  final int seconds;
}

class TopGenre {
  const TopGenre({required this.name, this.plays = 0, this.share = 0});

  factory TopGenre.fromJson(Map<String, dynamic> j) => TopGenre(
    name: j['name'] as String,
    plays: _int(j['plays']),
    share: _dbl(j['share']),
  );

  final String name;
  final int plays;
  final double share;
}

class Bucket {
  const Bucket({required this.key, this.plays = 0, this.seconds = 0});

  factory Bucket.fromJson(Map<String, dynamic> j) => Bucket(
    key: '${j['key']}',
    plays: _int(j['plays']),
    seconds: _int(j['seconds']),
  );

  final String key;
  final int plays;
  final int seconds;
}

class Decades {
  const Decades({this.buckets = const [], this.medianYear, this.coverage = 0});

  factory Decades.fromJson(Map<String, dynamic>? j) => j == null
      ? const Decades()
      : Decades(
          buckets: _list(j['buckets'], Bucket.fromJson),
          medianYear: (j['median_year'] as num?)?.toInt(),
          coverage: _dbl(j['coverage']),
        );

  final List<Bucket> buckets;
  final int? medianYear;
  final double coverage;
}

class InsightSummary {
  const InsightSummary({
    required this.start,
    required this.end,
    required this.totals,
    this.previous,
    this.topTracks = const [],
    this.topArtists = const [],
    this.topAlbums = const [],
    this.topPlaylists = const [],
    this.topGenres = const [],
    this.byMonth = const [],
    this.byWeekday = const [],
    this.byHour = const [],
    this.biggestDay,
    this.first,
    this.firstAt,
    this.discoveries = const [],
    this.discoveriesCount = 0,
    this.decades = const Decades(),
    this.streakDays = 0,
  });

  factory InsightSummary.fromJson(Map<String, dynamic> j) {
    final first = j['first'] as Map<String, dynamic>?;
    return InsightSummary(
      start: DateTime.parse(j['start'] as String),
      end: DateTime.parse(j['end'] as String),
      totals: Totals.fromJson(j['totals'] as Map<String, dynamic>),
      previous: j['previous'] == null
          ? null
          : Totals.fromJson(j['previous'] as Map<String, dynamic>),
      topTracks: _list(j['top_tracks'], TopTrack.fromJson),
      topArtists: _list(j['top_artists'], TopArtist.fromJson),
      topAlbums: _list(j['top_albums'], TopAlbum.fromJson),
      topPlaylists: _list(j['top_playlists'], TopPlaylist.fromJson),
      topGenres: _list(j['top_genres'], TopGenre.fromJson),
      byMonth: _list(j['by_month'], Bucket.fromJson),
      byWeekday: _list(j['by_weekday'], Bucket.fromJson),
      byHour: _list(j['by_hour'], Bucket.fromJson),
      biggestDay: j['biggest_day'] == null
          ? null
          : Bucket.fromJson(j['biggest_day'] as Map<String, dynamic>),
      first: first == null
          ? null
          : TopTrack.fromJson(first['track'] as Map<String, dynamic>),
      firstAt: first == null
          ? null
          : DateTime.parse(first['played_at'] as String),
      discoveries: _list(j['discoveries'], TopArtist.fromJson),
      discoveriesCount: _int(j['discoveries_count']),
      decades: Decades.fromJson(j['decades'] as Map<String, dynamic>?),
      streakDays: _int(j['streak_days']),
    );
  }

  final DateTime start;
  final DateTime end;
  final Totals totals;
  final Totals? previous;
  final List<TopTrack> topTracks;
  final List<TopArtist> topArtists;
  final List<TopAlbum> topAlbums;
  final List<TopPlaylist> topPlaylists;
  final List<TopGenre> topGenres;
  final List<Bucket> byMonth;
  final List<Bucket> byWeekday;
  final List<Bucket> byHour;
  final Bucket? biggestDay;
  final TopTrack? first;
  final DateTime? firstAt;
  final List<TopArtist> discoveries;
  final int discoveriesCount;
  final Decades decades;
  final int streakDays;
}

/// Uma retrospectiva disponível (lista).
class RecapInfo {
  const RecapInfo({
    required this.kind,
    required this.year,
    this.month,
    required this.title,
    this.isFinal = true,
  });

  factory RecapInfo.fromJson(Map<String, dynamic> j) => RecapInfo(
    kind: j['kind'] as String,
    year: _int(j['year']),
    month: (j['month'] as num?)?.toInt(),
    title: j['title'] as String,
    isFinal: j['final'] as bool? ?? true,
  );

  final String kind;
  final int year;
  final int? month;
  final String title;
  final bool isFinal;

  bool get isYear => kind == 'year';

  /// Identifica a retrospectiva ("2026" ou "2026-11").
  String get key =>
      month == null ? '$year' : '$year-${month.toString().padLeft(2, '0')}';
}

class RaceStep {
  const RaceStep({required this.month, required this.ranking});

  factory RaceStep.fromJson(Map<String, dynamic> j) => RaceStep(
    month: j['month'] as String,
    ranking: [
      for (final e in j['ranking'] as List? ?? const [])
        (
          name: (e as Map<String, dynamic>)['name'] as String,
          plays: _int(e['plays']),
        ),
    ],
  );

  final String month;
  final List<({String name, int plays})> ranking;
}

class YearAtGlance {
  const YearAtGlance({
    required this.year,
    this.plays = 0,
    this.seconds = 0,
    this.topArtist,
    this.topTrack,
  });

  factory YearAtGlance.fromJson(Map<String, dynamic> j) => YearAtGlance(
    year: _int(j['year']),
    plays: _int(j['plays']),
    seconds: _int(j['seconds']),
    topArtist: j['top_artist'] == null
        ? null
        : TopArtist.fromJson(j['top_artist'] as Map<String, dynamic>),
    topTrack: j['top_track'] == null
        ? null
        : TopTrack.fromJson(j['top_track'] as Map<String, dynamic>),
  );

  final int year;
  final int plays;
  final int seconds;
  final TopArtist? topArtist;
  final TopTrack? topTrack;
}

class ListenerType {
  const ListenerType({
    required this.kind,
    this.top5Share = 0,
    this.discoveryShare = 0,
    this.genres = 0,
    this.peakHour,
    this.nightShare = 0,
  });

  factory ListenerType.fromJson(Map<String, dynamic> j) => ListenerType(
    kind: j['kind'] as String,
    top5Share: _dbl(j['top5_share']),
    discoveryShare: _dbl(j['discovery_share']),
    genres: _int(j['genres']),
    peakHour: (j['peak_hour'] as num?)?.toInt(),
    nightShare: _dbl(j['night_share']),
  );

  /// fiel | explorador | ecletico | maratonista | notivago | madrugador
  final String kind;
  final double top5Share;
  final double discoveryShare;
  final int genres;
  final int? peakHour;
  final double nightShare;
}

class FanRank {
  const FanRank({
    required this.artist,
    this.imageUrl,
    required this.rank,
    required this.listeners,
    this.plays = 0,
  });

  factory FanRank.fromJson(Map<String, dynamic> j) => FanRank(
    artist: j['artist'] as String,
    imageUrl: j['image_url'] as String?,
    rank: _int(j['rank']),
    listeners: _int(j['listeners']),
    plays: _int(j['plays']),
  );

  final String artist;
  final String? imageUrl;
  final int rank;
  final int listeners;
  final int plays;
}

class Twin {
  const Twin({required this.name, this.similarity = 0, this.shared = const []});

  factory Twin.fromJson(Map<String, dynamic> j) => Twin(
    name: j['name'] as String,
    similarity: _dbl(j['similarity']),
    shared: [for (final s in j['shared'] as List? ?? const []) '$s'],
  );

  final String name;
  final double similarity;
  final List<String> shared;
}

class Recap {
  const Recap({
    required this.kind,
    required this.year,
    this.month,
    required this.title,
    this.isFinal = true,
    required this.summary,
    this.race = const [],
    this.timeMachine = const [],
    this.listener,
    this.fans = const [],
    this.twin,
    this.listeners,
  });

  factory Recap.fromJson(Map<String, dynamic> j) => Recap(
    kind: j['kind'] as String,
    year: _int(j['year']),
    month: (j['month'] as num?)?.toInt(),
    title: j['title'] as String,
    isFinal: j['final'] as bool? ?? true,
    summary: InsightSummary.fromJson(j['summary'] as Map<String, dynamic>),
    race: _list(j['race'], RaceStep.fromJson),
    timeMachine: _list(j['time_machine'], YearAtGlance.fromJson),
    listener: j['listener'] == null
        ? null
        : ListenerType.fromJson(j['listener'] as Map<String, dynamic>),
    fans: _list(j['fans'], FanRank.fromJson),
    twin: j['twin'] == null
        ? null
        : Twin.fromJson(j['twin'] as Map<String, dynamic>),
    listeners: (j['listeners'] as num?)?.toInt(),
  );

  final String kind;
  final int year;
  final int? month;
  final String title;
  final bool isFinal;
  final InsightSummary summary;
  final List<RaceStep> race;
  final List<YearAtGlance> timeMachine;
  final ListenerType? listener;
  final List<FanRank> fans;
  final Twin? twin;

  /// Só na retrospectiva da casa.
  final int? listeners;

  bool get isYear => kind == 'year';
  bool get isHousehold => listeners != null;
}
