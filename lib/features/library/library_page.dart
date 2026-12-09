import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/playlist_history.dart';
import '../../app/providers.dart';
import '../../data/repositories/library_repository.dart';
import '../collection/playlist_edit.dart';
import '../../data/subsonic/models.dart';
import '../../ui/widgets/tiles.dart';
import '../../app/experience.dart';
import '../cast/output_sheet.dart';
import '../home/home_page.dart';
import 'album_lists.dart';
import 'downloaded.dart';
import 'filter_sheet.dart';
import 'filters.dart';
import '../../data/library_filter.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/backdrop.dart';
import '../../ui/widgets/keep_screen_on.dart';
import '../../l10n/l10n.dart';

/// Every artist. The Subsonic API lists them in one response, so the list shows from the cache at once while the server answers.
final artistsProvider = StreamProvider.autoDispose<List<Artist>>((ref) {
  final repository = ref.watch(repositoryProvider);
  ref.watch(isOfflineProvider);
  if (repository == null) return Stream.value(const []);
  return cachedThenFresh(repository.cachedArtists(), repository.artists);
});

/// Albums matching a search of the Albums list.
final albumSearchProvider = FutureProvider.autoDispose
    .family<List<Album>, String>((ref, query) async {
      ref.watch(isOfflineProvider);
      return await ref.watch(repositoryProvider)?.searchAlbums(query) ??
          const [];
    });

/// Genres by name, from the cache at once when there is one, then from the server.
final genresProvider = StreamProvider.autoDispose<List<Genre>>((ref) {
  final repository = ref.watch(repositoryProvider);
  ref.watch(isOfflineProvider);
  if (repository == null) return Stream.value(const []);
  List<Genre> sorted(List<Genre> genres) =>
      [...genres]
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return cachedThenFresh(
    repository.cachedGenres(),
    repository.genres,
  ).map(sorted);
});

