import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/library_filter.dart';
import 'providers.dart';
import 'provisioning.dart';
import '../l10n/l10n.dart';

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
  wallpaper(Color(0xFFE5A00D)),
  amber(Color(0xFFE5A00D)),
  coral(Color(0xFFFF6B5A)),
  rose(Color(0xFFE5487B)),
  violet(Color(0xFF8C6CF0)),
  blue(Color(0xFF3D8BF2)),
  teal(Color(0xFF1FB5A3)),
  green(Color(0xFF4CAF50));

  const AccentColour(this.color);

  /// The name shown, in the language of the app.
  String get label => switch (this) {
    AccentColour.wallpaper => l10n.accentColourWallpaper,
    AccentColour.amber => l10n.accentColourAmber,
    AccentColour.coral => l10n.accentColourCoral,
    AccentColour.rose => l10n.accentColourRose,
    AccentColour.violet => l10n.accentColourViolet,
    AccentColour.blue => l10n.accentColourBlue,
    AccentColour.teal => l10n.accentColourTeal,
    AccentColour.green => l10n.accentColourGreen,
  };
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
  home('/home', Icons.home_outlined, Icons.home),
  library('/library', Icons.library_music_outlined, Icons.library_music),
  search('/search', Icons.search, Icons.search),
  playlists(
    '/library/playlists',
    Icons.queue_music_outlined,
    Icons.queue_music,
  ),
  artists('/library/artists', Icons.mic_none, Icons.mic),
  albums('/library/albums', Icons.album_outlined, Icons.album),
  downloaded(
    '/library/downloaded',
    Icons.arrow_circle_down_outlined,
    Icons.arrow_circle_down,
  );

  const MainTab(this.path, this.icon, this.selectedIcon);

  /// The name shown, in the language of the app.
  String get label => switch (this) {
    MainTab.home => l10n.mainTabHome,
    MainTab.library => l10n.mainTabLibrary,
    MainTab.search => l10n.mainTabSearch,
    MainTab.playlists => l10n.mainTabPlaylists,
    MainTab.artists => l10n.mainTabArtists,
    MainTab.albums => l10n.mainTabAlbums,
    MainTab.downloaded => l10n.mainTabDownloaded,
  };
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
  accent,
  lastPlayed,
  none;

  /// The name shown, in the language of the app.
  String get label => switch (this) {
    IdleBackground.accent => l10n.idleBackgroundAccent,
    IdleBackground.lastPlayed => l10n.idleBackgroundLastPlayed,
    IdleBackground.none => l10n.idleBackgroundNone,
  };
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
  small(130, 120),
  medium(180, 150),
  large(240, 190);

  const CoverSize(this.gridWidth, this.shelfWidth);

  /// The name shown, in the language of the app.
  String get label => switch (this) {
    CoverSize.small => l10n.coverSizeSmall,
    CoverSize.medium => l10n.coverSizeMedium,
    CoverSize.large => l10n.coverSizeLarge,
  };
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
  smallest(0.8),
  smaller(0.9),
  standard(1),
  larger(1.15),
  large(1.3),
  largest(1.5);

  const InterfaceSize(this.scale);

  /// The name shown, in the language of the app.
  String get label => switch (this) {
    InterfaceSize.smallest => l10n.interfaceSizeSmallest,
    InterfaceSize.smaller => l10n.interfaceSizeSmaller,
    InterfaceSize.standard => l10n.interfaceSizeStandard,
    InterfaceSize.larger => l10n.interfaceSizeLarger,
    InterfaceSize.large => l10n.interfaceSizeLarge,
    InterfaceSize.largest => l10n.interfaceSizeLargest,
  };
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
  recent(AlbumFilter(source: AlbumSource.recent)),

  /// Mixes of songs that sound like the person's, only where the server has sonic similarity. Not a filter.
  mixes(null),
  newest(AlbumFilter(source: AlbumSource.newest)),
  playlists(PlaylistFilter()),
  frequent(AlbumFilter(source: AlbumSource.frequent)),
  random(AlbumFilter(source: AlbumSource.random)),
  starred(AlbumFilter(source: AlbumSource.favourites)),
  downloaded(AlbumFilter(source: AlbumSource.downloaded));

  const HomeShelf(this.filter);

  /// The name shown, in the language of the app.
  String get label => switch (this) {
    HomeShelf.recent => l10n.homeShelfRecent,
    HomeShelf.mixes => l10n.homeShelfMixes,
    HomeShelf.newest => l10n.homeShelfNewest,
    HomeShelf.playlists => l10n.homeShelfPlaylists,
    HomeShelf.frequent => l10n.homeShelfFrequent,
    HomeShelf.random => l10n.homeShelfRandom,
    HomeShelf.starred => l10n.homeShelfStarred,
    HomeShelf.downloaded => l10n.homeShelfDownloaded,
  };

  /// What the shelf shows unless the person changed it.
  final LibraryFilter? filter;
}

/// A section of the Library tab.
enum LibrarySection {
  playlists(Icons.queue_music),
  artists(Icons.mic_none),
  albums(Icons.album_outlined),
  genres(Icons.category_outlined),
  years(Icons.calendar_month_outlined),
  songs(Icons.music_note_outlined);

  const LibrarySection(this.icon);

  /// The name shown, in the language of the app.
  String get title => switch (this) {
    LibrarySection.playlists => l10n.librarySectionPlaylists,
    LibrarySection.artists => l10n.librarySectionArtists,
    LibrarySection.albums => l10n.librarySectionAlbums,
    LibrarySection.genres => l10n.librarySectionGenres,
    LibrarySection.years => l10n.librarySectionYears,
    LibrarySection.songs => l10n.librarySectionSongs,
  };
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
  smooth,
  detailed,
  off;

  /// The name shown, in the language of the app.
  String get label => switch (this) {
    WaveformStyle.smooth => l10n.waveformStyleSmooth,
    WaveformStyle.detailed => l10n.waveformStyleDetailed,
    WaveformStyle.off => l10n.waveformStyleOff,
  };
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
