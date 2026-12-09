import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/repositories/library_repository.dart';
import '../../app/providers.dart';
import '../../data/subsonic/models.dart';
import '../../downloads/download_manager.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/artwork.dart';
import '../../ui/widgets/format_badge.dart';
import '../../ui/widgets/shimmer.dart';
import '../../ui/widgets/tiles.dart';
import '../../ui/widgets/star_button.dart';
import 'collection_header.dart';
import '../../ui/widgets/backdrop.dart';
import '../../l10n/l10n.dart';

/// An album with its tracks: from the cache at once when there is one, then from the server.
final albumProvider = StreamProvider.autoDispose.family<Album, String>((
  ref,
  id,
) {
  ref.watch(isOfflineProvider);
  final repository = ref.watch(repositoryProvider)!;
  return cachedThenFresh(
    repository.cachedAlbum(id),
    () => repository.album(id),
  );
});

class AlbumPage extends ConsumerWidget {
  const AlbumPage(this.id, {super.key});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(albumProvider(id))
        .when(
          loading: () => const CollectionPlaceholder(body: ListPlaceholder()),
          error: (e, _) => CollectionPlaceholder(
            body: MessageView(
              '$e',
              onRetry: () => ref.invalidate(albumProvider(id)),
            ),
          ),
          data: (album) {
            final songs = album.songs;
            final discs = groupBy(songs, (Track t) => t.discNumber);
            final showArtist = albumShowsArtists(album.artist, songs);
            // The format badges of the rows take the colour of the artwork of the album, extracted once for the page, and only while the rows show them.
            final badgeColour = ref.watch(trackQualityProvider)
                ? artworkScheme(
                    ref,
                    album.coverArt,
                    Theme.of(context).brightness,
                  )?.primary
                : null;
            return FormatBadgeColour(
              color: badgeColour,
              child: Backdrop(
                coverArt: album.coverArt,
                top: 0.25,
                child: Scaffold(
                  backgroundColor: Colors.transparent,
                  body: CollectionView(
                    coverArt: album.coverArt,
                    title: album.name,
                    subtitle: album.artist,
                    onSubtitleTap: album.artistId == null
                        ? null
                        : () => context.push('/artist/${album.artistId}'),
                    details: [
                      album.genre,
                      album.year,
                      l10n.songCount(songs.length),
                      // The songs shown, since octo-fiesta counts the external songs it mixes in.
                      formatDuration(
                        songs.fold(Duration.zero, (sum, t) => sum + t.duration),
                      ),
                    ].nonNulls.join(' · '),
                    tracks: songs,
                    pinKind: PinKind.album,
                    pinId: album.id,
                    trailing: StarButton(
                      starred: album.starred,
                      albumId: album.id,
                    ),
                    slivers: [
                      SliverList.list(
                        children: [
                          for (final disc in discs.entries) ...[
                            if (discs.length > 1)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  16,
                                  16,
                                  4,
                                ),
                                child: Text(
                                  l10n.discKey(disc.key),
                                  style: TextStyle(
                                    color: context.muted,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            for (final track in disc.value)
                              TrackTile(
                                tracks: songs,
                                index: songs.indexOf(track),
                                showArtwork: false,
                                showNumber: true,
                                showArtist: showArtist,
                              ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
  }
}
