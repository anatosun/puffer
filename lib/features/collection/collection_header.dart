import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/subsonic/models.dart';
import '../../downloads/download_manager.dart';
import '../../ui/layout.dart';
import '../../ui/widgets/artwork.dart';
import '../../ui/widgets/download_indicator.dart';
import '../../ui/widgets/tiles.dart';
import '../../ui/theme.dart';
import '../cast/output_sheet.dart';
import '../../l10n/l10n.dart';

/// The page of an album, playlist or artist. In a wide window the artwork sits beside the title and the buttons. Otherwise the artwork sits in a top bar that stretches when pulled down and collapses to the title when scrolled; below it come the title, the play, shuffle and download buttons, and [slivers].
class CollectionView extends ConsumerWidget {
  const CollectionView({
    super.key,
    required this.coverArt,
    this.image,
    this.cover,
    required this.title,
    this.subtitle,
    this.onSubtitleTap,
    this.details,
    required this.tracks,
    required this.pinKind,
    required this.pinId,
    this.circular = false,
    this.trailing,
    this.actions,
    required this.slivers,
  });

  final String? coverArt;

  /// An image shown in place of [coverArt], such as the photo of an artist.
  final ImageProvider? image;

  /// A cover of the given side shown in place of [coverArt], such as the title cover of a playlist.
  final Widget Function(double side)? cover;
  final String title;
  final String? subtitle;
  final VoidCallback? onSubtitleTap;
  final String? details;
  final List<Track> tracks;
  final PinKind pinKind;
  final String pinId;
  final bool circular;
  final Widget? trailing;
  final List<Widget>? actions;
  final List<Widget> slivers;

  /// The playlist this view shows, which counts as played when played from here.
  String? get _playlistId => pinKind == PinKind.playlist ? pinId : null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = artworkScheme(ref, coverArt, Theme.of(context).brightness);
    final tint = Color.alphaBlend(
      (scheme?.primaryContainer ?? context.colors.surfaceContainerHighest)
          .withValues(alpha: 0.85),
      context.background,
    );
    // With artwork colours, the blurred artwork behind the page shows through the open header.
    final blurred = scheme != null;
    final size = (MediaQuery.sizeOf(context).width * 0.62).clamp(160.0, 320.0);
    final top = MediaQuery.paddingOf(context).top;
    final expanded = size + 32;
    final textTheme = Theme.of(context).textTheme;

    Widget artwork(double side) {
      final picture = cover != null
          ? cover!(side)
          : image == null
          ? Artwork(
              coverArt,
              size: side,
              radius: circular ? 0 : 8,
              icon: circular ? Icons.person : Icons.album,
            )
          : Image(
              image: image!,
              width: side,
              height: side,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  Artwork(coverArt, size: side, radius: 0),
            );
      if (circular) return ClipOval(child: picture);
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: Theme.of(context).brightness == Brightness.dark
                    ? 0.35
                    : 0.15,
              ),
              blurRadius: 24,
              spreadRadius: -4,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: image == null
            ? picture
            : ClipRRect(borderRadius: BorderRadius.circular(8), child: picture),
      );
    }

    final controls = Row(
      children: [
        PinButton(pinKind, pinId),
        ?trailing,
        const Spacer(),
        IconButton.filledTonal(
          iconSize: 26,
          tooltip: l10n.shuffle,
          onPressed: tracks.isEmpty
              ? null
              : () => playFrom(
                  ref,
                  tracks,
                  0,
                  shuffle: true,
                  playlistId: _playlistId,
                ),
          icon: const Icon(Icons.shuffle),
        ),
        const SizedBox(width: 12),
        IconButton.filled(
          iconSize: 34,
          tooltip: l10n.play,
          style: IconButton.styleFrom(
            backgroundColor: scheme?.primary,
            foregroundColor: scheme?.onPrimary,
          ),
          onPressed: tracks.isEmpty
              ? null
              : () => playFrom(ref, tracks, 0, playlistId: _playlistId),
          icon: const Icon(Icons.play_arrow_rounded),
        ),
      ],
    );

    if (isWide(context)) {
      return CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: blurred ? Colors.transparent : tint,
            surfaceTintColor: Colors.transparent,
            actions: [...?actions, const PageOutputButton()],
          ),
          SliverToBoxAdapter(
            child: Container(
              decoration: blurred
                  ? null
                  : BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [tint, context.background],
                      ),
                    ),
              padding: const EdgeInsets.fromLTRB(32, 0, 32, 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  artwork(220),
                  const SizedBox(width: 32),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.headlineLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (subtitle != null)
                          MouseRegion(
                            cursor: onSubtitleTap == null
                                ? MouseCursor.defer
                                : SystemMouseCursors.click,
                            child: GestureDetector(
                              onTap: onSubtitleTap,
                              child: Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  subtitle!,
                                  style: textTheme.titleMedium?.copyWith(
                                    color:
                                        scheme?.primary ??
                                        context.colors.primary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (details != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              details!,
                              style: TextStyle(color: context.muted),
                            ),
                          ),
                        const SizedBox(height: 20),
                        SizedBox(width: 420, child: controls),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          ...slivers,
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      );
    }

    return CustomScrollView(
      // Bouncing lets the header stretch on every platform.
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        SliverAppBar(
          pinned: true,
          stretch: true,
          expandedHeight: expanded,
          backgroundColor: blurred ? Colors.transparent : tint,
          surfaceTintColor: Colors.transparent,
          actions: [...?actions, const PageOutputButton()],
          flexibleSpace: LayoutBuilder(
            builder: (context, constraints) {
              final collapsedHeight = kToolbarHeight + top;
              // 1 when fully open, 0 when collapsed, above 1 while stretched.
              final openness =
                  (constraints.maxHeight - collapsedHeight) /
                  (expanded + top - collapsedHeight);
              return Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: blurred
                        ? tint.withValues(alpha: 1 - openness.clamp(0.0, 1.0))
                        : tint,
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 8,
                    child: Opacity(
                      opacity: openness.clamp(0.0, 1.0),
                      child: Center(
                        child: artwork(
                          (size * openness).clamp(1.0, size * 1.5),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: top,
                    left: 56,
                    right: 56,
                    height: kToolbarHeight,
                    child: Opacity(
                      opacity: (1 - openness * 3).clamp(0.0, 1.0),
                      child: Center(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleMedium,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        SliverToBoxAdapter(
          child: Container(
            decoration: blurred
                ? null
                : BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [tint, context.background],
                    ),
                  ),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Column(
              children: [
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: textTheme.headlineMedium,
                ),
                if (subtitle != null)
                  GestureDetector(
                    onTap: onSubtitleTap,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        subtitle!,
                        style: textTheme.titleMedium?.copyWith(
                          color: scheme?.primary ?? context.colors.primary,
                        ),
                      ),
                    ),
                  ),
                if (details != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      details!,
                      style: TextStyle(color: context.muted),
                    ),
                  ),
                const SizedBox(height: 16),
                controls,
              ],
            ),
          ),
        ),
        ...slivers,
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

/// The page while its content loads or fails to load.
class CollectionPlaceholder extends StatelessWidget {
  const CollectionPlaceholder({super.key, required this.body});

  final Widget body;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(actions: const [PageOutputButton()]),
    body: body,
  );
}
