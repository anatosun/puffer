import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/playlist_history.dart';
import '../../app/providers.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/subsonic/models.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/artwork.dart';
import '../../ui/widgets/backdrop.dart';
import '../../ui/widgets/pressable.dart';
import '../../ui/widgets/tiles.dart';
import '../../app/home_layout.dart';
import '../cast/output_sheet.dart';
import '../../data/library_filter.dart';
import '../library/filters.dart';
import 'shelves.dart';
import '../../l10n/l10n.dart';

/// The first albums of the server list [type], as a shelf shows them: from the cache at once, then from the server ([serverAlbumsProvider]). The type `starred` gives the Favourites.
final albumListProvider = Provider.family<AsyncValue<List<Album>>, String>(
  (ref, type) => ref.watch(
    serverAlbumsProvider((
      type: type,
      size: type == 'starred' ? 0 : shelfLimit,
      genre: null,
      fromYear: null,
      toYear: null,
    )),
  ),
);

/// Every playlist on the server, cached like the album lists.
final playlistsProvider = StreamProvider<List<Playlist>>((ref) {
  final repository = ref.watch(repositoryProvider);
  ref.watch(isOfflineProvider);
  if (repository == null) return Stream.value(const []);
  return cachedThenFresh(repository.cachedPlaylists(), repository.playlists);
});

/// Playlists, most recently played on this device or changed on the server first.
final recentPlaylistsProvider = Provider<AsyncValue<List<Playlist>>>((ref) {
  final played = ref.watch(playlistHistoryProvider);
  return ref.watch(playlistsProvider).whenData((p) => byRecency(p, played));
});

String _greeting(DateTime now) => switch (now.hour) {
  >= 5 && < 12 => l10n.goodMorning,
  >= 12 && < 18 => l10n.goodAfternoon,
  _ => l10n.goodEvening,
};

/// A large card for the album played last, coloured by its artwork, with a play button.
class _ContinueListening extends ConsumerWidget {
  const _ContinueListening(this.album);

  final Album album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = artworkScheme(
      ref,
      album.coverArt,
      Theme.of(context).brightness,
    );
    final tint =
        scheme?.primaryContainer ?? context.colors.surfaceContainerHighest;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Pressable(
        child: Material(
          color: tint,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => context.push('/album/${album.id}'),
            onLongPress: () => showAlbumActions(context, ref, album),
            onSecondaryTap: () => showAlbumActions(context, ref, album),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Artwork(album.coverArt, size: 96, radius: 10),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.continueListening,
                          style: TextStyle(
                            fontSize: 11,
                            letterSpacing: 1,
                            fontWeight: FontWeight.w700,
                            color:
                                scheme?.onPrimaryContainer.withValues(
                                  alpha: 0.7,
                                ) ??
                                context.muted,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          album.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: scheme?.onPrimaryContainer,
                              ),
                        ),
                        Text(
                          album.artist ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color:
                                scheme?.onPrimaryContainer.withValues(
                                  alpha: 0.8,
                                ) ??
                                context.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton.filled(
                    iconSize: 32,
                    tooltip: l10n.play,
                    style: IconButton.styleFrom(
                      backgroundColor: scheme?.primary,
                      foregroundColor: scheme?.onPrimary,
                    ),
                    onPressed: () async {
                      HapticFeedback.lightImpact();
                      final songs =
                          (await ref.read(repositoryProvider)!.album(album.id))
                              .songs;
                      if (songs.isNotEmpty) await playFrom(ref, songs, 0);
                    },
                    icon: const Icon(Icons.play_arrow_rounded),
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

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(startupSyncProvider);
    final last = ref.watch(continueListeningProvider)
        ? ref
              .watch(
                filteredAlbumsProvider((
                  const AlbumFilter(source: AlbumSource.recent),
                  shelfLimit,
                )),
              )
              .value
              ?.firstOrNull
        : null;
    return Backdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(
            ref.watch(greetingProvider)
                ? _greeting(DateTime.now())
                : l10n.keyActionHome,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          actions: const [PageOutputButton()],
        ),
        body: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(serverAlbumsProvider);
            ref.invalidate(playlistsProvider);
          },
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              if (last != null) _ContinueListening(last),
              for (final entry in ref.watch(homeLayoutProvider))
                if (entry.visible) ShelfView(entry, key: ValueKey(entry.key)),
            ],
          ),
        ),
      ),
    );
  }
}
