import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'models.dart';
import 'transcoding.dart';
import '../../l10n/l10n.dart';

const _apiVersion = '1.16.1';
const clientName = 'Puffer';

class SubsonicException implements Exception {
  const SubsonicException(this.code, this.message);

  final int code;
  final String message;

  @override
  String toString() => 'SubsonicException($code): $message';
}

/// Connection details for one server. The password is never stored: either an OpenSubsonic API key or a salted token is kept.
class ServerCredentials {
  const ServerCredentials({
    required this.baseUrl,
    required this.username,
    this.token,
    this.salt,
    this.apiKey,
    this.localUrl,
  });

  /// Builds credentials from a password, with a fresh random salt.
  factory ServerCredentials.fromPassword({
    required String baseUrl,
    required String username,
    required String password,
  }) {
    final random = Random.secure();
    final salt = List.generate(
      12,
      (_) => random.nextInt(36).toRadixString(36),
    ).join();
    final token = md5.convert(utf8.encode(password + salt)).toString();
    return ServerCredentials(
      baseUrl: normaliseBaseUrl(baseUrl),
      username: username,
      token: token,
      salt: salt,
    );
  }

  final String baseUrl;
  final String username;
  final String? token;
  final String? salt;
  final String? apiKey;

  /// An address of the same server on the home network, used instead of [baseUrl] when it answers.
  final String? localUrl;

  Map<String, String> get authParams => apiKey != null
      ? {'apiKey': apiKey!}
      : {'u': username, 't': token!, 's': salt!};

  Map<String, String> toJson() => {
    'baseUrl': baseUrl,
    'username': username,
    'token': ?token,
    'salt': ?salt,
    'apiKey': ?apiKey,
    'localUrl': ?localUrl,
  };

  factory ServerCredentials.fromJson(Map<String, dynamic> json) =>
      ServerCredentials(
        baseUrl: json['baseUrl'] as String,
        username: json['username'] as String,
        token: json['token'] as String?,
        salt: json['salt'] as String?,
        apiKey: json['apiKey'] as String?,
        localUrl: json['localUrl'] as String?,
      );
}

String normaliseBaseUrl(String url) {
  var result = url.trim();
  if (!result.startsWith(RegExp('https?://'))) result = 'https://$result';
  while (result.endsWith('/')) {
    result = result.substring(0, result.length - 1);
  }
  return result;
}

/// Whether [extensions] include `octoFiesta`, which the octo-fiesta proxy reports.
bool reportsOctoFiesta(Set<String> extensions) =>
    extensions.contains('octoFiesta');

class SubsonicClient {
  SubsonicClient(this.credentials, {http.Client? httpClient, String? baseUrl})
    : _http = httpClient ?? http.Client(),
      baseUrl = baseUrl ?? credentials.baseUrl;

  final ServerCredentials credentials;
  final http.Client _http;

  /// The address requests go to: [ServerCredentials.baseUrl], or the local address while it answers.
  String baseUrl;

  /// OpenSubsonic extension names reported by the server, filled by [loadExtensions].
  Set<String> extensions = const {};
  Future<Set<String>>? _extensionsLoading;

  Uri _uri(
    String endpoint, [
    Map<String, Object?> params = const {},
    bool signed = true,
  ]) {
    final query = <String, dynamic>{
      if (signed) ...credentials.authParams,
      'v': _apiVersion,
      'c': clientName,
      'f': 'json',
    };
    params.forEach((key, value) {
      if (value == null) return;
      query[key] = value is Iterable
          ? value.map((e) => '$e').toList()
          : '$value';
    });
    return Uri.parse('$baseUrl/rest/$endpoint').replace(queryParameters: query);
  }

  Future<Json> _get(
    String endpoint, [
    Map<String, Object?> params = const {},
    Duration timeout = const Duration(seconds: 20),
  ]) async {
    final response = await _http.get(_uri(endpoint, params)).timeout(timeout);
    return _body(response, endpoint);
  }

