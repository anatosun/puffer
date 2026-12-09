import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/signal_path_providers.dart';
import '../../data/subsonic/models.dart';
import '../../l10n/l10n.dart';
import '../../playback/signal_path.dart';
import '../../ui/sheets.dart';
import '../../ui/theme.dart';
import 'quality_sheet.dart';
import '../../ui/widgets/artwork.dart';
import '../../ui/widgets/format_badge.dart';
import 'song_info.dart';

/// Opens the signal path of the song that plays, from the format badges of the player, with the streaming quality and the song info a tap further.
Future<void> showSignalPath(BuildContext context, Track track) =>
    showSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _SignalPathSheet(track),
    );

/// The colour of the marker of [mark], from the theme, so it follows the accent the person picked and reads in light and dark mode: the accent for samples passed unchanged, its companion colour for a lossless change, the error colour for a lossy step, and the faint text colour where the app cannot tell.
Color markColor(BuildContext context, StageMark mark) => switch (mark) {
  StageMark.intact => context.colors.primary,
  StageMark.adjusted => context.colors.tertiary,
  StageMark.lossy => context.colors.error,
  StageMark.unknown => context.faint,
};

StageMark _verdictMark(PathVerdict verdict) => switch (verdict) {
  PathVerdict.bitPerfect => StageMark.intact,
  PathVerdict.lossless => StageMark.unknown,
  PathVerdict.adjusted => StageMark.adjusted,
  PathVerdict.lossy => StageMark.lossy,
};

class _SignalPathSheet extends ConsumerWidget {
  const _SignalPathSheet(this.track);

  final Track track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = ref.watch(signalPathProvider);
    final verdict = path?.verdict;
    // The badges take the colour of the artwork of the song, as in the player the sheet opens from.
    final badgeColour = artworkScheme(
      ref,
      track.coverArt,
      Theme.of(context).brightness,
    )?.primary;
    return FormatBadgeColour(
      color: badgeColour,
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.signalPath,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    // The colour says it; screen readers read the verdict.
                    if (verdict != null)
                      Semantics(
                        container: true,
                        label: verdict.label,
                        child: _Dot(
                          markColor(context, _verdictMark(verdict)),
                          size: 14,
                        ),
                      ),
                  ],
                ),
              ),
              if (path != null)
                for (final (i, stage) in path.stages.indexed)
                  _StageRow(
                    stage,
                    first: i == 0,
                    last: i == path.stages.length - 1,
                    badges: [for (final s in path.stages) ?s.badge],
                  ),
              const Divider(height: 24),
              // Offline, nothing streams.
              if (!ref.watch(isOfflineProvider))
                ListTile(
                  leading: const Icon(Icons.tune),
                  title: Text(l10n.streamingQuality),
                  subtitle: Text(ref.watch(streamingQualityProvider).label),
                  trailing: Icon(Icons.chevron_right, color: context.faint),
                  onTap: () {
                    Navigator.pop(context);
                    showQualitySheet(context);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(l10n.songInfo),
                trailing: Icon(Icons.chevron_right, color: context.faint),
                onTap: () {
                  Navigator.pop(context);
                  showSongInfo(context, track);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color, {this.size = 12});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// A stage: its marker on the line that joins the stages, its title, what it does, and a note below.
class _StageRow extends StatelessWidget {
  const _StageRow(
    this.stage, {
    required this.first,
    required this.last,
    this.badges = const [],
  });

  final SignalStage stage;
  final bool first;
  final bool last;

  /// The badges of every stage of the path, whose widest sets the width of the column of badges.
  final List<String> badges;

  @override
  Widget build(BuildContext context) {
    final line = context.subtle;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 48,
            child: Column(
              children: [
                Container(
                  width: 2,
                  height: 14,
                  color: first ? Colors.transparent : line,
                ),
                _Dot(markColor(context, stage.mark)),
                Expanded(
                  child: Container(
                    width: 2,
                    color: last ? Colors.transparent : line,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stage.title,
                          style: TextStyle(fontSize: 12, color: context.muted),
                        ),
                        if (stage.detail.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(stage.detail),
                        ],
                        if (stage.note case final note?)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              note,
                              style: TextStyle(
                                fontSize: 12,
                                color: context.muted,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // The format of the sound at this stage, in the badge of the player, in a column at the right as wide as the widest badge of the path, so the badges of the stages start at the same left edge.
                  if (stage.badge case final badge?) ...[
                    const SizedBox(width: 12),
                    Stack(
                      children: [
                        for (final other in badges)
                          Visibility(
                            visible: false,
                            maintainSize: true,
                            maintainAnimation: true,
                            maintainState: true,
                            child: FormatBadge(
                              other,
                              color: Colors.transparent,
                            ),
                          ),
                        FormatBadge(badge),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
