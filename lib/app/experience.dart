import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/library_filter.dart';
import 'providers.dart';
import 'provisioning.dart';

/// An enum setting stored by name under [key].
class EnumSettingNotifier<T extends Enum> extends Notifier<T> {
  EnumSettingNotifier(this.key, this.values, this.defaultValue);

  final String key;
  final List<T> values;
  final T defaultValue;

  @override
  T build() =>
      values.asNameMap()[ref.read(sharedPreferencesProvider).getString(key)] ??
      defaultValue;

  Future<void> set(T value) async {
    state = value;
    await ref.read(sharedPreferencesProvider).setString(key, value.name);
  }
}

enum AccentColour {
  /// The colour of the wallpaper on Android 12 and later (Material You), amber elsewhere.
  wallpaper('Wallpaper', Color(0xFFE5A00D)),
  amber('Amber', Color(0xFFE5A00D)),
  coral('Coral', Color(0xFFFF6B5A)),
  rose('Rose', Color(0xFFE5487B)),
  violet('Violet', Color(0xFF8C6CF0)),
  blue('Blue', Color(0xFF3D8BF2)),
  teal('Teal', Color(0xFF1FB5A3)),
  green('Green', Color(0xFF4CAF50));

  const AccentColour(this.label, this.color);

  final String label;
  final Color color;
}

final accentProvider =
    NotifierProvider<EnumSettingNotifier<AccentColour>, AccentColour>(
      () => EnumSettingNotifier(
        'experience.accent',
        AccentColour.values,
        AccentColour.amber,
      ),
    );

/// A tab of the navigation bar. Home, Library and Search show by default; the others open a library list straight from the bar.
enum MainTab {
  home('Home', '/home', Icons.home_outlined, Icons.home),
  library(
    'Library',
    '/library',
    Icons.library_music_outlined,
    Icons.library_music,
  ),
  search('Search', '/search', Icons.search, Icons.search),
  playlists(
    'Playlists',
    '/library/playlists',
    Icons.queue_music_outlined,
    Icons.queue_music,
  ),
  artists('Artists', '/library/artists', Icons.mic_none, Icons.mic),
  albums('Albums', '/library/albums', Icons.album_outlined, Icons.album),
  downloaded(
    'Downloaded',
    '/library/downloaded',
    Icons.arrow_circle_down_outlined,
    Icons.arrow_circle_down,
  );

  const MainTab(this.label, this.path, this.icon, this.selectedIcon);

  final String label;
  final String path;
  final IconData icon;
  final IconData selectedIcon;
}

/// The tab whose path is the longest prefix of [location], so `/library/playlists` belongs to Playlists when that tab shows and to Library otherwise. Settings open from the library and belong to it.
MainTab? tabFor(String location, List<MainTab> tabs) {
  if (location.startsWith('/settings')) location = '/library';
  MainTab? best;
  for (final tab in tabs) {
    final match = location == tab.path || location.startsWith('${tab.path}/');
    if (match && (best == null || tab.path.length > best.path.length)) {
      best = tab;
    }
  }
  return best;
}

/// The tab the app opens on, stored by name. [effectiveStartTabProvider] falls back to the first shown tab when this one is hidden.
final startTabProvider =
    NotifierProvider<EnumSettingNotifier<MainTab>, MainTab>(
      () => EnumSettingNotifier(
        'experience.startTab',
        MainTab.values,
        MainTab.home,
      ),
    );

final effectiveStartTabProvider = Provider<MainTab>((ref) {
  final start = ref.watch(startTabProvider);
  final tabs = ref.watch(visibleTabsProvider);
  return tabs.contains(start) ? start : tabs.first;
});

/// The background of the pages when nothing is playing.
enum IdleBackground {
  accent('Accent colour'),
  lastPlayed('Last played album'),
  none('None');

  const IdleBackground(this.label);

  final String label;
}

final idleBackgroundProvider =
    NotifierProvider<EnumSettingNotifier<IdleBackground>, IdleBackground>(
      () => EnumSettingNotifier(
        'experience.idleBackground',
        IdleBackground.values,
        IdleBackground.accent,
      ),
    );

/// Cover size of album grids and shelves: the target column width of grids and the card width of shelves.
enum CoverSize {
  small('Small', 130, 120),
  medium('Medium', 180, 150),
  large('Large', 240, 190);

  const CoverSize(this.label, this.gridWidth, this.shelfWidth);

  final String label;
  final double gridWidth;
  final double shelfWidth;

  int columns(double available) => (available / gridWidth).floor().clamp(2, 8);
}

