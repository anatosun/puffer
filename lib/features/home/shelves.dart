import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/experience.dart';
import '../../app/home_layout.dart';
import '../../app/providers.dart';
import '../../data/library_filter.dart';
import '../../data/subsonic/models.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/artwork.dart';
import '../../ui/widgets/backdrop.dart';
import '../../ui/widgets/pressable.dart';
import '../../ui/widgets/shimmer.dart';
import '../../ui/widgets/tiles.dart';
import '../cast/output_sheet.dart';
import '../library/album_lists.dart';
import '../library/filter_sheet.dart';
import '../library/filters.dart';
import 'home_page.dart';
import 'mixes.dart';

/// Asks for the name of a shelf, starting from [initial]. Null when the person cancels or leaves it empty.
Future<String?> askShelfName(
  BuildContext context, {
  required String initial,
  required String action,
}) async {
  final controller = TextEditingController(text: initial);
  final name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Shelf name'),
      content: TextField(
        controller: controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text),
          child: Text(action),
        ),
      ],
    ),
  );
  controller.dispose();
  final trimmed = name?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// A shelf of Home: one of the app or one a person pinned, either way a name and a filter, apart from Mixes for you. Its title opens the full list, and its filter button changes what it shows.
class ShelfView extends ConsumerWidget {
  const ShelfView(this.entry, {super.key});

  final HomeEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = ref.watch(coverSizeProvider).shelfWidth;
    final filter = entry.filter;
    final (
      AsyncValue<List<Object>> items,
      Widget Function(List<Object>) row,
    ) = switch (filter) {
      null => (
        ref.watch(mixesForYouProvider),
        (l) => MixShelf(l.cast<MixSeed>()),
      ),
      AlbumFilter f => (
        ref.watch(filteredAlbumsProvider((f, shelfLimit))),
        (l) => AlbumShelf(l.cast<Album>()),
      ),
      SongFilter f => (
        ref.watch(filteredSongsProvider((f, shelfLimit))),
        (l) => SongShelf(l.cast<Track>()),
      ),
      ArtistFilter f => (
        ref.watch(filteredArtistsProvider((f, shelfLimit))),
        (l) => ArtistShelf(l.cast<Artist>()),
      ),
      PlaylistFilter f => (
        ref.watch(filteredPlaylistsProvider((f, shelfLimit))),
        (l) => PlaylistShelf(l.cast<Playlist>()),
      ),
    };
    final list = items.value ?? const [];
    // An empty shelf takes no room, nor does one that failed with nothing to show.
    if ((items.hasValue || items.hasError) && list.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 12, 4, 2),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => context.push('/home/${entry.key}'),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            entry.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        Icon(Icons.chevron_right, color: context.faint),
                      ],
                    ),
                  ),
                ),
              ),
              if (filter != null) ShelfFilterButton(entry, small: true),
            ],
          ),
        ),
        if (list.isEmpty)
          SizedBox(
            height: width + 60,
            child: ShelfPlaceholder(width: width),
          )
        else
          row(list),
      ],
    );
  }
}

/// Opens the filter of a shelf; a dot marks a shelf of the app whose filter the person changed.
class ShelfFilterButton extends ConsumerWidget {
  const ShelfFilterButton(this.entry, {super.key, this.small = false});

  final HomeEntry entry;

  /// The quieter button of Home, where every shelf has one.
  final bool small;

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    tooltip: 'Filter',
    iconSize: small ? 20 : null,
    color: small ? context.faint : null,
    icon: Badge(
      isLabelVisible: entry.canReset,
      smallSize: 8,
      child: const Icon(Icons.filter_list),
    ),
    onPressed: () => showShelfFilter(context, ref, entry),
  );
}

/// Every item of the shelf [shelfKey], with its filter, and renaming and removing for a pinned shelf.
class ShelfPage extends ConsumerWidget {
  const ShelfPage(this.shelfKey, {super.key});

