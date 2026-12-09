import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:puffer/app/experience.dart';
import 'package:puffer/app/providers.dart';
import 'package:puffer/data/library_filter.dart';
import 'package:puffer/data/repositories/library_repository.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/features/home/home_page.dart';
import 'package:puffer/features/library/filters.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends Mock implements LibraryRepository {}

Album _album(String id, {String? type, bool starred = false, int? year}) =>
    Album({
      'id': id,
      'name': 'Album $id',
      'releaseTypes': ?(type == null ? null : [type]),
      if (starred) 'starred': '2026-01-01T00:00:00Z',
      'year': ?year,
    });

void main() {
  group('filters', () {
    test('survive JSON and compare by what they hold', () {
      const filters = <LibraryFilter>[
        AlbumFilter(
          source: AlbumSource.years,
          years: (from: 1990, to: 1999),
          kinds: {ReleaseKind.ep, ReleaseKind.album},
          downloadedOnly: true,
        ),
        SongFilter(source: SongSource.mix, genre: 'Jazz'),
        ArtistFilter(favouritesOnly: true),
        PlaylistFilter(owner: PlaylistOwner.others),
        PlaylistFilter(owner: PlaylistOwner.users, users: {'bob', 'ann'}),
      ];
      for (final f in filters) {
        expect(LibraryFilter.fromJson(f.toJson()), f);
      }
      expect(
        const AlbumFilter(kinds: {ReleaseKind.ep, ReleaseKind.album}),
        const AlbumFilter(kinds: {ReleaseKind.album, ReleaseKind.ep}),
      );
    });

    test('a filter of a later version is left out', () {
      expect(LibraryFilter.fromJson({'kind': 'podcasts'}), isNull);
      expect(
        LibraryFilter.fromJson({'kind': 'albums', 'source': 'moods'}),
        isNull,
      );
    });

    test('an album source missing its genre or years lists A to Z', () {
      expect(
        const AlbumFilter(source: AlbumSource.genre).serverList?.type,
        'alphabeticalByName',
      );
      final years = const AlbumFilter(
        source: AlbumSource.years,
        years: (from: 1980, to: 1989),
      ).serverList!;
      expect(
        (years.type, years.fromYear, years.toYear),
        ('byYear', 1980, 1989),
      );
      expect(
        const AlbumFilter(source: AlbumSource.favourites).serverList,
        isNull,
      );
    });

    test('album refinements keep kinds, favourites and downloads', () {
      const filter = AlbumFilter(
        kinds: {ReleaseKind.ep},
        favouritesOnly: true,
        downloadedOnly: true,
      );
      final ep = _album('a', type: 'ep', starred: true);
      expect(filter.keeps(ep, downloaded: {'a'}), isTrue);
      expect(filter.keeps(ep), isFalse);
      expect(
        filter.keeps(
          _album('b', type: 'album', starred: true),
          downloaded: {'b'},
        ),
        isFalse,
      );
    });

    test('playlists are mine, shared by others, or all', () {
      final mine = Playlist({'id': '1', 'owner': 'me'});
      final theirs = Playlist({'id': '2', 'owner': 'ann'});
      final unowned = Playlist({'id': '3'});
      bool keeps(PlaylistOwner o, Playlist p) =>
          PlaylistFilter(owner: o).keeps(p, username: 'me');
      expect(keeps(PlaylistOwner.mine, mine), isTrue);
      expect(keeps(PlaylistOwner.mine, unowned), isTrue);
      expect(keeps(PlaylistOwner.mine, theirs), isFalse);
      expect(keeps(PlaylistOwner.others, theirs), isTrue);
      expect(keeps(PlaylistOwner.others, mine), isFalse);
      expect(keeps(PlaylistOwner.all, theirs), isTrue);
    });

    test('playlists by chosen users keep only theirs', () {
      const filter = PlaylistFilter(owner: PlaylistOwner.users, users: {'ann'});
      bool keeps(Playlist p) => filter.keeps(p, username: 'me');
      expect(keeps(Playlist({'id': '1', 'owner': 'ann'})), isTrue);
      expect(keeps(Playlist({'id': '2', 'owner': 'bob'})), isFalse);
      expect(keeps(Playlist({'id': '3', 'owner': 'me'})), isFalse);
      expect(
        const PlaylistFilter(
          owner: PlaylistOwner.users,
          users: {'bob', 'ann'},
        ).label,
        'Playlists by ann, bob',
      );
    });

    test('names read like the shelf they make', () {
      expect(
        const AlbumFilter(
          source: AlbumSource.years,
          years: (from: 1990, to: 1999),
        ).label,
        '1990s',
      );
      expect(
        const SongFilter(
          source: SongSource.mix,
          genre: 'Jazz',
          years: (from: 1960, to: 1969),
        ).label,
        'Jazz 1960s mix',
      );
      expect(
        const PlaylistFilter(owner: PlaylistOwner.others).label,
        'Shared playlists',
      );
    });
  });

  group('loading', () {
    late _Repo repo;
    setUp(() => repo = _Repo());

    /// The albums [filter] shows at [limit], from a server whose lists give [albums]; [asked] receives each list it reads.
    Future<List<String>> shown(
      AlbumFilter filter,
      int limit,
      List<Album> albums,
      List<ServerAlbums> asked, {
      bool offline = false,
      List<Track> downloaded = const [],
    }) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          isOfflineProvider.overrideWithValue(offline),
          serverAlbumsProvider.overrideWith((ref, list) {
            asked.add(list);
            return Stream.value(albums);
          }),
          downloadedTracksProvider.overrideWith((ref) async => downloaded),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(filteredAlbumsProvider((filter, limit)), (_, _) {});
      addTearDown(sub.close);
      for (var i = 0; i < 100 && !sub.read().hasValue; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      return [for (final a in sub.read().value!) a.id];
    }

    test('an album list without refinements asks for what it shows', () async {
      final asked = <ServerAlbums>[];
      final ids = await shown(
        const AlbumFilter(source: AlbumSource.newest),
        20,
        [_album('a'), _album('b')],
        asked,
      );
      expect(ids, ['a', 'b']);
      expect((asked.single.type, asked.single.size), ('newest', 20));
    });

    test('a refined album list loads 500 and keeps the matches', () async {
      final asked = <ServerAlbums>[];
      final ids = await shown(
        const AlbumFilter(
          source: AlbumSource.genre,
          genre: 'Jazz',
          kinds: {ReleaseKind.ep},
        ),
        1,
        [
          _album('a', type: 'ep'),
          _album('b', type: 'album'),
          _album('c', type: 'ep'),
        ],
        asked,
      );
      expect(ids, ['a']);
      expect(
        (asked.single.type, asked.single.size, asked.single.genre),
        ('byGenre', 500, 'Jazz'),
      );
    });

    test(
      'offline, a list keeps its order with the albums that can play',
      () async {
        final ids = await shown(
          const AlbumFilter(source: AlbumSource.frequent),
          20,
          [_album('a'), _album('b'), _album('c')],
          [],
          offline: true,
          downloaded: [
            Track({'id': 't1', 'title': 'T', 'albumId': 'c'}),
            Track({'id': 't2', 'title': 'T', 'albumId': 'a'}),
          ],
        );
        expect(ids, ['a', 'c']);
      },
    );

    test('a mix asks the server for the genre and years', () async {
      when(
        () => repo.randomSongs(
          size: 20,
          genre: 'Jazz',
          fromYear: 1960,
          toYear: 1969,
        ),
      ).thenAnswer(
        (_) async => [
          Track({'id': 's', 'title': 'S'}),
        ],
      );
      final songs = await loadFilteredSongs(
        repo,
        const SongFilter(
          source: SongSource.mix,
          genre: 'Jazz',
          years: (from: 1960, to: 1969),
        ),
        limit: 20,
        offline: false,
        downloaded: () async => fail('not needed'),
      );
      expect(songs.single.id, 's');
    });

    test('offline, a mix draws from the downloaded songs that match', () async {
      final songs = await loadFilteredSongs(
        repo,
        const SongFilter(source: SongSource.mix, genre: 'Jazz'),
        limit: 20,
        offline: true,
        downloaded: () async => [
          Track({'id': 'j', 'title': 'J', 'genre': 'jazz'}),
          Track({'id': 'r', 'title': 'R', 'genre': 'Rock'}),
        ],
      );
      expect([for (final t in songs) t.id], ['j']);
      verifyZeroInteractions(repo);
    });
  });

  group('the playlists filter', () {
    Future<ProviderContainer> container() async {
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          initialCredentialsProvider.overrideWithValue(null),
          playlistsProvider.overrideWith(
            (ref) => Stream.value(const [
              // A playlist without an owner counts as the person's.
              Playlist({'id': 'p1', 'name': 'Mine'}),
              Playlist({'id': 'p2', 'name': 'Shared', 'owner': 'ann'}),
            ]),
          ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('starts on the playlists of the person, with no dot', () async {
      final c = await container();
      final filter = c.read(sectionFilterProvider(LibrarySection.playlists));
      expect(filter, const PlaylistFilter(owner: PlaylistOwner.mine));
      expect(isSectionDefault(LibrarySection.playlists, filter), isTrue);
      expect(
        isSectionDefault(LibrarySection.playlists, const PlaylistFilter()),
        isFalse,
      );
    });

    test('keeps All across starts', () async {
      final c = await container();
      await c
          .read(sectionFilterProvider(LibrarySection.playlists).notifier)
          .set(const PlaylistFilter());
      final next = await container();
      expect(
        next.read(sectionFilterProvider(LibrarySection.playlists)),
        const PlaylistFilter(),
      );
    });

    test('the sidebar lists what the filter of the view keeps', () async {
      final c = await container();
      final sub = c.listen(sidebarPlaylistsProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(playlistsProvider.future);
      expect([for (final p in sub.read()) p.id], ['p1']);
      await c
          .read(sectionFilterProvider(LibrarySection.playlists).notifier)
          .set(const PlaylistFilter());
      expect([for (final p in sub.read()) p.id], ['p1', 'p2']);
    });
  });
}
