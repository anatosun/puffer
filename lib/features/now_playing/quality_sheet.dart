import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/playback_providers.dart';
import '../../app/providers.dart';
import '../../downloads/download_settings.dart';
import '../../ui/messages.dart';
import '../../ui/theme.dart';
import '../../ui/sheets.dart';
import '../../l10n/l10n.dart';

/// Opens the streaming quality of the current network, from the format badges of the player.
Future<void> showQualitySheet(BuildContext context) =>
    showSheet<void>(context: context, builder: (_) => const _QualitySheet());

class _QualitySheet extends ConsumerWidget {
  const _QualitySheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cellular = ref.watch(onCellularProvider);
    final quality = ref.watch(streamingQualityProvider);
    final source = ref.watch(playingSourceProvider);
    final note = switch (source) {
      PlayingSource.musicAssistant => l10n.musicAssistantFetchesOriginalFile,
      PlayingSource.download => l10n.songPlaysDownloadQualityDownloads,
      _ => l10n.originalPlaysFileServerOthers,
    };
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(
              cellular
                  ? l10n.streamingQualityOnCellular
                  : l10n.streamingQualityOnWifi,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              note,
              style: TextStyle(color: context.muted, fontSize: 13),
            ),
          ),
          RadioGroup<DownloadQuality>(
            groupValue: quality,
            onChanged: (value) {
              if (value == null) return;
              Navigator.pop(context);
              final set = ref.read(setStreamingQualityProvider);
              runPlayback(() => set(value));
            },
            child: Column(
              children: [
                for (final q in DownloadQuality.values)
                  RadioListTile<DownloadQuality>(
                    value: q,
                    title: Text(q.label),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
