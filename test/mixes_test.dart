import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:puffer/app/providers.dart';
import 'package:puffer/data/repositories/library_repository.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/features/home/home_page.dart';
import 'package:puffer/features/home/mixes.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends Mock implements LibraryRepository {}

Album _album(String id, String? artist, {String? artistId}) => Album({
  'id': id,
  'name': 'Album $id',
  'artist': ?artist,
  'artistId': ?artistId,
});

void main() {
  setUpAll(() => registerFallbackValue(Track({'id': 'f', 'title': 'F'})));

  test('one mix per artist, most played first, then played lately', () {
    final mixes = mixSeeds(
      [
        _album('a1', 'Ann', artistId: 'ann'),
        _album('a2', 'Ann', artistId: 'ann'),
      ],
      [
        _album('b1', 'Bob'),
        _album('c1', null),
        _album('a3', 'Ann', artistId: 'ann'),
      ],
    );
    expect(
      [for (final m in mixes) (m.name, m.albumId)],
      [('Ann', 'a1'), ('Bob', 'b1')],
    );
    expect(mixes.first.title, 'Mix based on Ann');
  });

  test(
    'a mix shows its artist, or its album when the artist has no picture',
    () {
      final mixes = mixSeeds(
        [
          Album({
            'id': 'a1',
            'artist': 'Ann',
            'artistId': 'ann',
            'coverArt': 'al-a1',
          }),
          Album({
            'id': 'b1',
            'artist': 'Bob',
            'artistId': 'bob',
            'coverArt': 'al-b1',
          }),
        ],
        const [],
        artistCovers: {'ann': 'ar-ann'},
      );
      expect([for (final m in mixes) m.coverArt], ['ar-ann', 'al-b1']);
    },
  );

  test('there are at most as many mixes as asked', () {
    final albums = [for (var i = 0; i < 20; i++) _album('$i', 'Artist $i')];
    expect(mixSeeds(albums, const [], max: 8), hasLength(8));
  });

  test('a mix starts from the most played song of its album', () {
    final songs = [
      Track({'id': 'x', 'title': 'X', 'playCount': 3}),
      Track({'id': 'y', 'title': 'Y', 'playCount': 9}),
      Track({'id': 'z', 'title': 'Z'}),
    ];
    expect(seedSong(songs)?.id, 'y');
    expect(
      seedSong([
        Track({'id': 'z', 'title': 'Z'}),
      ])?.id,
      'z',
    );
    expect(seedSong(const []), isNull);
  });

  test('a mix plays its seed and the songs that sound like it', () async {
    final repo = _Repo();
    final seed = Track({'id': 'y', 'title': 'Y', 'playCount': 9});
    when(() => repo.album('a1')).thenAnswer(
      (_) async => Album({
        'id': 'a1',
        'song': [
          {'id': 'x', 'title': 'X'},
          seed.json,
        ],
      }),
    );
    when(() => repo.instantMix(any())).thenAnswer(
      (i) async => [
        i.positionalArguments.first as Track,
        Track({'id': 'n', 'title': 'N'}),
      ],
    );
    final songs = await loadMix(
      repo,
      const MixSeed(
        kind: MixKind.artist,
        id: 'ann',
        name: 'Ann',
        albumId: 'a1',
      ),
    );
    expect([for (final t in songs) t.id], ['y', 'n']);
  });

  test(
    'without sonic similarity there are no mixes, and nothing is asked',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var asked = false;
      final c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          canMixProvider.overrideWithValue(false),
          albumListProvider.overrideWith((ref, type) {
            asked = true;
            return const AsyncLoading();
          }),
        ],
      );
      addTearDown(c.dispose);
      expect(c.read(mixesForYouProvider).value, isEmpty);
      expect(asked, isFalse);
    },
  );

  group('arranging', () {
    MixSeed artist(String id) => MixSeed(
      kind: MixKind.artist,
      id: id,
      name: id,
      albumId: 'al-$id',
      suggested: true,
    );
    const added = MixSeed(kind: MixKind.song, id: 's', name: 'Song');

    test('the order comes first, then added mixes, then new suggestions', () {
      final mixes = arrangeMixes([
        artist('a'),
        artist('b'),
        artist('c'),
      ], const MixChoices(added: [added], order: ['artist:b']));
      expect(
        [for (final m in mixes) m.key],
        ['artist:b', 'song:s', 'artist:a', 'artist:c'],
      );
    });

    test('a removed suggestion stays away', () {
      final mixes = arrangeMixes([
        artist('a'),
        artist('b'),
      ], const MixChoices(removed: {'artist:a'}));
      expect([for (final m in mixes) m.key], ['artist:b']);
    });

    test('a suggestion the person added shows once, as theirs', () {
      const mine = MixSeed(kind: MixKind.artist, id: 'a', name: 'A');
      final mixes = arrangeMixes([
        artist('a'),
      ], const MixChoices(added: [mine]));
      expect(mixes.single.suggested, isFalse);
    });

    test('adding, moving and removing are kept', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(c.dispose);
      final notifier = c.read(mixChoicesProvider.notifier);
      final suggested = [artist('a'), artist('b')];

      await notifier.add(added, suggested);
      var shown = arrangeMixes(suggested, c.read(mixChoicesProvider));
      expect(
        [for (final m in shown) m.key],
        ['artist:a', 'artist:b', 'song:s'],
      );

      await notifier.move(shown, 2, 0);
      await notifier.remove(suggested.first);
      shown = arrangeMixes(suggested, c.read(mixChoicesProvider));
      expect([for (final m in shown) m.key], ['song:s', 'artist:b']);

      // A new container reads what the first stored.
      final again = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(again.dispose);
      shown = arrangeMixes(suggested, again.read(mixChoicesProvider));
      expect([for (final m in shown) m.key], ['song:s', 'artist:b']);

      await again.read(mixChoicesProvider.notifier).remove(shown.first);
      expect(again.read(mixChoicesProvider).added, isEmpty);
    });

    test('a mix of a song starts from that song', () async {
      final repo = _Repo();
      final seed = Track({'id': 's', 'title': 'Song'});
      when(() => repo.track('s')).thenAnswer((_) async => seed);
      when(() => repo.instantMix(any())).thenAnswer(
        (_) async => [
          seed,
          Track({'id': 'n', 'title': 'N'}),
        ],
      );
      final songs = await loadMix(repo, added);
      expect([for (final t in songs) t.id], ['s', 'n']);
      verify(() => repo.instantMix(seed)).called(1);
    });
  });
}
