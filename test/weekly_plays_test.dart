import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:puffer/data/repositories/library_repository.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/features/home/mixes.dart';
import 'package:puffer/features/home/weekly_plays.dart';

class _Repo extends Mock implements LibraryRepository {}

Album _album(String id, String artist, int plays, {String? cover}) => Album({
  'id': id,
  'name': 'Album $id',
  'artist': artist,
  'artistId': artist.toLowerCase(),
  'playCount': plays,
  'coverArt': ?cover,
});

void main() {
  final monday = DateTime(2026, 11, 23, 9);
  DateTime day(int n) => monday.add(Duration(days: n));

  test('one snapshot a day, which keeps the counts first seen', () {
    var history = recordPlayCounts(const [], [_album('a', 'Ann', 3)], day(0));
    expect(history, hasLength(1));

    // Later the same day: a new count of a known album changes nothing.
    final same = recordPlayCounts(history, [_album('a', 'Ann', 5)], day(0));
    expect(identical(same, history), isTrue);

    // An album entering the lists joins the day's snapshot.
    history = recordPlayCounts(history, [
      _album('a', 'Ann', 5),
      _album('b', 'Bob', 1),
    ], day(0));
    expect(history.single.counts, {'a': 3, 'b': 1});

    history = recordPlayCounts(history, [_album('a', 'Ann', 6)], day(1));
    expect([for (final s in history) s.counts['a']], [3, 6]);
  });

  test('snapshots older than two weeks go', () {
    var history = recordPlayCounts(const [], [_album('a', 'Ann', 1)], day(0));
    history = recordPlayCounts(history, [_album('a', 'Ann', 2)], day(15));
    expect(history, hasLength(1));
    expect(history.single.counts['a'], 2);
  });

  test('the plays of the week count from a snapshot a week old', () {
    var history = <PlayCountSnapshot>[];
    history = recordPlayCounts(history, [_album('a', 'Ann', 10)], day(0));
    history = recordPlayCounts(history, [_album('a', 'Ann', 14)], day(3));
    history = recordPlayCounts(history, [
      _album('a', 'Ann', 20),
      // First seen today: no plays known yet.
      _album('b', 'Bob', 7),
    ], day(8));
    final albums = [_album('a', 'Ann', 22), _album('b', 'Bob', 9)];
    // Day 0 is more than a week before day 8; day 3 is within it.
    expect(weeklyPlays(albums, history, day(8)), {'a': 12, 'b': 2});
  });

  test('within the first week, plays count from the first snapshot', () {
    final history = recordPlayCounts(const [], [
      _album('a', 'Ann', 10),
    ], day(0));
    expect(weeklyPlays([_album('a', 'Ann', 13)], history, day(2)), {'a': 3});
    expect(weeklyPlays([_album('a', 'Ann', 10)], history, day(2)), isEmpty);
  });

  test(
    'artists rank by the plays of all their albums, with the album played most',
    () {
      final albums = [
        _album('a1', 'Ann', 0),
        _album('b1', 'Bob', 0),
        _album('a2', 'Ann', 0),
        _album('c1', 'Cat', 0),
      ];
      final ranked = weeklyArtists(albums, {
        'a1': 2,
        'a2': 3,
        'b1': 4,
        'c1': 5,
      });
      expect(
        [for (final a in ranked) (a.name, a.album.id)],
        [('Ann', 'a2'), ('Cat', 'c1'), ('Bob', 'b1')],
      );
      // Equal plays keep the order of the lists.
      final tied = weeklyArtists(albums, {'b1': 1, 'c1': 1});
      expect([for (final a in tied) a.name], ['Bob', 'Cat']);
    },
  );

  test(
    'the artists of the week come first, then those played most of all time',
    () {
      final history = recordPlayCounts(const [], [
        _album('a1', 'Ann', 50),
        _album('b1', 'Bob', 1),
      ], day(0));
      final mixes = suggestMixes(
        [_album('a1', 'Ann', 50), _album('b1', 'Bob', 4)],
        [_album('c1', 'Cat', 0)],
        history,
        day(7),
      );
      expect(
        [for (final m in mixes) (m.name, m.albumId)],
        [('Bob', 'b1'), ('Ann', 'a1'), ('Cat', 'c1')],
      );
    },
  );

  group('songs of a mix', () {
    const mix = MixSeed(kind: MixKind.song, id: 's', name: 'Song');
    final songs = [
      Track({'id': 's', 'title': 'S', 'coverArt': 'c1'}),
      Track({'id': 't', 'title': 'T', 'coverArt': 'c1'}),
      Track({'id': 'u', 'title': 'U', 'coverArt': 'c2'}),
    ];

    setUpAll(() => registerFallbackValue(Track({'id': 'f', 'title': 'F'})));

    test('are loaded once and stored for the week', () async {
      final repo = _Repo();
      when(() => repo.storedMix('song:s', mixLifetime))
          .thenAnswer((_) async => null);
      when(() => repo.track('s')).thenAnswer((_) async => songs.first);
      when(() => repo.instantMix(any())).thenAnswer((_) async => songs);
      when(() => repo.storeMix(any(), any())).thenAnswer((_) async {});
      expect(await mixSongs(repo, mix), songs);
      verify(() => repo.storeMix('song:s', songs)).called(1);

      when(() => repo.storedMix('song:s', mixLifetime))
          .thenAnswer((_) async => songs);
      expect(await mixSongs(repo, mix), songs);
      verify(() => repo.instantMix(any())).called(1);
    });

    test('an artist mix from another album is another mix', () {
      const a = MixSeed(
        kind: MixKind.artist,
        id: 'ann',
        name: 'Ann',
        albumId: '1',
      );
      const b = MixSeed(
        kind: MixKind.artist,
        id: 'ann',
        name: 'Ann',
        albumId: '2',
      );
      expect(a.key, b.key);
      expect(a == b, isFalse);
      expect(a.storeKey, 'artist:ann@1');
    });

    test('the collage takes the first four different covers', () {
      expect(mixCovers(songs), ['c1', 'c2']);
      final many = [
        for (var i = 0; i < 6; i++)
          Track({'id': '$i', 'title': '$i', 'coverArt': 'c$i'}),
      ];
      expect(mixCovers(many), ['c0', 'c1', 'c2', 'c3']);
    });
  });
}
