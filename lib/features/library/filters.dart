import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/experience.dart';
import '../../app/providers.dart';
import '../../data/library_filter.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/subsonic/models.dart';
import '../home/home_page.dart';
import 'downloaded.dart';
import 'library_page.dart';

/// The filter a view starts with: none.
LibraryFilter defaultFilterOf(LibrarySection section) => switch (section) {
  LibrarySection.albums => const AlbumFilter(),
  LibrarySection.songs => const SongFilter(),
  LibrarySection.artists => const ArtistFilter(),
  LibrarySection.playlists => const PlaylistFilter(),
  LibrarySection.genres || LibrarySection.years => throw ArgumentError(
    'The ${section.name} view has no filter',
  ),
};

/// Whether the view of [section] has a filter button.
bool hasFilter(LibrarySection section) =>
    section != LibrarySection.genres && section != LibrarySection.years;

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
    if (filter.isDefault) {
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

/// How many items a pinned shelf of Home shows, and its full page.
const shelfLimit = 20;
const pageLimit = 500;

/// The albums of [filter], at most [limit]. A filter that refines loads the most the server gives, 500, and keeps what passes. [downloaded] gives the IDs of albums with downloaded songs, asked only when the filter needs them.
Future<List<Album>> loadFilteredAlbums(
  LibraryRepository repository,
  AlbumFilter filter, {
  required int limit,
  required Future<Set<String>> Function() downloaded,
}) async {
  final list = filter.serverList;
  final albums = list == null
      ? await repository.favourites()
      : await repository.albumList(
          list.type,
          size: filter.refines ? 500 : min(limit, 500),
          genre: list.genre,
          fromYear: list.fromYear,
          toYear: list.toYear,
        );
  final ids = filter.downloadedOnly ? await downloaded() : const <String>{};
  return [
    for (final a in albums)
      if (filter.keeps(a, downloaded: ids)) a,
  ].take(limit).toList();
}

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

final filteredAlbumsProvider = FutureProvider.autoDispose
    .family<List<Album>, (AlbumFilter, int)>((ref, args) async {
      final (filter, limit) = args;
      final repository = ref.watch(repositoryProvider);
      if (repository == null) return const [];
      if (ref.watch(isOfflineProvider)) {
        final albums = await ref.watch(downloadedAlbumsProvider.future);
        return albums.where(filter.keepsOffline).take(limit).toList();
      }
      return loadFilteredAlbums(
        repository,
        filter,
        limit: limit,
        downloaded: () async => {
          for (final a in await ref.read(downloadedAlbumsProvider.future)) a.id,
        },
      );
    });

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

final filteredArtistsProvider = FutureProvider.autoDispose
    .family<List<Artist>, (ArtistFilter, int)>((ref, args) async {
      final (filter, limit) = args;
      final offline = ref.watch(isOfflineProvider);
      final downloaded = filter.downloadedOnly || offline
          ? await ref.watch(downloadedArtistsProvider.future)
          : null;
      final artists = offline
          ? downloaded!
          : await ref.watch(artistsProvider.future);
      final ids = {for (final a in downloaded ?? const <Artist>[]) a.id};
      return artists
          .where((a) => filter.keeps(a, downloaded: ids))
          .take(limit)
          .toList();
    });

final filteredPlaylistsProvider = FutureProvider.autoDispose
    .family<List<Playlist>, (PlaylistFilter, int)>((ref, args) async {
      final (filter, limit) = args;
      final offline = ref.watch(isOfflineProvider);
      final downloaded = filter.downloadedOnly || offline
          ? await ref.watch(downloadedPlaylistsProvider.future)
          : null;
      final playlists = offline
          ? downloaded!
          : await ref.watch(playlistsProvider.future);
      final ids = {for (final p in downloaded ?? const <Playlist>[]) p.id};
      final username = ref.watch(credentialsProvider)?.username;
      return playlists
          .where((p) => filter.keeps(p, username: username, downloaded: ids))
          .take(limit)
          .toList();
    });
