import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/app/experience.dart';
import 'package:puffer/app/home_layout.dart';
import 'package:puffer/app/providers.dart';
import 'package:puffer/data/library_filter.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _container(Map<String, Object> stored) async {
  SharedPreferences.setMockInitialValues(stored);
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('a pinned shelf comes first, and stays after a restart', () async {
    final c = await _container({});
    const filter = AlbumFilter(source: AlbumSource.genre, genre: 'Jazz');
    final shelf = await c
        .read(homeLayoutProvider.notifier)
        .pin('Jazz albums', filter);
    expect(c.read(homeLayoutProvider).first.pinned?.title, 'Jazz albums');

    // A new container reads what the first stored.
    final prefs = c.read(sharedPreferencesProvider);
    final again = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(again.dispose);
    final first = again.read(homeLayoutProvider).first;
    expect(first.pinned?.id, shelf.id);
    expect(first.pinned?.filter, filter);
    expect(
      again.read(homeLayoutProvider),
      hasLength(HomeShelf.values.length + 1),
    );
  });

  test('pinned shelves move, hide, rename and go among the others', () async {
    final c = await _container({});
    final notifier = c.read(homeLayoutProvider.notifier);
    final shelf = await notifier.pin(
      'Mine',
      const PlaylistFilter(owner: PlaylistOwner.mine),
    );
    await notifier.move(0, 2);
    await notifier.setVisible('pin.${shelf.id}', false);
    await notifier.rename(shelf.id, 'My playlists');
    final entry = c.read(homeLayoutProvider)[2];
    expect((entry.pinned?.title, entry.visible), ('My playlists', false));

    final prefs = c.read(sharedPreferencesProvider);
    expect(
      prefs.getStringList(HomeLayoutNotifier.orderKey)![2],
      'pin.${shelf.id}:0',
    );

    await notifier.unpin(shelf.id);
    expect(c.read(homeLayoutProvider).any((e) => e.pinned != null), isFalse);
    expect(jsonDecode(prefs.getString(HomeLayoutNotifier.pinnedKey)!), isEmpty);
  });

  test(
    'an order stored before pinned shelves keeps its shelves as they were',
    () async {
      final c = await _container({
        'experience.homeShelves': ['frequent:1', 'recent:0'],
      });
      final entries = c.read(homeLayoutProvider);
      expect(entries.take(2).map((e) => (e.shelf, e.visible)), [
        (HomeShelf.frequent, true),
        (HomeShelf.recent, false),
      ]);
    },
  );

  test('a pinned shelf whose filter is not understood is left out', () async {
    final c = await _container({
      'experience.homeShelves': ['pin.x:1', 'recent:1'],
      'home.pinnedShelves': jsonEncode([
        {
          'id': 'x',
          'title': 'From a later version',
          'filter': {'kind': 'podcasts'},
        },
      ]),
    });
    final entries = c.read(homeLayoutProvider);
    expect(entries.first.shelf, HomeShelf.recent);
    expect(entries.any((e) => e.pinned != null), isFalse);
  });

  test(
    'a shelf of the app takes a new filter in its place and name, until reset',
    () async {
      final c = await _container({});
      final notifier = c.read(homeLayoutProvider.notifier);
      const jazz = AlbumFilter(
        source: AlbumSource.recent,
        kinds: {ReleaseKind.ep},
      );
      await notifier.setFilter('recent', jazz);
      var entry = c.read(homeLayoutProvider).first;
      expect(
        (entry.shelf, entry.label, entry.filter, entry.canReset),
        (HomeShelf.recent, 'Recently played', jazz, true),
      );

      // The change outlives a restart.
      final prefs = c.read(sharedPreferencesProvider);
      final again = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(again.dispose);
      expect(again.read(homeLayoutProvider).first.filter, jazz);

      await notifier.resetFilter('recent');
      entry = c.read(homeLayoutProvider).first;
      expect((entry.filter, entry.canReset), (HomeShelf.recent.filter, false));
    },
  );

  test('a pinned shelf keeps a new filter as its own', () async {
    final c = await _container({});
    final notifier = c.read(homeLayoutProvider.notifier);
    final shelf = await notifier.pin(
      'Mine',
      const PlaylistFilter(owner: PlaylistOwner.mine),
    );
    await notifier.setFilter(
      'pin.${shelf.id}',
      const PlaylistFilter(owner: PlaylistOwner.others),
    );
    final entry = c.read(homeLayoutProvider).first;
    expect(entry.filter, const PlaylistFilter(owner: PlaylistOwner.others));
    expect(entry.canReset, isFalse);
  });
}