/// The library as Apple Music lays it out: a list of sections, Downloaded and Settings, followed by the recently added albums. With [downloaded], the same list for the downloaded music. Offline, the library shows the downloaded music.
class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key, this.downloaded = false});

  final bool downloaded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = ref.watch(isOfflineProvider);
    final showDownloaded = downloaded || offline;
    final recent = showDownloaded
        ? ref.watch(downloadedAlbumsProvider)
        : ref.watch(albumListProvider('newest'));
    final albums = (recent.value ?? const <Album>[]).take(24).toList();
    final sections =
        [
          for (final s in ref.watch(librarySectionsProvider))
            if (s.visible) s.item,
        ].where(
          (s) => switch (s) {
            // Songs are listed from the downloads; the Subsonic API has no listing of all songs.
            LibrarySection.songs => showDownloaded,
            // Genres and years are listings of the server.
            LibrarySection.genres || LibrarySection.years => !showDownloaded,
            _ => true,
          },
        );
    final transfers = showDownloaded
        ? ref.watch(transfersProvider).value?.length ?? 0
        : 0;
    final prefix = downloaded ? '/library/downloaded' : '/library';
    final primary = Theme.of(context).colorScheme.primary;

    Widget row(IconData icon, String title, String path) => ListTile(
      leading: Icon(icon, color: primary),
      title: Text(title, style: const TextStyle(fontSize: 18)),
      trailing: Icon(Icons.chevron_right, color: context.faint),
      onTap: () => context.push(path),
    );

    // The screen stays on while the downloads in progress show, as on the page of the transfers.
    return KeepScreenOn(
      active:
          transfers > 0 &&
          ref.watch(keepScreenOnWhileDownloadingProvider) &&
          !ref.watch(waitingForWifiProvider),
      child: Backdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            title: Text(
              downloaded ? l10n.songSourceDownloaded : l10n.keyActionLibrary,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            actions: const [PageOutputButton()],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final columns = ref
                  .watch(coverSizeProvider)
                  .columns(constraints.maxWidth);
              final width =
                  (constraints.maxWidth - 16 * (columns + 1)) / columns;
              return CustomScrollView(
                slivers: [
                  SliverList.list(
                    children: [
                      if (transfers > 0)
                        ListTile(
                          leading: Icon(Icons.downloading, color: primary),
                          title: Text(
                            l10n.downloading,
                            style: TextStyle(fontSize: 18),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '$transfers',
                                style: TextStyle(color: context.muted),
                              ),
                              Icon(Icons.chevron_right, color: context.faint),
                            ],
                          ),
                          onTap: () =>
                              context.push('/library/downloaded/progress'),
                        ),
                      for (final section in sections)
                        row(
                          section.icon,
                          section.title,
                          '$prefix/${section.name}',
                        ),
                      if (!downloaded && !offline)
                        row(
                          Icons.arrow_circle_down,
                          l10n.songSourceDownloaded,
                          '/library/downloaded',
                        ),
                      if (!downloaded)
                        row(
                          Icons.settings_outlined,
                          l10n.settings,
                          '/settings',
                        ),
                      if (albums.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
                          child: Text(
                            showDownloaded
                                ? l10n.recentlyDownloaded
                                : l10n.albumSourceNewest,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                    ],
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.all(16),
                    sliver: SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisSpacing: 16,
                        crossAxisSpacing: 16,
                        childAspectRatio: width / (width + 48),
                      ),
                      itemCount: albums.length,
                      itemBuilder: (context, i) =>
                          AlbumCard(albums[i], width: width),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A list of the library: albums, artists, playlists, genres, years or songs. The search button filters the list; for albums on the server it searches the server, since the list loads page by page.
class LibrarySectionPage extends ConsumerStatefulWidget {
  const LibrarySectionPage(this.section, {super.key, this.downloaded = false});

  final LibrarySection section;
  final bool downloaded;

  @override
  ConsumerState<LibrarySectionPage> createState() => _LibrarySectionPageState();
}

class _LibrarySectionPageState extends ConsumerState<LibrarySectionPage> {
  final _search = TextEditingController();
  Timer? _debounce;
  bool _searching = false;

  /// The query the list shows, which follows the text field after a pause in typing.
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _typed(String value) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 300),
      () => setState(() => _query = value.trim()),
    );
  }

  void _closeSearch() {
    _debounce?.cancel();
    _search.clear();
    setState(() {
      _searching = false;
      _query = '';
    });
  }

  List<T> _filter<T>(List<T> items, Iterable<String?> Function(T) fields) =>
      _query.isEmpty
      ? items
      : [
          for (final item in items)
            if (matchesQuery(_query, fields(item))) item,
        ];

  Widget _artists(List<Artist> artists) {
    final shown = _filter(artists, (a) => [a.name]);
    return shown.isEmpty
        ? MessageView(l10n.noMatchingArtists)
        : ListView.builder(
            itemCount: shown.length,
            itemBuilder: (_, i) => ArtistTile(shown[i]),
          );
  }

  Widget _playlists(List<Playlist> playlists) {
    final sort = ref.watch(playlistSortProvider);
    final sorted = sortPlaylists(
      playlists,
      sort,
      ref.watch(playlistHistoryProvider),
    );
    final shown = _filter(sorted, (p) => [p.name, p.owner]);
    return shown.isEmpty
        ? MessageView(l10n.noMatchingPlaylists)
        : ListView.builder(
            itemCount: shown.length,
            itemBuilder: (_, i) => PlaylistTile(shown[i]),
          );
  }

  Widget _songs(List<Track> tracks) {
    final shown = _filter(tracks, (t) => [t.title, t.artist, t.album]);
    return shown.isEmpty
        ? MessageView(l10n.noMatchingSongs)
        : ListView.builder(
            itemCount: shown.length,
            itemBuilder: (_, i) => TrackTile(tracks: shown, index: i),
          );
  }

  Widget _albums(List<Album> albums) {
    final shown = _filter(albums, (a) => [a.name, a.artist]);
    return shown.isEmpty
        ? MessageView(l10n.noMatchingAlbums)
        : AlbumGrid(shown);
  }

  /// No limit for the lists of a view, which show every match.
  static const _all = 1 << 30;

  /// The view of [filter], when one is set. [downloaded] applies it to the downloaded music, as the Downloaded section and offline mode show.
  Widget _filtered(LibraryFilter filter, bool downloaded) => switch (filter) {
    AlbumFilter f when downloaded => AsyncList(
      ref
          .watch(downloadedAlbumsProvider)
          .whenData((l) => l.where(f.keepsOffline).toList()),
      _albums,
      empty: l10n.noMatchingAlbums,
    ),
    // A server list without refinements still loads page by page.
    AlbumFilter(refines: false, serverList: final list?) => PagedAlbumGrid(
      albumQuery(
        list.type,
        genre: list.genre,
        fromYear: list.fromYear,
        toYear: list.toYear,
      ),
    ),
    AlbumFilter f => AsyncList(
      ref.watch(filteredAlbumsProvider((f, pageLimit))),
      _albums,
      empty: l10n.noMatchingAlbums,
    ),
    SongFilter f when downloaded => AsyncList(
      ref
          .watch(downloadedTracksProvider)
          .whenData(
            (l) => l
                .where(f.copyWith(source: SongSource.downloaded).keeps)
                .toList(),
          ),
      _songs,
      empty: l10n.noMatchingSongs,
    ),
    SongFilter f => AsyncList(
      ref.watch(filteredSongsProvider((f, pageLimit))),
      _songs,
      empty: l10n.noMatchingSongs,
    ),
    ArtistFilter f when downloaded => AsyncList(
      ref
          .watch(downloadedArtistsProvider)
          .whenData(
            (l) => l
                .where((a) => f.keeps(a, downloaded: {for (final x in l) x.id}))
                .toList(),
          ),
      _artists,
      empty: l10n.noMatchingArtists,
    ),
    ArtistFilter f => AsyncList(
      ref.watch(filteredArtistsProvider((f, _all))),
      _artists,
      empty: l10n.noMatchingArtists,
    ),
    PlaylistFilter f when downloaded => AsyncList(
      ref
          .watch(downloadedPlaylistsProvider)
          .whenData(
            (l) => l
                .where(
                  (p) => f.keeps(
                    p,
                    username: ref.watch(credentialsProvider)?.username,
                    downloaded: {for (final x in l) x.id},
                  ),
                )
                .toList(),
          ),
      _playlists,
      empty: l10n.noMatchingPlaylists,
    ),
    PlaylistFilter f => AsyncList(
      ref.watch(filteredPlaylistsProvider((f, _all))),
      _playlists,
      empty: l10n.noMatchingPlaylists,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final section = widget.section;
    final offline = ref.watch(isOfflineProvider);
    final downloaded = widget.downloaded || offline;
    final filter = hasFilter(section)
        ? ref.watch(sectionFilterProvider(section))
        : null;
    // Searching the albums of the server searches the whole library, past any filter.
    final serverSearch =
        section == LibrarySection.albums && !downloaded && _query.isNotEmpty;
    final body = filter != null && !filter.isDefault && !serverSearch
        ? _filtered(filter, downloaded)
        : switch ((section, downloaded)) {
            (LibrarySection.albums, true) => AsyncList(
              ref.watch(downloadedAlbumsProvider),
              (albums) {
                final shown = _filter(albums, (a) => [a.name, a.artist]);
                return shown.isEmpty
                    ? MessageView(l10n.noMatchingAlbums)
                    : AlbumGrid(shown);
              },
              empty: l10n.noDownloadedAlbums,
            ),
            (LibrarySection.albums, false) when _query.isNotEmpty => AsyncList(
              ref.watch(albumSearchProvider(_query)),
              (albums) => AlbumGrid(albums),
              empty: l10n.noMatchingAlbums,
              onRetry: () => ref.invalidate(albumSearchProvider(_query)),
            ),
            (LibrarySection.albums, false) => PagedAlbumGrid(
              albumQuery('alphabeticalByName'),
            ),
            (LibrarySection.artists, true) => AsyncList(
              ref.watch(downloadedArtistsProvider),
              _artists,
              empty: l10n.noDownloadedArtists,
            ),
            (LibrarySection.artists, false) => AsyncList(
              ref.watch(artistsProvider),
              _artists,
              onRetry: () => ref.invalidate(artistsProvider),
            ),
            (LibrarySection.playlists, true) => AsyncList(
              ref.watch(downloadedPlaylistsProvider),
              _playlists,
              empty: l10n.noDownloadedPlaylists,
            ),
            (LibrarySection.playlists, false) => AsyncList(
              ref.watch(recentPlaylistsProvider),
              _playlists,
              empty: l10n.noPlaylistsYet,
              onRetry: () => ref.invalidate(playlistsProvider),
            ),
            (LibrarySection.genres, _) => AsyncList(ref.watch(genresProvider), (
              genres,
            ) {
              final shown = _filter(genres, (g) => [g.name]);
              return shown.isEmpty
                  ? MessageView(l10n.noMatchingGenres)
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (_, i) => ListTile(
                        title: Text(shown[i].name),
                        subtitle: Text(
                          l10n.albumCount(shown[i].albumCount),
                          style: TextStyle(color: context.muted),
                        ),
                        onTap: () => context.push(
                          '/genre/${Uri.encodeComponent(shown[i].name)}',
                        ),
                      ),
                    );
            }, onRetry: () => ref.invalidate(genresProvider)),
            (LibrarySection.years, _) => ListView(
              children: [
                for (
                  var decade = DateTime.now().year ~/ 10 * 10;
                  decade >= 1950;
                  decade -= 10
                )
                  ListTile(
                    title: Text(l10n.decade(decade)),
                    onTap: () => context.push('/years/$decade/${decade + 9}'),
                  ),
                ListTile(
                  title: Text(l10n.before1950),
                  onTap: () => context.push('/years/1000/1949'),
                ),
              ],
            ),
            (LibrarySection.songs, _) => AsyncList(
              ref.watch(downloadedTracksProvider),
              (tracks) {
                final shown = _filter(
                  tracks,
                  (t) => [t.title, t.artist, t.album],
                );
                return shown.isEmpty
                    ? MessageView(l10n.noMatchingSongs)
                    : ListView.builder(
                        itemCount: shown.length,
                        itemBuilder: (_, i) =>
                            TrackTile(tracks: shown, index: i),
                      );
              },
              empty: l10n.noDownloadedSongs,
            ),
          };
    final playlists = section == LibrarySection.playlists;
    // As a tab of the navigation bar the page has no back button and takes the large title of the other tabs.
    final isTab = !(GoRouter.maybeOf(context)?.canPop() ?? false);
    return Backdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: _searching
              ? TextField(
                  controller: _search,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: l10n.searchTolowercase(
                      section.title.toLowerCase(),
                    ),
                    border: InputBorder.none,
                  ),
                  onChanged: _typed,
                )
              : Text(
                  section.title,
                  style: isTab
                      ? Theme.of(context).textTheme.headlineMedium
                      : null,
                ),
          actions: [
            if (section != LibrarySection.years)
              IconButton(
                tooltip: _searching ? l10n.closeSearch : l10n.keyActionSearch,
                icon: Icon(_searching ? Icons.close : Icons.search),
                onPressed: _searching
                    ? _closeSearch
                    : () => setState(() => _searching = true),
              ),
            if (filter != null && !_searching)
              IconButton(
                tooltip: l10n.filter,
                icon: Badge(
                  isLabelVisible: !isSectionDefault(section, filter),
                  smallSize: 8,
                  child: const Icon(Icons.filter_list),
                ),
                onPressed: () => showSectionFilter(context, ref, section),
              ),
            if (playlists && !_searching) const _PlaylistMenu(),
            const PageOutputButton(),
          ],
        ),
        floatingActionButton: playlists && !downloaded && !_searching
            ? FloatingActionButton(
                tooltip: l10n.newPlaylist,
                onPressed: () => createPlaylist(context, ref),
                child: const Icon(Icons.add),
              )
            : null,
        body: body,
      ),
    );
  }
}

/// Sorts the playlists by recent use or by name.
class _PlaylistMenu extends ConsumerWidget {
  const _PlaylistMenu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sort = ref.watch(playlistSortProvider);
    return PopupMenuButton<PlaylistSort>(
      tooltip: l10n.sort,
      icon: const Icon(Icons.sort),
      initialValue: sort,
      onSelected: ref.read(playlistSortProvider.notifier).set,
      itemBuilder: (_) => [
        for (final s in PlaylistSort.values)
          CheckedPopupMenuItem(
            value: s,
            checked: s == sort,
            child: Text(s.label),
          ),
      ],
    );
  }
}
