import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../app/experience.dart';
import '../../app/home_layout.dart';
import '../../data/library_filter.dart';
import '../../data/subsonic/models.dart';
import '../../ui/messages.dart';
import '../../ui/sheets.dart';
import '../home/home_page.dart';
import '../home/shelves.dart';
import 'filters.dart';
import 'library_page.dart';

/// The decades a filter offers, newest first, and the years before 1950.
List<({String label, YearRange years})> get filterDecades => [
  for (
    var decade = DateTime.now().year ~/ 10 * 10;
    decade >= 1950;
    decade -= 10
  )
    (label: '${decade}s', years: (from: decade, to: decade + 9)),
  (label: 'Before 1950', years: (from: 1000, to: 1949)),
];

/// What a filter sheet changes: the filter of a view of the library, which can be pinned to Home, or that of a shelf of Home.
class FilterTarget {
  const FilterTarget({
    required this.title,
    required this.filter,
    required this.set,
    required this.canReset,
    required this.reset,
    this.pinnable = false,
  });

  final String title;

  /// The filter as it stands; null when what it belongs to is gone.
  final ProviderListenable<LibraryFilter?> filter;
  final Future<void> Function(LibraryFilter) set;

  /// Whether Reset shows for [filter].
  final bool Function(WidgetRef ref, LibraryFilter filter) canReset;
  final Future<void> Function() reset;
  final bool pinnable;
}

Future<void> showFilterSheet(BuildContext context, FilterTarget target) =>
    showSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FilterSheet(target),
    );

/// Opens the filter of the view of [section], where it can also be pinned to Home.
Future<void> showSectionFilter(
  BuildContext context,
  WidgetRef ref,
  LibrarySection section,
) {
  final notifier = ref.read(sectionFilterProvider(section).notifier);
  return showFilterSheet(
    context,
    FilterTarget(
      title: 'Filter ${section.title.toLowerCase()}',
      filter: sectionFilterProvider(section),
      set: notifier.set,
      canReset: (_, f) => !f.isDefault,
      reset: notifier.reset,
      pinnable: true,
    ),
  );
}

/// Opens the filter of the shelf of Home [entry]. A shelf of the app keeps its place and name, and Reset brings back its own filter.
Future<void> showShelfFilter(
  BuildContext context,
  WidgetRef ref,
  HomeEntry entry,
) {
  final layout = ref.read(homeLayoutProvider.notifier);
  final key = entry.key;
  return showFilterSheet(
    context,
    FilterTarget(
      title: entry.label,
      filter: homeShelfFilterProvider(key),
      set: (f) => layout.setFilter(key, f),
      canReset: (ref, _) => ref.watch(
        homeLayoutProvider.select(
          (entries) => entries.any((e) => e.key == key && e.canReset),
        ),
      ),
      reset: () => layout.resetFilter(key),
    ),
  );
}

class _FilterSheet extends ConsumerWidget {
  const _FilterSheet(this.target);

