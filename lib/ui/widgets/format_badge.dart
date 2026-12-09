import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/db/database.dart';
import '../../data/subsonic/models.dart';
import '../../playback/audio_format.dart';
import 'artwork.dart';

/// The colour of the format badges below it, such as the colour of the artwork of an album over the rows of its page. Badges without one take the accent of the theme.
class FormatBadgeColour extends InheritedWidget {
  const FormatBadgeColour({
    super.key,
    required this.color,
    required super.child,
  });

  final Color? color;

  static Color? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FormatBadgeColour>()?.color;

  @override
  bool updateShouldNotify(FormatBadgeColour oldWidget) =>
      color != oldWidget.color;
}

/// A small outlined label for a format: the codec or the quality of a song, as the player shows it, in [color], else the [FormatBadgeColour] above it, else the accent of the theme.
class FormatBadge extends StatelessWidget {
  const FormatBadge(
    this.text, {
    super.key,
    this.color,
    this.icon,
    this.compact = false,
  });

  final String text;
  final Color? color;

  /// A glyph before the text, in the same colour.
  final IconData? icon;

  /// Smaller text and less padding, for the rows of a list.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final color =
        this.color ??
        FormatBadgeColour.of(context) ??
        Theme.of(context).colorScheme.primary;
    final size = compact ? 9.0 : 11.0;
    return Container(
      padding: compact
          ? const EdgeInsets.symmetric(horizontal: 4, vertical: 1)
          : const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: color.withValues(alpha: 0.6)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: size, color: color),
            SizedBox(width: compact ? 3 : 4),
          ],
          Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: size,
              fontWeight: FontWeight.w700,
              letterSpacing: compact ? 0 : 0.5,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// The codec and the quality of the file of [track]: the downloaded one when there is one, which may be transcoded, and otherwise the one on the server. A song the server fetches from the internet has the globe of the player. It watches the same download record as the download icon of a row, so it adds no query.
class TrackFormatBadge extends ConsumerWidget {
  const TrackFormatBadge(
    this.track, {
    super.key,
    this.compact = false,
    this.artworkColour = false,
  });

  final Track track;

  /// The short label and the small badge of the rows of a list.
  final bool compact;

  /// Takes the colour of the artwork of the song, as the player does, which extracts the colours of its cover once. For a sheet about one song; the rows of a list take the colour of their page instead.
  final bool artworkColour;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final file = ref.watch(trackFileProvider(track.id)).value;
    final downloaded = file?.status == FileStatus.complete;
    final text = formatLabel(
      describeStoredFormat(
        track,
        downloadPath: downloaded ? file!.path : null,
        downloadSize: downloaded ? file!.size : null,
      ),
      compact: compact,
    );
    if (text.isEmpty) return const SizedBox.shrink();
    return FormatBadge(
      text,
      color: artworkColour
          ? artworkScheme(
              ref,
              track.coverArt,
              Theme.of(context).brightness,
            )?.primary
          : null,
      icon: isExternalId(track.id) ? Icons.public : null,
      compact: compact,
    );
  }
}