  /// The `subsonic-response` of [response], or the error it reports. Some servers send an authentication error with HTTP 401, so the error inside the body comes first.
  Json _body(http.Response response, String endpoint) {
    Json? body;
    try {
      body =
          (jsonDecode(utf8.decode(response.bodyBytes))
                  as Json)['subsonic-response']
              as Json?;
    } on Object {
      body = null;
    }
    if (body == null && response.statusCode != 200) {
      throw SubsonicException(
        response.statusCode,
        switch (response.statusCode) {
          401 || 403 => l10n.httpSomethingFrontServerSuch(
            response.statusCode,
            endpoint,
          ),
          _ => l10n.http(response.statusCode, endpoint),
        },
      );
    }
    if (body == null) throw SubsonicException(0, l10n.notSubsonicServer);
    if (body['status'] != 'ok') {
      final error = body['error'] as Json? ?? const {};
      throw SubsonicException(
        error['code'] as int? ?? 0,
        error['message'] as String? ?? l10n.unknownError,
      );
    }
    return body;
  }

  /// Asks the server whether this client plays [mediaId] as it is or needs it transcoded, given [client]. Requires the OpenSubsonic `transcoding` extension; the endpoint takes POST only.
  Future<TranscodeDecision> getTranscodeDecision(
    String mediaId,
    ClientInfo client,
  ) async {
    final response = await _http
        .post(
          _uri('getTranscodeDecision', {
            'mediaId': mediaId,
            'mediaType': 'song',
          }),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode(client.toJson()),
        )
        .timeout(const Duration(seconds: 20));
    final body = _body(response, 'getTranscodeDecision');
    return TranscodeDecision(body['transcodeDecision'] as Json? ?? const {});
  }

  /// The transcoded stream of [mediaId] that a `getTranscodeDecision` answer with [transcodeParams] describes, starting [offset] into the song.
  Uri transcodeStreamUri(
    String mediaId,
    String transcodeParams, {
    Duration? offset,
  }) => _uri('getTranscodeStream', {
    'mediaId': mediaId,
    'mediaType': 'song',
    // The server escaped it already; decoding first keeps it from being escaped twice.
    'transcodeParams': Uri.decodeQueryComponent(transcodeParams),
    'offset': offset?.inSeconds,
  });

  Future<void> ping({Duration timeout = const Duration(seconds: 20)}) async {
    await _get('ping', const {}, timeout);
  }

  /// What the server reports about itself, and how long it took to answer.
  Future<ServerInfo> serverInfo() async {
    final watch = Stopwatch()..start();
    final body = await _get('ping');
    watch.stop();
    return ServerInfo(body, watch.elapsed);
  }

  /// Whether [ServerCredentials.username] is an administrator of the server, from the `adminRole` of `getUser`.
  Future<bool> isAdmin() async {
    final body = await _get('getUser', {'username': credentials.username});
    return (body['user'] as Json?)?['adminRole'] == true;
  }

  /// The lyrics of a song, or null when the server has none. Requires the `songLyrics` extension.
  Future<Lyrics?> getLyricsBySongId(String id) async {
    final body = await _get('getLyricsBySongId', {'id': id});
    return Lyrics.pick(body['lyricsList']);
  }

  Future<ScanStatus> getScanStatus() async =>
      ScanStatus(await _get('getScanStatus'));

  /// Starts a scan of the music folders. Most servers allow it only for administrators.
  Future<ScanStatus> startScan() async => ScanStatus(await _get('startScan'));

  /// Requests the extensions of the server once, and returns the same request on later calls. It tries again after each of [retryDelays] when the server does not answer. Never throws: a server that stays silent has none.
  Future<Set<String>> loadExtensions({
    List<Duration> retryDelays = const [
      Duration(seconds: 2),
      Duration(seconds: 10),
      Duration(seconds: 30),
    ],
  }) => _extensionsLoading ??= _loadExtensions(retryDelays);

  Future<Set<String>> _loadExtensions(List<Duration> retryDelays) async {
    for (var attempt = 0; ; attempt++) {
      try {
        final body = await _get('getOpenSubsonicExtensions');
        extensions = jsonList(body['openSubsonicExtensions'])
            .map((e) => e['name'] as String)
            .toSet();
        return extensions;
      } on SubsonicException {
        // The server answered without the endpoint: it is not an OpenSubsonic server.
        extensions = const {};
        return extensions;
      } on Exception {
        if (attempt >= retryDelays.length) return extensions;
        await Future<void>.delayed(retryDelays[attempt]);
      }
    }
  }