final coverSizeProvider =
    NotifierProvider<EnumSettingNotifier<CoverSize>, CoverSize>(
      () => EnumSettingNotifier(
        'experience.coverSize',
        CoverSize.values,
        CoverSize.medium,
      ),
    );

/// The size of the whole interface, text, icons and touch targets together: larger on a small screen of many pixels, such as a five-inch panel of a Raspberry Pi, smaller to fit more on a large one.
enum InterfaceSize {
  smallest('80 %', 0.8),
  smaller('90 %', 0.9),
  standard('100 %', 1),
  larger('115 %', 1.15),
  large('130 %', 1.3),
  largest('150 %', 1.5);

  const InterfaceSize(this.label, this.scale);

  final String label;
  final double scale;
}

final interfaceSizeProvider =
    NotifierProvider<EnumSettingNotifier<InterfaceSize>, InterfaceSize>(
      () => EnumSettingNotifier(
        'experience.interfaceSize',
        InterfaceSize.values,
        InterfaceSize.standard,
      ),
    );

/// Whether this platform can show the keyboard of the app: the desktop, where a touchscreen has no keyboard of the system. Phones keep their own.
bool get onScreenKeyboardAvailable => Platform.isLinux || Platform.isWindows;

/// The keyboard of the app for text fields, on by default on a kiosk, which has a touchscreen and often no keyboard.
final onScreenKeyboardProvider = NotifierProvider<BoolSettingNotifier, bool>(
  () => BoolSettingNotifier('experience.onScreenKeyboard', isKiosk),
);

/// A shelf of Home that the app offers. Each but Mixes for you is a [filter], which the person can change ([HomeLayoutNotifier.setFilter]); the shelf keeps its place and its name.
enum HomeShelf {
  recent('Recently played', AlbumFilter(source: AlbumSource.recent)),

  /// Mixes of songs that sound like the person's, only where the server has sonic similarity. Not a filter.
  mixes('Mixes for you', null),
  newest('Recently added', AlbumFilter(source: AlbumSource.newest)),
  playlists('Recent playlists', PlaylistFilter()),
  frequent('Most played', AlbumFilter(source: AlbumSource.frequent)),
  random('Discover', AlbumFilter(source: AlbumSource.random)),
  starred('Favourites', AlbumFilter(source: AlbumSource.favourites)),
  downloaded('Downloaded', AlbumFilter(source: AlbumSource.downloaded));

  const HomeShelf(this.label, this.filter);

  final String label;

  /// What the shelf shows unless the person changed it.
  final LibraryFilter? filter;
}

/// A section of the Library tab.
enum LibrarySection {
  playlists('Playlists', Icons.queue_music),
  artists('Artists', Icons.mic_none),
  albums('Albums', Icons.album_outlined),
  genres('Genres', Icons.category_outlined),
  years('Years', Icons.calendar_month_outlined),
  songs('Songs', Icons.music_note_outlined);

  const LibrarySection(this.title, this.icon);

  final String title;
  final IconData icon;
}

/// An entry of an ordered list a person arranges, shown or hidden.
class ToggleItem<T> {
  const ToggleItem(this.item, {required this.visible});

  final T item;
  final bool visible;
}

/// The values of [T] in the order a person chose, each shown or hidden, stored under [key] as `name:1` or `name:0` entries. Values added in later versions appear at the end, shown when [shownByDefault] says so. Hiding stops at [minVisible] shown entries and showing at [maxVisible]; entries that [locked] names always show.
class OrderedToggleNotifier<T extends Enum>
    extends Notifier<List<ToggleItem<T>>> {
  OrderedToggleNotifier(
    this.key,
    this.values, {
    required this.shownByDefault,
    this.minVisible = 0,
    this.maxVisible,
    this.locked,
  });

  final String key;
  final List<T> values;
  final bool Function(T) shownByDefault;
  final int minVisible;
  final int? maxVisible;
  final bool Function(T)? locked;

  @override
  List<ToggleItem<T>> build() {
    final stored =
        ref.read(sharedPreferencesProvider).getStringList(key) ?? const [];
    final byName = values.asNameMap();
    final result = <ToggleItem<T>>[];
    for (final entry in stored) {
      final [name, visible] = entry.split(':');
      final item = byName[name];
      if (item != null && result.every((s) => s.item != item)) {
        result.add(
          ToggleItem(
            item,
            visible: visible == '1' || (locked?.call(item) ?? false),
          ),
        );
      }
    }
    for (final item in values) {
      if (result.every((s) => s.item != item)) {
        result.add(ToggleItem(item, visible: shownByDefault(item)));
      }
    }
    return result;
  }

  int get _visibleCount => state.where((s) => s.visible).length;

  /// Whether [item] can be shown or hidden without crossing the limits.
  bool canToggle(T item) {
    final visible = state.firstWhere((s) => s.item == item).visible;
    if (locked?.call(item) ?? false) return false;
    return visible
        ? _visibleCount > minVisible
        : maxVisible == null || _visibleCount < maxVisible!;
  }

  Future<void> _save(List<ToggleItem<T>> items) async {
    state = items;
    await ref.read(sharedPreferencesProvider).setStringList(key, [
      for (final s in items) '${s.item.name}:${s.visible ? 1 : 0}',
    ]);
  }

  Future<void> move(int from, int to) {
    final items = [...state];
    items.insert(to, items.removeAt(from));
    return _save(items);
  }

  Future<void> setVisible(T item, bool visible) async {
    final current = state.firstWhere((s) => s.item == item).visible;
    if (current == visible || !canToggle(item)) return;
    await _save([
      for (final s in state)
        s.item == item ? ToggleItem(item, visible: visible) : s,
    ]);
  }
}

