import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_error.dart';
import '../api/api_dio.dart';
import '../models/insights.dart';

/// Um período (dias inteiros, [to] incluído) com filtros.
class InsightQuery {
  const InsightQuery({
    required this.from,
    required this.to,
    this.playlistId,
    this.artist,
    this.album,
  });

  final DateTime from;
  final DateTime to;
  final String? playlistId;
  final String? artist;
  final String? album;

  bool get filtered => playlistId != null || artist != null || album != null;

  InsightQuery copyWith({
    DateTime? from,
    DateTime? to,
    String? Function()? playlistId,
    String? Function()? artist,
    String? Function()? album,
  }) => InsightQuery(
    from: from ?? this.from,
    to: to ?? this.to,
    playlistId: playlistId != null ? playlistId() : this.playlistId,
    artist: artist != null ? artist() : this.artist,
    album: album != null ? album() : this.album,
  );

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Map<String, dynamic> params(String tz) => {
    'from': _day(from),
    'to': _day(to),
    'tz': tz,
    'playlist_id': ?playlistId,
    'artist': ?artist,
    'album': ?album,
  };

  @override
  bool operator ==(Object other) =>
      other is InsightQuery &&
      _day(other.from) == _day(from) &&
      _day(other.to) == _day(to) &&
      other.playlistId == playlistId &&
      other.artist == artist &&
      other.album == album;

  @override
  int get hashCode =>
      Object.hash(_day(from), _day(to), playlistId, artist, album);
}

abstract interface class InsightsRepository {
  /// Lançam [ApiException].
  Future<InsightSummary> period(InsightQuery query);

  Future<List<RecapInfo>> recaps();

  Future<Recap> recap(int year, {int? month});

  /// Retrospectiva da casa (o servidor todo).
  Future<Recap> household(int year, {int? month});

  /// Cria a playlist "Top 100" do período; devolve (id, nome).
  Future<({String id, String name})> createTopPlaylist(int year, {int? month});
}

/// Fuso do aparelho no formato IANA. O Dart só dá a abreviação
/// ("-03"), então usa o mapa das mais comuns e cai em São Paulo.
String deviceTimeZone() {
  final offset = DateTime.now().timeZoneOffset.inMinutes;
  return switch (offset) {
    0 => 'UTC',
    -180 => 'America/Sao_Paulo',
    -240 => 'America/Manaus',
    -300 => 'America/Rio_Branco',
    -120 => 'America/Noronha',
    60 => 'Europe/Lisbon',
    120 => 'Europe/Berlin',
    _ => 'America/Sao_Paulo',
  };
}

class HttpInsightsRepository implements InsightsRepository {
  HttpInsightsRepository(this._dio, {String? tz})
    : _tz = tz ?? deviceTimeZone();

  final Dio _dio;
  final String _tz;

  Future<T> _call<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  @override
  Future<InsightSummary> period(InsightQuery query) => _call(() async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/me/statistics',
      queryParameters: query.params(_tz),
    );
    return InsightSummary.fromJson(r.data!);
  });

  @override
  Future<List<RecapInfo>> recaps() => _call(() async {
    final r = await _dio.get<List<dynamic>>(
      '/api/me/recaps',
      queryParameters: {'tz': _tz},
    );
    return [
      for (final e in r.data!) RecapInfo.fromJson(e as Map<String, dynamic>),
    ];
  });

  String _path(String base, int year, int? month) =>
      month == null ? '$base/$year' : '$base/$year/$month';

  @override
  Future<Recap> recap(int year, {int? month}) => _call(() async {
    final r = await _dio.get<Map<String, dynamic>>(
      _path('/api/me/recap', year, month),
      queryParameters: {'tz': _tz},
    );
    return Recap.fromJson(r.data!);
  });

  @override
  Future<Recap> household(int year, {int? month}) => _call(() async {
    final r = await _dio.get<Map<String, dynamic>>(
      _path('/api/server/recap', year, month),
      queryParameters: {'tz': _tz},
    );
    return Recap.fromJson(r.data!);
  });

  @override
  Future<({String id, String name})> createTopPlaylist(
    int year, {
    int? month,
  }) => _call(() async {
    final r = await _dio.post<Map<String, dynamic>>(
      '/api/me/recap/$year/playlist',
      queryParameters: {'tz': _tz, 'month': ?month},
    );
    return (id: r.data!['id'] as String, name: r.data!['name'] as String);
  });
}

/// Em memória (testes e a prévia).
class FakeInsightsRepository implements InsightsRepository {
  FakeInsightsRepository({
    this.summary,
    this.recapValue,
    this.available = const [],
  });

  InsightSummary? summary;
  Recap? recapValue;
  List<RecapInfo> available;
  final queries = <InsightQuery>[];
  final createdPlaylists = <String>[];

  @override
  Future<InsightSummary> period(InsightQuery query) async {
    queries.add(query);
    return summary ??
        InsightSummary(
          start: query.from,
          end: query.to,
          totals: const Totals(),
        );
  }

  @override
  Future<List<RecapInfo>> recaps() async => available;

  @override
  Future<Recap> recap(int year, {int? month}) async {
    final r = recapValue;
    if (r == null) throw const ApiException(ApiErrorKind.naoEncontrado);
    return r;
  }

  @override
  Future<Recap> household(int year, {int? month}) => recap(year, month: month);

  @override
  Future<({String id, String name})> createTopPlaylist(
    int year, {
    int? month,
  }) async {
    final name = 'Top 100 de $year';
    createdPlaylists.add(name);
    return (id: 'top-$year', name: name);
  }
}

final insightsRepositoryProvider = Provider<InsightsRepository>(
  (ref) => HttpInsightsRepository(ref.watch(apiDioProvider)),
);