  Future<List<Artist>> getArtists() async {
    final body = await _get('getArtists');
    final indexes = jsonList((body['artists'] as Json?)?['index']);
    return [
      for (final index in indexes) ...jsonList(index['artist']).map(Artist.new),
    ];
  }

  Future<Artist> getArtist(String id) async =>
      Artist((await _get('getArtist', {'id': id}))['artist'] as Json);

  Future<ArtistInfo> getArtistInfo(String id) async => ArtistInfo(
    (await _get('getArtistInfo2', {'id': id}))['artistInfo2'] as Json? ??
        const {},
  );

  Future<Album> getAlbum(String id) async =>
      Album((await _get('getAlbum', {'id': id}))['album'] as Json);

  Future<Track> getSong(String id) async =>
      Track((await _get('getSong', {'id': id}))['song'] as Json);

  /// [type] is one of `newest`, `recent`, `frequent`, `random`, `alphabeticalByName`, `alphabeticalByArtist`, `starred`.
  /// [genre] goes with the type `byGenre`, [fromYear] and [toYear] with `byYear`.
  Future<List<Album>> getAlbumList(
    String type, {
    int size = 50,
    int offset = 0,
    String? genre,
    int? fromYear,
    int? toYear,
  }) async {
    final body = await _get('getAlbumList2', {
      'type': type,
      'size': size,
      'offset': offset,
      'genre': genre,
      'fromYear': fromYear,
      'toYear': toYear,
    });
    return jsonList((body['albumList2'] as Json?)?['album'])
        .map(Album.new)
        .toList();
  }

  Future<List<Genre>> getGenres() async {
    final body = await _get('getGenres');
    return jsonList((body['genres'] as Json?)?['genre'])
        .map(Genre.new)
        .toList();
  }

  Future<List<Playlist>> getPlaylists() async {
    final body = await _get('getPlaylists');
    return jsonList((body['playlists'] as Json?)?['playlist'])
        .map(Playlist.new)
        .toList();
  }

  Future<Playlist> getPlaylist(String id) async =>
      Playlist((await _get('getPlaylist', {'id': id}))['playlist'] as Json);

  /// Creates a playlist, or replaces the songs of [playlistId] with [songIds] in that order.
  Future<void> createPlaylist({
    String? name,
    String? playlistId,
    List<String> songIds = const [],
  }) async {
    await _send('createPlaylist', {
      'name': name,
      'playlistId': playlistId,
      'songId': songIds,
    });
  }

  Future<void> updatePlaylist(
    String id, {
    String? name,
    String? comment,
    bool? isPublic,
    List<String> songIdsToAdd = const [],
    List<int> songIndexesToRemove = const [],
  }) async {
    await _send('updatePlaylist', {
      'playlistId': id,
      'name': name,
      'comment': comment,
      'public': isPublic,
      'songIdToAdd': songIdsToAdd,
      'songIndexToRemove': songIndexesToRemove,
    });
  }

  /// A request that may carry thousands of song IDs. With the OpenSubsonic `formPost` extension the parameters go in a form body, so a long playlist does not exceed the URL length a server or proxy accepts; otherwise they go in the URL.
  Future<Json> _send(String endpoint, Map<String, Object?> params) async {
    if (!await supports('formPost')) return _get(endpoint, params);
    final response = await _http
        .post(
          Uri.parse('$baseUrl/rest/$endpoint'),
          headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
          body: _uri(endpoint, params).query,
        )
        .timeout(const Duration(seconds: 20));
    return _body(response, endpoint);
  }

  Future<void> deletePlaylist(String id) async {
    await _get('deletePlaylist', {'id': id});
  }

