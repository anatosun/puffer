import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/experience.dart';
import '../../app/providers.dart';
import '../../app/setup.dart';
import '../../downloads/download_settings.dart';
import '../../ui/theme.dart';
import '../settings/setting_controls.dart';
import '../settings/settings_section.dart';
import '../../l10n/l10n.dart';

/// The last step of the first setup: the options a person most likely wants to choose at once. Each control is the one in Settings, so a choice here shows there, and each already holds its default, so Continue with nothing changed keeps the defaults.
class PreferencesSetupPage extends ConsumerWidget {
  const PreferencesSetupPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void done() {
      ref.read(setupPreferencesOfferedProvider.notifier).set(true);
      context.go(nextSetupPage(ref.read));
    }

    final downloads = ref.watch(downloadSettingsProvider);
    final updater = ref.read(downloadSettingsUpdaterProvider);
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    children: [
                      Text(
                        l10n.makeYours,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Text(
                          l10n.youCanChangeAllThese,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: context.muted),
                        ),
                      ),
                      SettingsSection(l10n.appearance),
                      const ThemeModePicker(),
                      const AccentPicker(),
                      SwitchListTile(
                        title: Text(l10n.coloursArtwork),
                        subtitle: Text(l10n.albumPagesPlayerTakeTheir),
                        value: ref.watch(artworkColoursProvider),
                        onChanged: (v) =>
                            ref.read(artworkColoursProvider.notifier).set(v),
                      ),
                      SwitchListTile(
                        title: Text(l10n.startUpAnimation),
                        subtitle: Text(l10n.pufferfishPlaysWhenAppOpens),
                        value: ref.watch(launchAnimationProvider),
                        onChanged: (v) =>
                            ref.read(launchAnimationProvider.notifier).set(v),
                      ),
                      SettingsSection(l10n.streamingQuality),
                      StreamingQualityTile(
                        l10n.prefetchModeWifi,
                        wifiQualityProvider,
                      ),
                      StreamingQualityTile(
                        l10n.cellular,
                        cellularQualityProvider,
                      ),
                      SettingsSection(l10n.downloads),
                      ListTile(
                        title: Text(l10n.downloadQuality),
                        trailing: DropdownButton<DownloadQuality>(
                          value: downloads.quality,
                          underline: const SizedBox.shrink(),
                          items: [
                            for (final q in DownloadQuality.values)
                              DropdownMenuItem(value: q, child: Text(q.label)),
                          ],
                          onChanged: (q) =>
                              updater.update(downloads.copyWith(quality: q)),
                        ),
                      ),
                      SwitchListTile(
                        title: Text(l10n.downloadOverCellular),
                        value: downloads.overCellular,
                        onChanged: (v) =>
                            updater.update(downloads.copyWith(overCellular: v)),
                      ),
                      SwitchListTile(
                        title: Text(l10n.automaticDownloads),
                        subtitle: Text(l10n.downloadSongsAlbumsArtistsWhen),
                        value: downloads.automaticDownloads,
                        onChanged: (v) => updater.update(
                          downloads.copyWith(automaticDownloads: v),
                        ),
                      ),
                      SettingsSection(l10n.listeningHistory),
                      SwitchListTile(
                        title: Text(l10n.reportPlaysServer),
                        subtitle: Text(l10n.keepsRecentlyPlayedMostPlayed),
                        value: ref.watch(scrobblingProvider),
                        onChanged: (v) =>
                            ref.read(scrobblingProvider.notifier).set(v),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton(
                    onPressed: done,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: Text(l10n.continueText),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
