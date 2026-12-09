import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/experience.dart';
import '../../app/playlist_history.dart';
import '../../app/providers.dart';
import '../../data/library_filter.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/subsonic/models.dart';
import '../../ui/widgets/item_actions.dart';
import '../home/home_page.dart';
import 'downloaded.dart';
import 'library_page.dart';

/// The filter a view starts with: none, but the playlists of the person in the Playlists view and the sidebar.
LibraryFilter defaultFilterOf(LibrarySection section) => switch (section) {
  LibrarySection.albums => const AlbumFilter(),
  LibrarySection.songs => const SongFilter(),
  LibrarySection.artists => const ArtistFilter(),
  LibrarySection.playlists => const PlaylistFilter(owner: PlaylistOwner.mine),
  LibrarySection.genres || LibrarySection.years => throw ArgumentError(
    'The ${section.name} view has no filter',
  ),
};

/// Whether the view of [section] has a filter button.
bool hasFilter(LibrarySection section) =>
    section != LibrarySection.genres && section != LibrarySection.years;

/// Whether [filter] is the one the view of [section] starts with, which its filter button marks with no dot and Reset brings back. It may still filter, as the playlists of the person do.
bool isSectionDefault(LibrarySection section, LibraryFilter filter) =>
    filter == defaultFilterOf(section);

/// The filter a view of the library shows, kept across starts.
class SectionFilterNotifier extends Notifier<LibraryFilter> {
  SectionFilterNotifier(this.section);

  final LibrarySection section;

  String get _key => 'library.filter.${section.name}';

  @override
  LibraryFilter build() {
    final raw = ref.read(sharedPreferencesProvider).getString(_key);
    if (raw == null) return defaultFilterOf(section);
    try {
      return LibraryFilter.fromJson(jsonDecode(raw) as Map<String, dynamic>) ??
          defaultFilterOf(section);
    } on FormatException {
      return defaultFilterOf(section);
    }
  }

  Future<void> set(LibraryFilter filter) async {
    state = filter;
    final prefs = ref.read(sharedPreferencesProvider);
    if (isSectionDefault(section, filter)) {
      await prefs.remove(_key);
    } else {
      await prefs.setString(_key, jsonEncode(filter.toJson()));
    }
  }

  Future<void> reset() => set(defaultFilterOf(section));
}

final sectionFilterProvider =
    NotifierProvider.family<
      SectionFilterNotifier,
      LibraryFilter,
      LibrarySection
    >(SectionFilterNotifier.new);

/// The playlists of the sidebar of a wide window: those the filter of the Playlists view keeps, in the order of the server.
final sidebarPlaylistsProvider = Provider.autoDispose<List<Playlist>>((ref) {
  final all = ref.watch(playlistsProvider).value ?? const <Playlist>[];
  final filter = ref.watch(sectionFilterProvider(LibrarySection.playlists));
  if (filter is! PlaylistFilter || filter.isDefault) return all;
  final downloaded = filter.downloadedOnly
      ? {
          for (final p
              in ref.watch(downloadedPlaylistsProvider).value ??
                  const <Playlist>[])
            p.id,
        }
      : const <String>{};
  final username = ref.watch(credentialsProvider)?.username;
  return [
    for (final p in all)
      if (filter.keeps(p, username: username, downloaded: downloaded)) p,
  ];
});

/// How many items a shelf of Home shows, and the most its full page lists when the filter is loaded whole.
const shelfLimit = 20;
const pageLimit = 500;

/// One `getAlbumList2` list. The type `starred` stands for the Favourites, which also hold the albums of starred songs.
typedef ServerAlbums = ({
  String type,
  int size,
  String? genre,
  int? fromYear,
  int? toYear,
});

/// The albums of one server list. It shows from the cache at once while the server answers, and stays in memory for the session; pull to refresh on Home reloads it. Starring anything reloads the Favourites.
final serverAlbumsProvider = StreamProvider.family<List<Album>, ServerAlbums>((
  ref,
  list,
) {
  final repository = ref.watch(repositoryProvider);
  ref.watch(isOfflineProvider);
  if (repository == null) return Stream.value(const []);
  if (list.type == 'starred') {
    ref.listen(starredProvider, (previous, _) {
      if (previous?.hasValue ?? false) ref.invalidateSelf();
    });
    return cachedThenFresh(
      repository.cachedFavourites(),
      repository.favourites,
    );
  }
  return cachedThenFresh(
    repository.cachedAlbumList(
      list.type,
      size: list.size,
      genre: list.genre,
      fromYear: list.fromYear,
      toYear: list.toYear,
    ),
    () => repository.albumList(
      list.type,
      size: list.size,
      genre: list.genre,
      fromYear: list.fromYear,
      toYear: list.toYear,
    ),
  );
});

/// The server list [filter] reads to show [limit] albums: all the server gives, 500, when the device drops some; null for albums of this device.
ServerAlbums? serverAlbumsOf(AlbumFilter filter, int limit) {
  if (filter.source == AlbumSource.favourites) {
    return (
      type: 'starred',
      size: 0,
      genre: null,
      fromYear: null,
      toYear: null,
    );
  }
  final list = filter.serverList;
  if (list == null) return null;
  return (
    type: list.type,
    size: filter.refines ? 500 : min(limit, 500),
    genre: list.genre,
    fromYear: list.fromYear,
    toYear: list.toYear,
  );
}