  /// Searches artists, albums and songs, [count] of each unless a count of its own is given.
  Future<SearchResult> search(
    String query, {
    int count = 20,
    int? artistCount,
    int? albumCount,
    int? songCount,
  }) async {
    final body = await _get('search3', {
      'query': query,
      'artistCount': artistCount ?? count,
      'albumCount': albumCount ?? count,
      'songCount': songCount ?? count,
    });
    final result = body['searchResult3'] as Json? ?? const {};
    return SearchResult(
      artists: jsonList(result['artist']).map(Artist.new).toList(),
      albums: jsonList(result['album']).map(Album.new).toList(),
      tracks: jsonList(result['song']).map(Track.new).toList(),
    );
  }

  /// Up to [size] random songs, of [genre] and released from [fromYear] to [toYear] when given.
  Future<List<Track>> getRandomSongs({
    int size = 50,
    String? genre,
    int? fromYear,
    int? toYear,
  }) async {
    final body = await _get('getRandomSongs', {
      'size': size,
      'genre': ?genre,
      'fromYear': ?fromYear,
      'toYear': ?toYear,
    });
    return jsonList((body['randomSongs'] as Json?)?['song'])
        .map(Track.new)
        .toList();
  }

  Future<Starred> getStarred() async {
    final body = await _get('getStarred2');
    final result = body['starred2'] as Json? ?? const {};
    return Starred(
      artists: jsonList(result['artist']).map(Artist.new).toList(),
      albums: jsonList(result['album']).map(Album.new).toList(),
      tracks: jsonList(result['song']).map(Track.new).toList(),
    );
  }

  /// Songs similar to the song, album or artist [id]. Navidrome fills it from its agents, such as the AudioMuse-AI plugin.
  Future<List<Track>> getSimilarSongs(String id, {int count = 50}) async {
    final body = await _get('getSimilarSongs', {'id': id, 'count': count});
    return jsonList((body['similarSongs'] as Json?)?['song'])
        .map(Track.new)
        .toList();
  }

  /// Songs similar to an artist (ID3), used for artist radio.
  Future<List<Track>> getSimilarSongs2(
    String artistId, {
    int count = 50,
  }) async {
    final body = await _get('getSimilarSongs2', {
      'id': artistId,
      'count': count,
    });
    return jsonList((body['similarSongs2'] as Json?)?['song'])
        .map(Track.new)
        .toList();
  }

  /// Songs that sound like [id], most similar first. Requires the OpenSubsonic `sonicSimilarity` extension.
  Future<List<Track>> getSonicSimilarTracks(String id, {int count = 50}) async {
    final body = await _get('getSonicSimilarTracks', {
      'id': id,
      'count': count,
    });
    return [
      for (final match in jsonList(body['sonicMatch']))
        Track(match['entry'] as Json),
    ];
  }

  /// The most played songs of the artist [artistId], most played first. Requires the OpenSubsonic `topSongsByArtistId` extension, which lets `id` stand in for the artist name.
  Future<List<Track>> getTopSongs(String artistId, {int count = 10}) async {
    final body = await _get('getTopSongs', {'id': artistId, 'count': count});
    return jsonList((body['topSongs'] as Json?)?['song'])
        .map(Track.new)
        .toList();
  }

  /// Whether the server reports the OpenSubsonic extension [name], after the extensions requested by [loadExtensions] have arrived.
  Future<bool> supports(String name) async {
    await _extensionsLoading;
    return extensions.contains(name);
  }

  /// Loudness of [id] in [samples] equal time slices, each from 0 to 255 relative to the loudest slice. Requires the `songWaveform` extension.
  Future<List<int>> getWaveform(String id, {int samples = 200}) async {
    final body = await _get('getWaveform', {'id': id, 'samples': samples});
    final peaks = (body['waveform'] as Json?)?['peaks'] as List?;
    return [for (final peak in peaks ?? const []) (peak as num).toInt()];
  }

  Future<void> star({
    String? trackId,
    String? albumId,
    String? artistId,
  }) async {
    await _get('star', {
      'id': trackId,
      'albumId': albumId,
      'artistId': artistId,
    });
  }

  Future<void> unstar({
    String? trackId,
    String? albumId,
    String? artistId,
  }) async {
    await _get('unstar', {
      'id': trackId,
      'albumId': albumId,
      'artistId': artistId,
    });
  }

