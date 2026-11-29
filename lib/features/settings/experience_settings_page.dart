import 'package:flutter/material.dart';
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

class ExperienceSettingsPage extends ConsumerWidget {
  const ExperienceSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Backdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Experience'),
          actions: const [PageOutputButton()],
        ),
        body: ListView(
          children: [
            const SettingsSection('Appearance'),
            const ThemeModePicker(),
            const AccentPicker(),
            SwitchListTile(
              title: const Text('Colours from artwork'),
              subtitle: const Text(
                'Album pages and the player take their colours from the album artwork',
              ),
              value: ref.watch(artworkColoursProvider),
              onChanged: (v) =>
                  ref.read(artworkColoursProvider.notifier).set(v),
            ),
            ListTile(
              enabled: ref.watch(artworkColoursProvider),
              title: const Text('When nothing plays'),
              subtitle: const Text('The background behind the pages'),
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
              title: const Text('Title covers for playlists'),
              subtitle: const Text(
                'Playlists show their name and the pufferfish in the colours of the theme, in place of their artwork',
              ),
              value: ref.watch(titleCoversProvider),
              onChanged: (v) => ref.read(titleCoversProvider.notifier).set(v),
            ),
            SwitchListTile(
              title: const Text('Start-up animation'),
              subtitle: const Text(
                'The pufferfish plays when the app opens. Applies at the next start',
              ),
              value: ref.watch(launchAnimationProvider),
              onChanged: (v) =>
                  ref.read(launchAnimationProvider.notifier).set(v),
            ),
            const SettingsSection('Layout'),
            ListTile(
              title: const Text('Start on'),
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
              title: const Text('Cover size'),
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
              title: const Text('Interface size'),
              subtitle: const Text('Text, icons and buttons together'),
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
                title: 'On-screen keyboard',
                subtitle: 'A keyboard opens at the bottom of the window when a text field is tapped, for a touchscreen without a keyboard',
              ),
            const SettingsSection('Lists'),
            _Switch(
              provider: trackStarsProvider,
              title: 'Ratings',
              subtitle: 'The stars of a song show next to its title in albums, playlists, search results and the queue',
            ),
            _Switch(
              provider: trackHeartsProvider,
              title: 'Hearts',
              subtitle: 'Songs in your library show a heart at the right edge of their row',
            ),
            const SettingsSection('Player'),
            _Switch(
              provider: playerRatingProvider,
              title: 'Rating',
              subtitle: 'The stars of the current song, which a tap changes',
            ),
            _Switch(
              provider: playerFormatProvider,
              title: 'Format badges',
              subtitle:
                  'The codec and the quality of what plays, above the title',
            ),
            ListTile(
              title: const Text('Waveform'),
              subtitle: const Text(
                'The loudness of the song in the seek bar, when the server offers it',
              ),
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
              title: 'Remaining time',
              subtitle: 'The time on the right counts down; off, it shows the length of the song',
            ),
            _Switch(
              provider: swipeToSkipProvider,
              title: 'Swipe the artwork to skip',
              subtitle: 'Swiping sideways plays the next or previous song',
            ),
            const SettingsSection('Tabs'),
            const _Hint('From two to five tabs. Press and drag to reorder.'),
            _ToggleList(
              provider: mainTabsProvider,
              label: (t) => t.label,
              icon: (t) => t.icon,
            ),
            const SettingsSection('Library'),
            _ToggleList(
              provider: librarySectionsProvider,
              label: (s) => s.title,
              icon: (s) => s.icon,
            ),
            const SettingsSection('Home'),
            SwitchListTile(
              title: const Text('Greeting'),
              subtitle: const Text(
                'The title of Home greets you by the time of day',
              ),
              value: ref.watch(greetingProvider),
              onChanged: (v) => ref.read(greetingProvider.notifier).set(v),
            ),
            SwitchListTile(
              title: const Text('Continue listening'),
              subtitle: const Text('Home opens with the album you played last'),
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
                ? const Text('Pinned')
                : entry.shelf == HomeShelf.mixes && !canMix
                ? const Text('Needs sonic similarity on the server')
                : entry.canReset
                ? const Text('Filter changed')
                : null,
            value: entry.visible,
            onChanged: (v) => notifier.setVisible(entry.key, v ?? false),
            secondary: pinned == null
                ? null
                : PopupMenuButton<String>(
                    tooltip: 'Pinned shelf',
                    onSelected: (action) async {
                      if (action == 'rename') {
                        final name = await askShelfName(
                          context,
                          initial: pinned.title,
                          action: 'Rename',
                        );
                        if (name != null) {
                          await notifier.rename(pinned.id, name);
                        }
                      } else {
                        await notifier.unpin(pinned.id);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'rename', child: Text('Rename')),
                      PopupMenuItem(
                        value: 'unpin',
                        child: Text('Remove from Home'),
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
