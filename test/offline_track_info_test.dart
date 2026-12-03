import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:puffer/data/db/database.dart';
import 'package:puffer/data/repositories/library_repository.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/data/subsonic/subsonic_client.dart';

const _lyrics = {
  'lyricsList': {
    'structuredLyrics': [
      {
        'lang': 'eng',
        'synced': false,
        'line': [
          {'value': 'Words'},
        ],
      },
    ],
  },
};

Map<String, dynamic> _song(String id, {int? rating}) => {
  'id': id,
  'title': 'Song $id',
  'albumId': 'al-1',
  'userRating': ?rating,
};

void main() {
  late AppDatabase db;
  late List<Uri> requests;
  var online = true;

  LibraryRepository repository({Set<String> extensions = const {}}) {
    final client = SubsonicClient(
      const ServerCredentials(
        baseUrl: 'http://navidrome',
        username: 'u',
        token: 't',
        salt: 's',
      ),
      httpClient: MockClient((request) async {
        requests.add(request.url);
        final endpoint = request.url.pathSegments.last;
        final id = request.url.queryParameters['id'];
        return http.Response(
          jsonEncode({
            'subsonic-response': {
              'status': 'ok',
              'version': '1.16.1',
              if (endpoint == 'getLyricsBySongId' && id == 's1') ..._lyrics,
              if (endpoint == 'getLyricsBySongId' && id != 's1')
                'lyricsList': {'structuredLyrics': <Object>[]},
            },
          }),
          200,
        );
      }),
    )..extensions = extensions;
    return LibraryRepository(client, db, isOffline: () => !online);
  }

  Future<void> put(String kind, String id, Object json) => db
      .into(db.cachedItems)
      .insert(
        CachedItemsCompanion.insert(
          kind: kind,
          id: id,
          json: jsonEncode(json),
          updatedAt: DateTime(2026),
        ),
      );

  Future<Object?> cached(String kind, String id) async {
    final row = await (db.select(
      db.cachedItems,
    )..where((t) => t.kind.equals(kind) & t.id.equals(id))).getSingle();
    return jsonDecode(row.json);
  }

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    requests = [];
    online = true;
  });
  tearDown(() => db.close());

  group('lyrics of downloads', () {
    test('are stored once per song, and show offline, also for a song without lyrics', () async {
      final repo = repository(extensions: {'songLyrics'});
      await repo.storeLyrics(['s1', 's2']);
      await repo.storeLyrics(['s1', 's2']);
      expect(
        requests.where((u) => u.path.endsWith('getLyricsBySongId')),
        hasLength(2),
      );
      online = false;
      expect((await repo.lyrics('s1'))?.lines.single.text, 'Words');
      expect(await repo.lyrics('s2'), isNull);
    });

    test('are not asked of a server without the extension', () async {
      await repository().storeLyrics(['s1']);
      expect(requests, isEmpty);
    });

    test('stay when the cache is refreshed', () async {
      final repo = repository(extensions: {'songLyrics'});
      await db
          .into(db.trackFiles)
          .insert(
            TrackFilesCompanion.insert(
              trackId: 's1',
              status: FileStatus.complete,
              createdAt: DateTime(2026),
            ),
          );
      await put('track', 's1', _song('s1'));
      await repo.storeLyrics(['s1']);
      await put('lyrics', 'other', const <String, dynamic>{});
      await repo.refreshCache();
      online = false;
      expect((await repo.lyrics('s1'))?.lines.single.text, 'Words');
      expect(
        await (db.select(
          db.cachedItems,
        )..where((t) => t.kind.equals('lyrics'))).get(),
        hasLength(1),
      );
    });
  });

  group('a rating', () {
    test(
      'goes into every cached copy of the song, and the mix keeps its date',
      () async {
        await put('track', 's1', _song('s1'));
        await put('album', 'al-1', {
          'id': 'al-1',
          'song': [_song('s1'), _song('s2', rating: 2)],
        });
        await put('playlist', 'p1', {
          'id': 'p1',
          'entry': [_song('s1')],
        });
        await put('mix', 'daily', [_song('s1')]);
        await put('list', 'starredSongs', [_song('s1')]);
        // An album that shares the ID of the song is no song.
        await put('album', 's1', {'id': 's1', 'name': 'Album'});

        await repository().setRating('s1', 4);

        expect(Track((await cached('track', 's1'))! as Json).rating, 4);
        final album = Album((await cached('album', 'al-1'))! as Json);
        expect(album.songs.map((t) => t.rating), [4, 2]);
        final playlist = Playlist((await cached('playlist', 'p1'))! as Json);
        expect(playlist.entries.single.rating, 4);
        for (final (kind, id) in [('mix', 'daily'), ('list', 'starredSongs')]) {
          final list = jsonList(await cached(kind, id));
          expect(Track(list.single).rating, 4);
        }
        expect(await cached('album', 's1'), {'id': 's1', 'name': 'Album'});
        expect(
          (await repository().storedMix(
            'daily',
            const Duration(days: 9999),
          ))?.single.rating,
          4,
        );
        final mix = await (db.select(
          db.cachedItems,
        )..where((t) => t.kind.equals('mix'))).getSingle();
        expect(mix.updatedAt, DateTime(2026));
        expect(
          requests.single.path,
          endsWith('setRating'),
          reason: 'the rating reaches the server',
        );
      },
    );

    test('of 0 removes the rating from the cache', () async {
      await put('track', 's1', _song('s1', rating: 3));
      await repository().setRating('s1', 0);
      expect(Track((await cached('track', 's1'))! as Json).rating, 0);
    });
  });

  test('a heart goes into the cached song and album', () async {
    await put('track', 's1', _song('s1'));
    await put('album', 'al-1', {
      'id': 'al-1',
      'song': [_song('s1')],
    });
    final repo = repository();
    await repo.setStarred(starred: true, trackId: 's1');
    await repo.setStarred(starred: true, albumId: 'al-1');
    expect(Track((await cached('track', 's1'))! as Json).starred, isTrue);
    final album = Album((await cached('album', 'al-1'))! as Json);
    expect(album.starred, isTrue);
    expect(album.songs.single.starred, isTrue);

    await repo.setStarred(starred: false, trackId: 's1');
    expect(Track((await cached('track', 's1'))! as Json).starred, isFalse);
  });
}