/// The tabs of the navigation bar in order: from two to five shown, as the Material navigation bar allows. Library always shows, since Settings open from it.
final mainTabsProvider =
    NotifierProvider<OrderedToggleNotifier<MainTab>, List<ToggleItem<MainTab>>>(
      () => OrderedToggleNotifier(
        'experience.mainTabs',
        MainTab.values,
        shownByDefault: (t) =>
            t == MainTab.home || t == MainTab.library || t == MainTab.search,
        minVisible: 2,
        maxVisible: 5,
        locked: (t) => t == MainTab.library,
      ),
    );

final visibleTabsProvider = Provider<List<MainTab>>((ref) {
  final tabs = [
    for (final t in ref.watch(mainTabsProvider))
      if (t.visible) t.item,
  ];
  return tabs.length >= 2
      ? tabs
      : const [MainTab.home, MainTab.library, MainTab.search];
});

/// The sections of the Library tab in order, each shown or hidden.
final librarySectionsProvider =
    NotifierProvider<
      OrderedToggleNotifier<LibrarySection>,
      List<ToggleItem<LibrarySection>>
    >(
      () => OrderedToggleNotifier(
        'experience.librarySections',
        LibrarySection.values,
        shownByDefault: (_) => true,
      ),
    );

// ------------------------------------------------------------ player

/// The codec and quality badges above the title in the player.
final playerFormatProvider = NotifierProvider<BoolSettingNotifier, bool>(
  () => BoolSettingNotifier('experience.playerFormat', true),
);

/// The time on the right of the seek bar counts down what remains; otherwise it shows the length of the song.
final remainingTimeProvider = NotifierProvider<BoolSettingNotifier, bool>(
  () => BoolSettingNotifier('experience.remainingTime', true),
);

/// The animated pufferfish over the first screen when the app starts cold, after the first setup. It is off unless the person turns it on; [playLaunchAnimationProvider] plays it during the setup whatever this says.
final launchAnimationProvider = NotifierProvider<BoolSettingNotifier, bool>(
  () => BoolSettingNotifier('experience.launchAnimation', false),
);

/// Whether the launch animation plays at this start: while nobody is signed in, as during the first setup, and afterwards only when [launchAnimationProvider] is on.
final playLaunchAnimationProvider = Provider<bool>(
  (ref) =>
      ref.read(credentialsProvider) == null ||
      ref.read(launchAnimationProvider),
);

/// Swiping the artwork sideways skips to the next or previous song.
final swipeToSkipProvider = NotifierProvider<BoolSettingNotifier, bool>(
  () => BoolSettingNotifier('experience.swipeToSkip', true),
);

/// How the seek bar draws the loudness of the song, when the server offers waveforms.
enum WaveformStyle {
  smooth('Smooth'),
  detailed('Detailed'),
  off('Off');

  const WaveformStyle(this.label);

  final String label;
}

final waveformStyleProvider =
    NotifierProvider<EnumSettingNotifier<WaveformStyle>, WaveformStyle>(
      () => EnumSettingNotifier(
        'experience.waveformStyle',
        WaveformStyle.values,
        WaveformStyle.smooth,
      ),
    );

/// Playlists show a cover made of their name and the pufferfish, in the colours of the theme, in place of their artwork.
final titleCoversProvider = NotifierProvider<BoolSettingNotifier, bool>(
  () => BoolSettingNotifier('experience.playlistTitleCovers', false),
);