  final FilterTarget target;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(target.filter);
    if (filter == null) return const SizedBox.shrink();
    final set = target.set;
    final genres = [
      for (final g in ref.watch(genresProvider).value ?? const <Genre>[])
        if (g.name.isNotEmpty) g.name,
    ];
    final controls = switch (filter) {
      AlbumFilter f => _albumControls(f, set, genres),
      SongFilter f => _songControls(f, set, genres),
      ArtistFilter f => [
        SwitchListTile(
          title: const Text('Favourites only'),
          value: f.favouritesOnly,
          onChanged: (v) => set(
            ArtistFilter(favouritesOnly: v, downloadedOnly: f.downloadedOnly),
          ),
        ),
        SwitchListTile(
          title: const Text('Downloaded only'),
          value: f.downloadedOnly,
          onChanged: (v) => set(
            ArtistFilter(favouritesOnly: f.favouritesOnly, downloadedOnly: v),
          ),
        ),
      ],
      PlaylistFilter f => [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: SegmentedButton<PlaylistOwner>(
            showSelectedIcon: false,
            segments: [
              for (final o in PlaylistOwner.values)
                ButtonSegment(value: o, label: Text(o.label)),
            ],
            selected: {f.owner},
            onSelectionChanged: (s) => set(f.copyWith(owner: s.single)),
          ),
        ),
        if (f.owner == PlaylistOwner.users)
          _OwnerChips(f, (users) => set(f.copyWith(users: users))),
        SwitchListTile(
          title: const Text('Downloaded only'),
          value: f.downloadedOnly,
          onChanged: (v) => set(f.copyWith(downloadedOnly: v)),
        ),
      ],
    };
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                target.title,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            ...controls,
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Row(
                children: [
                  if (target.canReset(ref, filter))
                    TextButton(
                      onPressed: target.reset,
                      child: const Text('Reset'),
                    ),
                  const Spacer(),
                  if (target.pinnable)
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.push_pin_outlined),
                      label: const Text('Pin to Home'),
                      onPressed: () => _pin(context, ref, filter),
                    )
                  else
                    FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Done'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pin(
    BuildContext context,
    WidgetRef ref,
    LibraryFilter filter,
  ) async {
    // The layout lives for the session; the sheet may close while the name is asked.
    final layout = ref.read(homeLayoutProvider.notifier);
    final name = await askShelfName(
      context,
      initial: filter.label,
      action: 'Pin',
    );
    if (name == null) return;
    await layout.pin(name, filter);
    showMessage('“$name” is on Home');
    if (context.mounted) Navigator.pop(context);
  }

  List<Widget> _albumControls(
    AlbumFilter f,
    Future<void> Function(LibraryFilter) set,
    List<String> genres,
  ) => [
    ListTile(
      title: const Text('From'),
      trailing: DropdownButton<AlbumSource>(
        value: f.source,
        underline: const SizedBox.shrink(),
        items: [
          for (final s in AlbumSource.values)
            DropdownMenuItem(value: s, child: Text(s.label)),
        ],
        onChanged: (s) => set(
          f.copyWith(
            source: s,
            genre: () =>
                s == AlbumSource.genre ? f.genre ?? genres.firstOrNull : null,
            years: () => s == AlbumSource.years
                ? f.years ?? filterDecades.first.years
                : null,
          ),
        ),
      ),
    ),
    if (f.source == AlbumSource.genre)
      _GenreTile(
        value: f.genre,
        genres: genres,
        any: false,
        onChanged: (g) => set(f.copyWith(genre: () => g)),
      ),
    if (f.source == AlbumSource.years)
      _DecadeTile(
        value: f.years,
        any: false,
        onChanged: (y) => set(f.copyWith(years: () => y)),
      ),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final k in ReleaseKind.values)
            FilterChip(
              label: Text(k.label),
              selected: f.kinds.contains(k),
              onSelected: (on) => set(
                f.copyWith(
                  kinds: on ? {...f.kinds, k} : ({...f.kinds}..remove(k)),
                ),
              ),
            ),
        ],
      ),
    ),
    if (f.source != AlbumSource.favourites)
      SwitchListTile(
        title: const Text('Favourites only'),
        value: f.favouritesOnly,
        onChanged: (v) => set(f.copyWith(favouritesOnly: v)),
      ),
    if (!f.fromDevice)
      SwitchListTile(
        title: const Text('Downloaded only'),
        value: f.downloadedOnly,
        onChanged: (v) => set(f.copyWith(downloadedOnly: v)),
      ),
    if (f.refines && !f.fromDevice)
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: Text(
          'Refined lists show what matches among the first 500 albums the server gives.',
          style: TextStyle(fontSize: 13),
        ),
      ),
  ];

  List<Widget> _songControls(
    SongFilter f,
    Future<void> Function(LibraryFilter) set,
    List<String> genres,
  ) => [
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: SegmentedButton<SongSource>(
        showSelectedIcon: false,
        segments: [
          for (final s in SongSource.values)
            ButtonSegment(value: s, label: Text(s.label)),
        ],
        selected: {f.source},
        onSelectionChanged: (s) => set(f.copyWith(source: s.single)),
      ),
    ),
    _GenreTile(
      value: f.genre,
      genres: genres,
      any: true,
      onChanged: (g) => set(f.copyWith(genre: () => g)),
    ),
    _DecadeTile(
      value: f.years,
      any: true,
      onChanged: (y) => set(f.copyWith(years: () => y)),
    ),
    if (f.source == SongSource.mix)
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: Text(
          'A mix gives other songs each time it loads.',
          style: TextStyle(fontSize: 13),
        ),
      ),
  ];
}

/// The owners of the playlists the server lists, to pick whose show. A user picked earlier who no longer owns a playlist stays offered, so they can be taken out.
class _OwnerChips extends ConsumerWidget {
  const _OwnerChips(this.filter, this.onChanged);

  final PlaylistFilter filter;
  final ValueChanged<Set<String>> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider).value ?? const <Playlist>[];
    final owners = {
      for (final p in playlists) ?p.owner,
      ...filter.users,
    }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: owners.isEmpty
          ? const Text('No playlist names its owner')
          : Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final user in owners)
                  FilterChip(
                    label: Text(user),
                    selected: filter.users.contains(user),
                    onSelected: (on) => onChanged(
                      on
                          ? {...filter.users, user}
                          : ({...filter.users}..remove(user)),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _GenreTile extends StatelessWidget {
  const _GenreTile({
    required this.value,
    required this.genres,
    required this.any,
    required this.onChanged,
  });

  final String? value;
  final List<String> genres;

  /// Whether "Any" is offered.
  final bool any;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => ListTile(
    title: const Text('Genre'),
    trailing: DropdownButton<String?>(
      // A genre the server no longer lists still shows as chosen.
      value: value,
      underline: const SizedBox.shrink(),
      items: [
        if (any) const DropdownMenuItem<String?>(child: Text('Any')),
        for (final g in {...genres, ?value})
          DropdownMenuItem<String?>(value: g, child: Text(g)),
      ],
      onChanged: onChanged,
    ),
  );
}

class _DecadeTile extends StatelessWidget {
  const _DecadeTile({
    required this.value,
    required this.any,
    required this.onChanged,
  });

  final YearRange? value;
  final bool any;
  final ValueChanged<YearRange?> onChanged;

  @override
  Widget build(BuildContext context) {
    final decades = filterDecades;
    return ListTile(
      title: const Text('Years'),
      trailing: DropdownButton<YearRange?>(
        value: value,
        underline: const SizedBox.shrink(),
        items: [
          if (any) const DropdownMenuItem<YearRange?>(child: Text('Any')),
          for (final d in decades)
            DropdownMenuItem<YearRange?>(value: d.years, child: Text(d.label)),
          if (value != null && decades.every((d) => d.years != value))
            DropdownMenuItem<YearRange?>(
              value: value,
              child: Text('${value!.from}–${value!.to}'),
            ),
        ],
        onChanged: onChanged,
      ),
    );
  }
}
