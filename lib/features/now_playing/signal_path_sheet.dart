import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/signal_path_providers.dart';
import '../../data/subsonic/models.dart';
import '../../l10n/l10n.dart';
import '../../playback/signal_path.dart';
import '../../ui/sheets.dart';
import '../../ui/theme.dart';
import 'quality_sheet.dart';
import 'song_info.dart';

/// Opens the signal path of the song that plays, from the format badges of the player, with the streaming quality and the song info a tap further.
Future<void> showSignalPath(BuildContext context, Track track) =>
    showSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _SignalPathSheet(track),
    );

/// The colour of the marker of [mark]: green for samples passed unchanged, amber for a lossless change, red for a lossy step, and the faint text colour where the app cannot tell.
Color markColor(BuildContext context, StageMark mark) => switch (mark) {
  StageMark.intact => const Color(0xFF4CD07D),
  StageMark.adjusted => const Color(0xFFFFB84D),
  StageMark.lossy => const Color(0xFFFF6B5E),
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
    return SafeArea(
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
                  if (verdict != null)
                    _Marked(
                      verdict.label,
                      color: markColor(context, _verdictMark(verdict)),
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
                ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  for (final (mark, label) in [
                    (StageMark.intact, l10n.signalPathBitPerfect),
                    (StageMark.adjusted, l10n.signalPathAdjusted),
                    (StageMark.lossy, l10n.signalPathLossy),
                  ])
                    _Marked(
                      label,
                      color: markColor(context, mark),
                      small: true,
                    ),
                ],
              ),
            ),
            const Divider(height: 16),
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
    );
  }
}

/// A coloured dot before [label].
class _Marked extends StatelessWidget {
  const _Marked(this.label, {required this.color, this.small = false});

  final String label;
  final Color color;
  final bool small;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _Dot(color, size: small ? 8 : 10),
      const SizedBox(width: 6),
      Text(
        label,
        style: TextStyle(
          fontSize: small ? 12 : 14,
          color: small ? context.muted : null,
        ),
      ),
    ],
  );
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
  const _StageRow(this.stage, {required this.first, required this.last});

  final SignalStage stage;
  final bool first;
  final bool last;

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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    stage.title,
                    style: TextStyle(fontSize: 12, color: context.muted),
                  ),
                  const SizedBox(height: 2),
                  Text(stage.detail),
                  if (stage.note case final note?)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        note,
                        style: TextStyle(fontSize: 12, color: context.muted),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
