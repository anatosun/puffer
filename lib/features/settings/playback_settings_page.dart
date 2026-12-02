import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/playback_providers.dart';
import '../../app/providers.dart';
import '../../playback/prefetch_cache.dart';
import '../../playback/replay_gain.dart';
import 'setting_controls.dart';
import 'settings_section.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/backdrop.dart';
import '../cast/output_sheet.dart';
import '../../l10n/l10n.dart';

class PlaybackSettingsPage extends ConsumerWidget {
  const PlaybackSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Backdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(l10n.playback),
          actions: const [PageOutputButton()],
        ),
        body: ListView(
          children: [
            SettingsSection(l10n.streamingQuality),
            StreamingQualityTile(l10n.prefetchModeWifi, wifiQualityProvider),
            StreamingQualityTile(l10n.cellular, cellularQualityProvider),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                l10n.downloadedMusicAlwaysPlaysFile,
                style: TextStyle(fontSize: 13),
              ),
            ),
            SettingsSection(l10n.songsAhead),
            ListTile(
              title: Text(l10n.fetchUpcomingSongs),
              subtitle: Text(l10n.songPlaysNextThreeAre),
              trailing: DropdownButton<PrefetchMode>(
                value: ref.watch(prefetchModeProvider),
                underline: const SizedBox.shrink(),
                items: [
                  for (final m in PrefetchMode.values)
                    DropdownMenuItem(value: m, child: Text(m.label)),
                ],
                onChanged: (m) =>
                    ref.read(prefetchModeProvider.notifier).set(m!),
              ),
            ),
            ListTile(
              title: Text(l10n.spaceSongsAhead),
              subtitle: Text(l10n.aboveSongsPlayedLongestAgo),
              trailing: DropdownButton<int>(
                value: ref.watch(prefetchLimitProvider),
                underline: const SizedBox.shrink(),
                items: [
                  for (final b in prefetchLimits)
                    DropdownMenuItem(value: b, child: Text(formatBytes(b))),
                ],
                onChanged: (b) =>
                    ref.read(prefetchLimitProvider.notifier).set(b!),
              ),
            ),
            ListTile(
              title: Text(l10n.clearSongsAhead),
              subtitle: Text(switch (ref.watch(prefetchSizeProvider)) {
                AsyncData(:final value) => '${formatBytes(value)} in use',
                _ => '…',
              }),
              onTap: () => ref.read(clearPrefetchCacheProvider)(),
            ),
            SettingsSection(l10n.loudness),
            ListTile(
              title: Text(l10n.normaliseVolume),
              subtitle: Text(l10n.usesReplaygainValuesServerReports),
              trailing: DropdownButton<ReplayGainMode>(
                value: ref.watch(replayGainProvider),
                underline: const SizedBox.shrink(),
                items: [
                  for (final m in ReplayGainMode.values)
                    DropdownMenuItem(value: m, child: Text(m.label)),
                ],
                onChanged: (m) => ref.read(replayGainProvider.notifier).set(m!),
              ),
            ),
            SettingsSection(l10n.transitions),
            ListTile(
              title: Text(l10n.crossfade),
              subtitle: Text(l10n.oneSongFadesIntoNext),
              trailing: DropdownButton<int>(
                value: ref.watch(crossfadeProvider),
                underline: const SizedBox.shrink(),
                items: [
                  for (final s in CrossfadeNotifier.choices)
                    DropdownMenuItem(
                      value: s,
                      child: Text(s == 0 ? l10n.replayGainModeOff : '$s s'),
                    ),
                ],
                onChanged: (s) => ref.read(crossfadeProvider.notifier).set(s!),
              ),
            ),
            // Endless radio picks songs that sound alike, which needs the `sonicSimilarity` extension.
            if (ref.watch(canMixProvider))
              SwitchListTile(
                title: Text(l10n.endlessRadio),
                subtitle: Text(l10n.whenQueueReachesLastSong),
                value: ref.watch(endlessRadioProvider),
                onChanged: (v) =>
                    ref.read(endlessRadioProvider.notifier).set(v),
              ),
            SettingsSection(l10n.listeningHistory),
            SwitchListTile(
              title: Text(l10n.reportPlaysServer),
              subtitle: Text(l10n.keepsRecentlyPlayedMostPlayed),
              value: ref.watch(scrobblingProvider),
              onChanged: (v) => ref.read(scrobblingProvider.notifier).set(v),
            ),
            if (ref.watch(maCredentialsProvider) != null)
              SwitchListTile(
                title: Text(l10n.alsoMusicAssistant),
                subtitle: Text(l10n.reportsWhatPlaysMusicAssistant),
                value:
                    ref.watch(scrobblingProvider) &&
                    ref.watch(maScrobblingProvider),
                onChanged: ref.watch(scrobblingProvider)
                    ? (v) => ref.read(maScrobblingProvider.notifier).set(v)
                    : null,
              ),
          ],
        ),
      ),
    );
  }
}
