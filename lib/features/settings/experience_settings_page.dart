import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/experience.dart';
import '../../app/providers.dart';
import '../../ui/theme.dart';
import 'setting_controls.dart';
import '../../app/home_layout.dart';
import '../home/shelves.dart';
import 'settings_section.dart';
import '../../ui/widgets/backdrop.dart';
import '../cast/output_sheet.dart';
import '../../l10n/l10n.dart';

class ExperienceSettingsPage extends ConsumerWidget {
  const ExperienceSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Backdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(l10n.experience),
          actions: const [PageOutputButton()],
        ),
        body: ListView(
          children: [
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
            ListTile(
              enabled: ref.watch(artworkColoursProvider),
              title: Text(l10n.whenNothingPlays),
              subtitle: Text(l10n.backgroundBehindPages),
              trailing: DropdownButton<IdleBackground>(
                value: ref.watch(idleBackgroundProvider),
                underline: const SizedBox.shrink(),
                items: [
                  for (final b in IdleBackground.values)
                    DropdownMenuItem(value: b, child: Text(b.label)),
                ],
                onChanged: ref.watch(artworkColoursProvider)
                    ? (b) => ref.read(idleBackgroundProvider.notifier).set(b!)
                    : null,
              ),
            ),
            SwitchListTile(
              title: Text(l10n.titleCoversPlaylists),
              subtitle: Text(l10n.playlistsShowTheirNamePufferfish),
              value: ref.watch(titleCoversProvider),
              onChanged: (v) => ref.read(titleCoversProvider.notifier).set(v),
            ),
            SwitchListTile(
              title: Text(l10n.startUpAnimation),
              subtitle: Text(l10n.pufferfishPlaysWhenAppOpens2),
              value: ref.watch(launchAnimationProvider),
              onChanged: (v) =>
                  ref.read(launchAnimationProvider.notifier).set(v),
            ),
            SettingsSection(l10n.layout),
            ListTile(
              title: Text(l10n.start),
              trailing: DropdownButton<MainTab>(
                value: ref.watch(effectiveStartTabProvider),
                underline: const SizedBox.shrink(),
                items: [
                  for (final t in ref.watch(visibleTabsProvider))
                    DropdownMenuItem(value: t, child: Text(t.label)),
                ],
                onChanged: (t) => ref.read(startTabProvider.notifier).set(t!),
              ),
            ),
            ListTile(
              title: Text(l10n.coverSize),
              trailing: SegmentedButton<CoverSize>(
                showSelectedIcon: false,
                segments: [
                  for (final c in CoverSize.values)
                    ButtonSegment(value: c, label: Text(c.label)),
                ],
                selected: {ref.watch(coverSizeProvider)},
                onSelectionChanged: (s) =>
                    ref.read(coverSizeProvider.notifier).set(s.single),
              ),
            ),
            ListTile(
              title: Text(l10n.interfaceSize),
              subtitle: Text(l10n.textIconsButtonsTogether),
              trailing: DropdownButton<InterfaceSize>(
                value: ref.watch(interfaceSizeProvider),
                underline: const SizedBox.shrink(),
                items: [
                  for (final size in InterfaceSize.values)
                    DropdownMenuItem(value: size, child: Text(size.label)),
                ],
                onChanged: (size) =>
                    ref.read(interfaceSizeProvider.notifier).set(size!),
              ),
            ),
            if (onScreenKeyboardAvailable)
              _Switch(
                provider: onScreenKeyboardProvider,
                title: l10n.screenKeyboard,
                subtitle: l10n.keyboardOpensBottomWindowWhen,
              ),
            SettingsSection(l10n.lists),
            _Switch(
              provider: trackStarsProvider,
              title: l10n.ratings,
              subtitle: l10n.starsSongShowNextTitle,
            ),
            _Switch(
              provider: trackHeartsProvider,
              title: l10n.hearts,
              subtitle: l10n.songsYourLibraryShowHeart,
            ),
            _Switch(
              provider: trackQualityProvider,
              title: l10n.qualityBadges,
              subtitle: l10n.songRowsShowQualityFile,
            ),
            SettingsSection(l10n.player),
            _Switch(
              provider: playerRatingProvider,
              title: l10n.rating,
              subtitle: l10n.starsCurrentSongWhichTap,
            ),
            _Switch(
              provider: playerFormatProvider,
              title: l10n.formatBadges,
              subtitle: l10n.codecQualityWhatPlaysAbove,
            ),
            ListTile(
              title: Text(l10n.waveform),
              subtitle: Text(l10n.loudnessSongSeekBarWhen),
              trailing: DropdownButton<WaveformStyle>(
                value: ref.watch(waveformStyleProvider),
                underline: const SizedBox.shrink(),
                items: [
                  for (final w in WaveformStyle.values)
                    DropdownMenuItem(value: w, child: Text(w.label)),
                ],
                onChanged: (w) =>
                    ref.read(waveformStyleProvider.notifier).set(w!),
              ),
            ),
            _Switch(
              provider: remainingTimeProvider,
              title: l10n.remainingTime,
              subtitle: l10n.timeRightCountsDownOff,
            ),
            _Switch(
              provider: swipeToSkipProvider,
              title: l10n.swipeArtworkSkip,
              subtitle: l10n.swipingSidewaysPlaysNextPrevious,
            ),
            SettingsSection(l10n.tabs),
            _Hint(l10n.twoFiveTabsPressDrag),
            _ToggleList(
              provider: mainTabsProvider,
              label: (t) => t.label,
              icon: (t) => t.icon,
            ),
            SettingsSection(l10n.keyActionLibrary),
            _ToggleList(
              provider: librarySectionsProvider,
              label: (s) => s.title,
              icon: (s) => s.icon,
            ),
            SettingsSection(l10n.keyActionHome),
            SwitchListTile(
              title: Text(l10n.greeting),
              subtitle: Text(l10n.titleHomeGreetsYouTime),
              value: ref.watch(greetingProvider),
              onChanged: (v) => ref.read(greetingProvider.notifier).set(v),
            ),
            SwitchListTile(
              title: Text(l10n.continueListening2),
              subtitle: Text(l10n.homeOpensAlbumYouPlayed),
              value: ref.watch(continueListeningProvider),
              onChanged: (v) =>
                  ref.read(continueListeningProvider.notifier).set(v),
            ),
            const _HomeShelfList(),
          ],
        ),
      ),
    );
  }
}