  /// Rates a song, album or artist from 1 to 5 stars; 0 removes the rating.
  Future<void> setRating(String id, int rating) async {
    await _get('setRating', {'id': id, 'rating': rating});
  }

  /// Tells the server that [id] plays now, when [submission] is false, or that it was played, when true. [time] is when listening began, and defaults to now.
  Future<void> scrobble(
    String id, {
    required bool submission,
    DateTime? time,
  }) async {
    await _get('scrobble', {
      'id': id,
      'submission': submission,
      'time': (time ?? DateTime.now()).millisecondsSinceEpoch,
    });
  }

  /// Tells the server that the song [id] is in [state] (`starting`, `playing`, `paused` or `stopped`) at [position]. Requires the OpenSubsonic `playbackReport` extension. With [ignoreScrobble], the server shows the state but counts no play, which [scrobble] reports.
  Future<void> reportPlayback(
    String id, {
    required String state,
    required Duration position,
    bool ignoreScrobble = false,
  }) async {
    await _get('reportPlayback', {
      'mediaId': id,
      'mediaType': 'song',
      'positionMs': position.inMilliseconds,
      'state': state,
      if (ignoreScrobble) 'ignoreScrobble': true,
    });
  }

  /// Reports several plays in one request, each with the time listening began.
  Future<void> scrobblePlays(List<(String id, DateTime time)> plays) async {
    await _get('scrobble', {
      'id': [for (final p in plays) p.$1],
      'time': [for (final p in plays) p.$2.millisecondsSinceEpoch],
      'submission': true,
    });
  }

  /// Streaming URL. [format] and [maxBitRate] request server-side transcoding. With [offset], the transcoded stream starts at that point of the song, which needs the `transcodeOffset` extension and a transcoded stream.
  Uri streamUri(
    String id, {
    String? format,
    int? maxBitRate,
    Duration? offset,
  }) => _uri('stream', {
    'id': id,
    'format': format,
    'maxBitRate': maxBitRate,
    'timeOffset': offset?.inSeconds,
  });

  bool get hasTranscodeOffset => extensions.contains('transcodeOffset');

  bool get hasTranscoding => extensions.contains('transcoding');

  /// Original file when no transcoding is requested, otherwise the transcoded stream.
  Uri downloadUri(String id, {String? format, int? maxBitRate}) =>
      format == null && maxBitRate == null
      ? _uri('download', {'id': id})
      : streamUri(id, format: format, maxBitRate: maxBitRate);

  Uri coverArtUri(String id, {int? size}) =>
      _uri('getCoverArt', {'id': id, 'size': size});

  /// [coverArtUri] without the credentials, for caches that store the URL. A request to it fails until the credentials are added, as the artwork cache does when it sends it.
  Uri unsignedCoverArtUri(String id, {int? size}) =>
      _uri('getCoverArt', {'id': id, 'size': size}, false);

  void close() => _http.close();
}

/// The fields of a `ping` response that describe the server.
class ServerInfo {
  const ServerInfo(this.json, this.responseTime);

  final Json json;
  final Duration responseTime;

  String get apiVersion => json['version'] as String? ?? '';
  bool get openSubsonic => json['openSubsonic'] == true;

  /// The server software and its version, such as "navidrome 0.53.3". OpenSubsonic servers report it; others do not.
  String? get server => [
    json['type'] as String?,
    json['serverVersion'] as String?,
  ].nonNulls.join(' ').nullIfEmpty;
}

/// The library scan state of a `getScanStatus` or `startScan` response.
class ScanStatus {
  const ScanStatus(this.response);

  final Json response;

  Json get _status => response['scanStatus'] as Json? ?? const {};

  bool get scanning => _status['scanning'] == true;

  /// The number of songs found, so far while scanning.
  int? get count => (_status['count'] as num?)?.toInt();

  /// When the last scan finished. Navidrome and other OpenSubsonic servers report it.
  DateTime? get lastScan =>
      DateTime.tryParse(_status['lastScan'] as String? ?? '')?.toLocal();
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}