  final String shelfKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(homeLayoutProvider);
    final entry = ref.read(homeLayoutProvider.notifier).entry(shelfKey);
    final filter = entry?.filter;
    if (entry == null || filter == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const MessageView('This shelf is no longer on Home'),
      );
    }
    final offline = ref.watch(isOfflineProvider);
    final Widget body = switch (filter) {
      // A server list without refinements loads page by page, past the 500 albums of one request.
      AlbumFilter(refines: false, serverList: final list?) when !offline =>
        PagedAlbumGrid(
          albumQuery(
            list.type,
            genre: list.genre,
            fromYear: list.fromYear,
            toYear: list.toYear,
          ),
        ),
      AlbumFilter f => AsyncList(
        ref.watch(filteredAlbumsProvider((f, pageLimit))),
        (albums) => AlbumGrid(albums),
        empty: 'No matching albums',
      ),
      SongFilter f => AsyncList(
        ref.watch(filteredSongsProvider((f, pageLimit))),
        (tracks) => ListView.builder(
          itemCount: tracks.length,
          itemBuilder: (_, i) => TrackTile(tracks: tracks, index: i),
        ),
        empty: 'No matching songs',
      ),
      ArtistFilter f => AsyncList(
        ref.watch(filteredArtistsProvider((f, pageLimit))),
        (artists) => ListView.builder(
          itemCount: artists.length,
          itemBuilder: (_, i) => ArtistTile(artists[i]),
        ),
        empty: 'No matching artists',
      ),
      PlaylistFilter f => AsyncList(
        ref.watch(filteredPlaylistsProvider((f, pageLimit))),
        (playlists) => ListView.builder(
          itemCount: playlists.length,
          itemBuilder: (_, i) => PlaylistTile(playlists[i]),
        ),
        empty: 'No matching playlists',
        onRetry: () => ref.invalidate(playlistsProvider),
      ),
    };
    final pinned = entry.pinned;
    return Backdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(entry.label),
          actions: [
            ShelfFilterButton(entry),
            if (pinned != null)
              PopupMenuButton<String>(
                onSelected: (action) async {
                  final notifier = ref.read(homeLayoutProvider.notifier);
                  if (action == 'rename') {
                    final name = await askShelfName(
                      context,
                      initial: pinned.title,
                      action: 'Rename',
                    );
                    if (name != null) await notifier.rename(pinned.id, name);
                  } else {
                    await notifier.unpin(pinned.id);
                    if (context.mounted) context.pop();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('Rename')),
                  PopupMenuItem(
                    value: 'unpin',
                    child: Text('Remove from Home'),
                  ),
                ],
              ),
            const PageOutputButton(),
          ],
        ),
        body: body,
      ),
    );
  }
}

/// A row of round artist covers.
class ArtistShelf extends ConsumerWidget {
  const ArtistShelf(this.artists, {super.key});

  final List<Artist> artists;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = ref.watch(coverSizeProvider).shelfWidth;
    return SizedBox(
      height: width + 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: artists.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, i) => Pressable(
          child: InkWell(
            borderRadius: BorderRadius.circular(width / 2),
            onTap: () => context.push('/artist/${artists[i].id}'),
            child: SizedBox(
              width: width,
              child: Column(
                children: [
                  ClipOval(
                    child: Artwork(
                      artists[i].coverArt,
                      size: width,
                      radius: 0,
                      icon: Icons.person,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    artists[i].name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A row of song covers; a tap plays the row from that song.
class SongShelf extends ConsumerWidget {
  const SongShelf(this.tracks, {super.key});

  final List<Track> tracks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = ref.watch(coverSizeProvider).shelfWidth;
    return SizedBox(
      height: width + 60,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: tracks.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, i) => Pressable(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => playFrom(ref, tracks, i),
            child: SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Artwork(tracks[i].coverArt, size: width),
                  const SizedBox(height: 6),
                  Text(
                    tracks[i].title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    tracks[i].artist ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: context.muted, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
