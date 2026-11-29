import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:puffer/data/library_filter.dart';
import 'package:puffer/data/repositories/library_repository.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/features/library/filters.dart';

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

    test('an album list without refinements asks for what it shows', () async {
      when(
        () => repo.albumList(
          'newest',
          size: 20,
          genre: null,
          fromYear: null,
          toYear: null,
        ),
      ).thenAnswer((_) async => [_album('a'), _album('b')]);
      final albums = await loadFilteredAlbums(
        repo,
        const AlbumFilter(source: AlbumSource.newest),
        limit: 20,
        downloaded: () async => fail('not needed'),
      );
      expect([for (final a in albums) a.id], ['a', 'b']);
    });

    test('a refined album list loads 500 and keeps the matches', () async {
      when(
        () => repo.albumList(
          'byGenre',
          size: 500,
          genre: 'Jazz',
          fromYear: null,
          toYear: null,
        ),
      ).thenAnswer(
        (_) async => [
          _album('a', type: 'ep'),
          _album('b', type: 'album'),
          _album('c', type: 'ep'),
        ],
      );
      final albums = await loadFilteredAlbums(
        repo,
        const AlbumFilter(
          source: AlbumSource.genre,
          genre: 'Jazz',
          kinds: {ReleaseKind.ep},
        ),
        limit: 1,
        downloaded: () async => {},
      );
      expect([for (final a in albums) a.id], ['a']);
    });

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
}