/// A switch for a [BoolSettingNotifier].
class _Switch extends ConsumerWidget {
  const _Switch({
    required this.provider,
    required this.title,
    required this.subtitle,
  });

  final NotifierProvider<BoolSettingNotifier, bool> provider;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SwitchListTile(
    title: Text(title),
    subtitle: Text(subtitle),
    value: ref.watch(provider),
    onChanged: (v) => ref.read(provider.notifier).set(v),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
    child: Text(text, style: TextStyle(color: context.muted, fontSize: 13)),
  );
}

/// An ordered list of settings: the checkbox shows or hides an entry, pressing and dragging moves it. A checkbox greys out when the change would cross the limits of the list.
/// The shelves of Home, those of the app and those pinned from filters, to order and to show or hide. A pinned shelf can be renamed or removed.
class _HomeShelfList extends ConsumerWidget {
  const _HomeShelfList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(homeLayoutProvider);
    final notifier = ref.read(homeLayoutProvider.notifier);
    final canMix = ref.watch(canMixProvider);
    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: entries.length,
      onReorderItem: notifier.move,
      itemBuilder: (context, i) {
        final entry = entries[i];
        final pinned = entry.pinned;
        return ReorderableDelayedDragStartListener(
          key: ValueKey(entry.key),
          index: i,
          child: CheckboxListTile(
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(entry.label),
            subtitle: pinned != null
                ? Text(l10n.pinned)
                : entry.shelf == HomeShelf.mixes && !canMix
                ? Text(l10n.needsSonicSimilarityServer)
                : entry.canReset
                ? Text(l10n.filterChanged)
                : null,
            value: entry.visible,
            onChanged: (v) => notifier.setVisible(entry.key, v ?? false),
            secondary: pinned == null
                ? null
                : PopupMenuButton<String>(
                    tooltip: l10n.pinnedShelf,
                    onSelected: (action) async {
                      if (action == 'rename') {
                        final name = await askShelfName(
                          context,
                          initial: pinned.title,
                          action: l10n.rename,
                        );
                        if (name != null) {
                          await notifier.rename(pinned.id, name);
                        }
                      } else {
                        await notifier.unpin(pinned.id);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'rename', child: Text(l10n.rename)),
                      PopupMenuItem(
                        value: 'unpin',
                        child: Text(l10n.removeHome),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

class _ToggleList<T extends Enum> extends ConsumerWidget {
  const _ToggleList({required this.provider, required this.label, this.icon});

  final NotifierProvider<OrderedToggleNotifier<T>, List<ToggleItem<T>>>
  provider;
  final String Function(T) label;
  final IconData Function(T)? icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(provider);
    final notifier = ref.read(provider.notifier);
    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: items.length,
      onReorderItem: notifier.move,
      itemBuilder: (context, i) {
        final entry = items[i];
        return ReorderableDelayedDragStartListener(
          key: ValueKey(entry.item),
          index: i,
          child: CheckboxListTile(
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(label(entry.item)),
            secondary: icon == null ? null : Icon(icon!(entry.item)),
            value: entry.visible,
            enabled: notifier.canToggle(entry.item),
            onChanged: (v) => notifier.setVisible(entry.item, v ?? false),
          ),
        );
      },
    );
  }
}
