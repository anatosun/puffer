import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/library_filter.dart';
import 'experience.dart';
import 'providers.dart';

/// A shelf a person pinned to Home from a filter of the library, under a name they chose.
class PinnedShelf {
  const PinnedShelf({
    required this.id,
    required this.title,
    required this.filter,
  });

  final String id;
  final String title;
  final LibraryFilter filter;

  PinnedShelf copyWith({String? title, LibraryFilter? filter}) => PinnedShelf(
    id: id,
    title: title ?? this.title,
    filter: filter ?? this.filter,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'filter': filter.toJson(),
  };

  /// The shelf of [json], or null when its filter is not understood.
  static PinnedShelf? fromJson(Map<String, dynamic> json) {
    final filter = LibraryFilter.fromJson(
      json['filter'] as Map<String, dynamic>,
    );
    return filter == null
        ? null
        : PinnedShelf(
            id: json['id'] as String,
            title: json['title'] as String,
            filter: filter,
          );
  }
}

/// One shelf of Home: one of the app, or one a person pinned. Either way it is a name and a [filter], but for Mixes for you, which has none.
class HomeEntry {
  const HomeEntry.builtIn(
    HomeShelf this.shelf, {
    required this.visible,
    this.changed,
  }) : pinned = null;
  const HomeEntry.pinned(PinnedShelf this.pinned, {required this.visible})
    : shelf = null,
      changed = null;

  final HomeShelf? shelf;
  final PinnedShelf? pinned;
  final bool visible;

  /// The filter the person gave a shelf of the app in place of its own.
  final LibraryFilter? changed;

  LibraryFilter? get filter => pinned?.filter ?? changed ?? shelf!.filter;

  /// Whether the filter can go back to the one of the app.
  bool get canReset => changed != null;

  /// How the order stores it: the name of a shelf of the app, as before pinned shelves existed, or `pin.` and the ID.
  String get key => shelf?.name ?? 'pin.${pinned!.id}';

  String get label => shelf?.label ?? pinned!.title;

  HomeEntry withVisible(bool visible) => shelf != null
      ? HomeEntry.builtIn(shelf!, visible: visible, changed: changed)
      : HomeEntry.pinned(pinned!, visible: visible);

  /// The entry showing [filter]; for a shelf of the app, null brings back its own.
  HomeEntry withFilter(LibraryFilter? filter) => shelf != null
      ? HomeEntry.builtIn(
          shelf!,
          visible: visible,
          changed: filter == shelf!.filter ? null : filter,
        )
      : HomeEntry.pinned(
          pinned!.copyWith(filter: filter ?? pinned!.filter),
          visible: visible,
        );
}

/// The shelves of Home in the order a person chose, shown or hidden: those of the app and those pinned from filters, in one list. The order stays under `experience.homeShelves`, where the shelves of the app always were, so an order set before pinned shelves existed is kept; the pinned shelves are stored under `home.pinnedShelves`, and the filters given to shelves of the app under `home.shelfFilters`.
class HomeLayoutNotifier extends Notifier<List<HomeEntry>> {
  static const orderKey = 'experience.homeShelves';
  static const pinnedKey = 'home.pinnedShelves';
  static const changedKey = 'home.shelfFilters';