/// The albums of [filter], at most [limit], from the cache first. Offline, the albums of the list the cache holds that can play, in its order; without one, the downloaded albums that fit the filter.
final filteredAlbumsProvider = Provider.autoDispose
    .family<AsyncValue<List<Album>>, (AlbumFilter, int)>((ref, args) {
      final (filter, limit) = args;
      List<Album> kept(Iterable<Album> albums, Set<String> downloaded) => [
        for (final a in albums)
          if (filter.keeps(a, downloaded: downloaded)) a,
      ].take(limit).toList();
      final offline = ref.watch(isOfflineProvider);
      final list = serverAlbumsOf(filter, limit);
      if (list == null) {
        return ref
            .watch(downloadedAlbumsProvider)
            .whenData((l) => kept(l, {for (final a in l) a.id}));
      }
      final listed = ref.watch(serverAlbumsProvider(list));
      if (!offline && !filter.downloadedOnly) {
        return listed.whenData((l) => kept(l, const {}));
      }
      // The albums with downloaded songs, from the songs themselves; the albums are built only when no list is cached.
      final tracks = ref.watch(downloadedTracksProvider);
      if (!tracks.hasValue || (listed.isLoading && !listed.hasValue)) {
        return const AsyncLoading();
      }
      final ids = {for (final t in tracks.value!) ?t.albumId};
      if (!offline) return listed.whenData((l) => kept(l, ids));
      if (listed.value case final cached?) {
        return AsyncData(kept(cached.where((a) => ids.contains(a.id)), ids));
      }
      return ref
          .watch(downloadedAlbumsProvider)
          .whenData((l) => l.where(filter.keepsOffline).take(limit).toList());
    });

/// The songs of [filter], at most [limit]. Offline, a mix draws from the downloaded songs of its genre and years.
Future<List<Track>> loadFilteredSongs(
  LibraryRepository repository,
  SongFilter filter, {
  required int limit,
  required bool offline,
  required Future<List<Track>> Function() downloaded,
}) async {
  if (filter.source == SongSource.mix && offline) {
    final mixed =
        (await downloaded())
            .where(filter.copyWith(source: SongSource.downloaded).keeps)
            .toList()
          ..shuffle();
    return mixed.take(limit).toList();
  }
  final songs = switch (filter.source) {
    SongSource.mix => await repository.randomSongs(
      size: min(limit, 500),
      genre: filter.genre,
      fromYear: filter.years?.from,
      toYear: filter.years?.to,
    ),
    SongSource.favourites => await repository.starredSongs(),
    SongSource.downloaded => await downloaded(),
  };
  return songs.where(filter.keeps).take(limit).toList();
}

final filteredSongsProvider = FutureProvider.autoDispose
    .family<List<Track>, (SongFilter, int)>((ref, args) async {
      final (filter, limit) = args;
      final repository = ref.watch(repositoryProvider);
      if (repository == null) return const [];
      return loadFilteredSongs(
        repository,
        filter,
        limit: limit,
        offline: ref.watch(isOfflineProvider),
        downloaded: () => ref.read(downloadedTracksProvider.future),
      );
    });

/// The artists of [filter], from the cache first. Offline, the artists with downloaded songs.
final filteredArtistsProvider = Provider.autoDispose
    .family<AsyncValue<List<Artist>>, (ArtistFilter, int)>((ref, args) {
      final (filter, limit) = args;
      final offline = ref.watch(isOfflineProvider);
      final downloaded = filter.downloadedOnly || offline
          ? ref.watch(downloadedArtistsProvider)
          : null;
      if (downloaded != null && !downloaded.hasValue) {
        return const AsyncLoading();
      }
      final ids = {for (final a in downloaded?.value ?? const <Artist>[]) a.id};
      final artists = offline ? downloaded! : ref.watch(artistsProvider);
      return artists.whenData(
        (l) => l
            .where((a) => filter.keeps(a, downloaded: ids))
            .take(limit)
            .toList(),
      );
    });

/// The playlists of [filter], most recently played on this device or changed on the server first, from the cache first. Offline, the downloaded ones.
final filteredPlaylistsProvider = Provider.autoDispose
    .family<AsyncValue<List<Playlist>>, (PlaylistFilter, int)>((ref, args) {
      final (filter, limit) = args;
      final offline = ref.watch(isOfflineProvider);
      final downloaded = filter.downloadedOnly || offline
          ? ref.watch(downloadedPlaylistsProvider)
          : null;
      if (downloaded != null && !downloaded.hasValue) {
        return const AsyncLoading();
      }
      final ids = {
        for (final p in downloaded?.value ?? const <Playlist>[]) p.id,
      };
      final username = ref.watch(credentialsProvider)?.username;
      final played = ref.watch(playlistHistoryProvider);
      final playlists = offline ? downloaded! : ref.watch(playlistsProvider);
      return playlists.whenData(
        (l) => byRecency([
          for (final p in l)
            if (filter.keeps(p, username: username, downloaded: ids)) p,
        ], played).take(limit).toList(),
      );
    });