  @override
  List<HomeEntry> build() {
    final prefs = ref.read(sharedPreferencesProvider);
    final pinned = <String, PinnedShelf>{};
    try {
      for (final j in jsonDecode(prefs.getString(pinnedKey) ?? '[]') as List) {
        final shelf = PinnedShelf.fromJson(j as Map<String, dynamic>);
        if (shelf != null) pinned[shelf.id] = shelf;
      }
    } on FormatException {
      // Unreadable pinned shelves are left out.
    }
    final changed = <String, LibraryFilter>{};
    try {
      final stored = jsonDecode(
        prefs.getString(changedKey) ?? '{}',
      ) as Map<String, dynamic>;
      for (final MapEntry(:key, :value) in stored.entries) {
        final filter = LibraryFilter.fromJson(value as Map<String, dynamic>);
        if (filter != null) changed[key] = filter;
      }
    } on FormatException {
      // Unreadable changes leave the shelves as the app has them.
    }
    final byName = HomeShelf.values.asNameMap();
    final result = <HomeEntry>[];
    final seen = <String>{};
    for (final stored in prefs.getStringList(orderKey) ?? const <String>[]) {
      final cut = stored.lastIndexOf(':');
      if (cut < 0) continue;
      final key = stored.substring(0, cut);
      final visible = stored.substring(cut + 1) == '1';
      if (!seen.add(key)) continue;
      if (byName[key] case final shelf?) {
        result.add(
          HomeEntry.builtIn(shelf, visible: visible, changed: changed[key]),
        );
      } else if (key.startsWith('pin.')) {
        if (pinned[key.substring(4)] case final p?) {
          result.add(HomeEntry.pinned(p, visible: visible));
        }
      }
    }
    // Shelves of later versions come at the end; Favourites start hidden.
    for (final shelf in HomeShelf.values) {
      if (seen.add(shelf.name)) {
        result.add(
          HomeEntry.builtIn(
            shelf,
            visible: shelf != HomeShelf.starred,
            changed: changed[shelf.name],
          ),
        );
      }
    }
    for (final p in pinned.values) {
      if (seen.add('pin.${p.id}')) {
        result.add(HomeEntry.pinned(p, visible: true));
      }
    }
    return result;
  }

  Future<void> _save(List<HomeEntry> entries) async {
    state = entries;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setStringList(orderKey, [
      for (final e in entries) '${e.key}:${e.visible ? 1 : 0}',
    ]);
    await prefs.setString(
      pinnedKey,
      jsonEncode([
        for (final e in entries)
          if (e.pinned case final p?) p.toJson(),
      ]),
    );
    await prefs.setString(
      changedKey,
      jsonEncode({
        for (final e in entries)
          if (e.changed case final f?) e.key: f.toJson(),
      }),
    );
  }

  /// Shows [filter] on the shelf [key]: a pinned shelf keeps it as its own; a shelf of the app keeps its place and name, and shows the filter until [resetFilter].
  Future<void> setFilter(String key, LibraryFilter filter) =>
      _save([for (final e in state) e.key == key ? e.withFilter(filter) : e]);

  /// Brings back the filter of the app on its shelf [key].
  Future<void> resetFilter(String key) =>
      _save([for (final e in state) e.key == key ? e.withFilter(null) : e]);

  /// The shelf [key], if it is still on Home.
  HomeEntry? entry(String key) {
    for (final e in state) {
      if (e.key == key) return e;
    }
    return null;
  }

  Future<void> move(int from, int to) {
    final entries = [...state];
    entries.insert(to, entries.removeAt(from));
    return _save(entries);
  }

  Future<void> setVisible(String key, bool visible) =>
      _save([for (final e in state) e.key == key ? e.withVisible(visible) : e]);

  /// Pins [filter] as a shelf named [title], at the top of Home, where it shows at once.
  Future<PinnedShelf> pin(String title, LibraryFilter filter) async {
    final shelf = PinnedShelf(
      id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      title: title,
      filter: filter,
    );
    await _save([HomeEntry.pinned(shelf, visible: true), ...state]);
    return shelf;
  }

  Future<void> rename(String id, String title) => _save([
    for (final e in state)
      e.pinned?.id == id
          ? HomeEntry.pinned(
              e.pinned!.copyWith(title: title),
              visible: e.visible,
            )
          : e,
  ]);

  Future<void> unpin(String id) => _save([
    for (final e in state)
      if (e.pinned?.id != id) e,
  ]);

  /// The pinned shelf [id], if it is still pinned.
  PinnedShelf? pinned(String id) {
    for (final e in state) {
      if (e.pinned?.id == id) return e.pinned;
    }
    return null;
  }
}

final homeLayoutProvider =
    NotifierProvider<HomeLayoutNotifier, List<HomeEntry>>(
      HomeLayoutNotifier.new,
    );

/// The filter the shelf [key] shows, null when it has none or is gone, for the sheet that changes it.
final homeShelfFilterProvider = Provider.family<LibraryFilter?, String>((
  ref,
  key,
) {
  for (final e in ref.watch(homeLayoutProvider)) {
    if (e.key == key) return e.filter;
  }
  return null;
});
