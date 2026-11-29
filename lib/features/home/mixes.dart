import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/experience.dart';
import '../../app/providers.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/subsonic/models.dart';
import '../../ui/messages.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/artwork.dart';
import '../../ui/widgets/pressable.dart';
import '../../ui/widgets/shimmer.dart';
import '../../ui/widgets/tiles.dart';
import '../../ui/sheets.dart';
import '../../ui/widgets/backdrop.dart';
import '../cast/output_sheet.dart';
import '../library/album_lists.dart';
import '../library/library_page.dart';
import 'home_page.dart';

/// What a mix starts from.
enum MixKind { artist, album, song }

/// A mix of Mixes for you: songs that sound like a song of the person's, from the server's sonic similarity. It starts from an artist, an album or a song. The app suggests mixes for the artists the person plays, and the person adds their own; [suggested] tells which.
class MixSeed {
  const MixSeed({
    required this.kind,
    required this.id,
    required this.name,
    this.albumId,
    this.coverArt,
    this.suggested = false,
  });

  final MixKind kind;

  /// The ID of the artist, album or song. A suggested artist without an ID is known by its name.
  final String id;

  /// The name of the artist or album, or the title of the song.
  final String name;

  /// For an artist, the album whose most played song starts the mix; without it, the artist's first album.
  final String? albumId;
  final String? coverArt;
  final bool suggested;

  /// How the order and the removed suggestions name the mix.
  String get key => '${kind.name}:$id';

  String get title => 'Mix based on $name';

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'id': id,
    'name': name,
    'albumId': ?albumId,
    'coverArt': ?coverArt,
  };

  /// The mix of [json], or null when it is not understood.
  static MixSeed? fromJson(Map<String, dynamic> json) {
    try {
      return MixSeed(
        kind: MixKind.values.byName(json['kind'] as String),
        id: json['id'] as String,
        name: json['name'] as String,
        albumId: json['albumId'] as String?,
        coverArt: json['coverArt'] as String?,
      );
    } on Object {
      return null;
    }
  }
}

/// The mixes the app suggests: for the artists of the albums played most, then of those played lately, each artist once, at most [max]. Albums without an artist give no mix. [artistCovers] gives the picture of each artist by ID.
List<MixSeed> mixSeeds(
  List<Album> frequent,
  List<Album> recent, {
  Map<String, String> artistCovers = const {},
  int max = 8,
}) {
  final seen = <String>{};
  final mixes = <MixSeed>[];
  for (final album in [...frequent, ...recent]) {
    final artist = album.artist;
    if (artist == null || artist.isEmpty) continue;
    final id = album.artistId ?? artist.toLowerCase();
    if (!seen.add(id)) continue;
    mixes.add(
      MixSeed(
        kind: MixKind.artist,
        id: id,
        name: artist,
        albumId: album.id,
        coverArt: artistCovers[album.artistId] ?? album.coverArt,
        suggested: true,
      ),
    );
    if (mixes.length == max) break;
  }
  return mixes;
}

/// What the person changed in Mixes for you: the mixes they added, the order of every mix by [MixSeed.key], and the suggestions they removed, which do not come back.
class MixChoices {
  const MixChoices({
    this.added = const [],
    this.order = const [],
    this.removed = const {},
  });

  final List<MixSeed> added;
  final List<String> order;
  final Set<String> removed;

  Map<String, Object?> toJson() => {
    'added': [for (final m in added) m.toJson()],
    'order': order,
    'removed': removed.toList()..sort(),
  };

  factory MixChoices.fromJson(Map<String, dynamic> json) => MixChoices(
    added: [
      for (final j in (json['added'] as List?) ?? const [])
        ?MixSeed.fromJson(j as Map<String, dynamic>),
    ],
    order: [for (final k in (json['order'] as List?) ?? const []) '$k'],
    removed: {for (final k in (json['removed'] as List?) ?? const []) '$k'},
  );
}

/// The mixes in the order shown: those the order names, as the person arranged them, then the ones it does not name yet, added ones first and new suggestions after. A removed suggestion stays out; a suggestion the person also added shows once, as theirs.
List<MixSeed> arrangeMixes(List<MixSeed> suggested, MixChoices choices) {
  final byKey = <String, MixSeed>{
    for (final m in suggested)
      if (!choices.removed.contains(m.key)) m.key: m,
    // An added mix takes the place of a suggestion of the same artist.
    for (final m in choices.added) m.key: m,
  };
  final arranged = [for (final key in choices.order) ?byKey.remove(key)];
  return [
    ...arranged,
    for (final m in choices.added) ?byKey.remove(m.key),
    ...byKey.values,
  ];
}

/// The song a mix starts from: the most played of [songs], or the first when the server counts no plays. Null for an album without songs.
Track? seedSong(List<Track> songs) {
  if (songs.isEmpty) return null;
  return songs.reduce((a, b) => b.playCount > a.playCount ? b : a);
}

/// The songs of [mix]: the song it starts from, then the songs that sound like it.
Future<List<Track>> loadMix(LibraryRepository repository, MixSeed mix) async {
  final Track? seed;
  switch (mix.kind) {
    case MixKind.song:
      seed = await repository.track(mix.id);
    case MixKind.album:
      seed = seedSong((await repository.album(mix.id)).songs);
    case MixKind.artist:
      final albumId =
          mix.albumId ??
          (await repository.artist(mix.id)).albums.firstOrNull?.id;
      seed = albumId == null
          ? null
          : seedSong((await repository.album(albumId)).songs);
  }
  if (seed == null) return const [];
  return repository.instantMix(seed);
}

/// What the person changed in Mixes for you, kept across starts.
class MixChoicesNotifier extends Notifier<MixChoices> {
  static const key = 'home.mixes';

  @override
  MixChoices build() {
    final raw = ref.read(sharedPreferencesProvider).getString(key);
    if (raw == null) return const MixChoices();
    try {
      return MixChoices.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on FormatException {
      return const MixChoices();
    }
  }

  Future<void> _save(MixChoices choices) async {
    state = choices;
    await ref
        .read(sharedPreferencesProvider)
        .setString(key, jsonEncode(choices.toJson()));
  }

  /// Adds [mix] at the end of [shown], the mixes as they show now.
  Future<void> add(MixSeed mix, List<MixSeed> shown) => _save(
    MixChoices(
      added: [
        for (final m in state.added)
          if (m.key != mix.key) m,
        mix,
      ],
      order: [
        for (final m in shown)
          if (m.key != mix.key) m.key,
        mix.key,
      ],
      removed: {...state.removed}..remove(mix.key),
    ),
  );

  /// Moves the mix at [from] of [shown] to [to], and keeps the whole order as it shows.
  Future<void> move(List<MixSeed> shown, int from, int to) {
    final keys = [for (final m in shown) m.key];
    keys.insert(to, keys.removeAt(from));
    return _save(
      MixChoices(added: state.added, order: keys, removed: state.removed),
    );
  }

  /// Removes [mix]: an added mix is forgotten, a suggestion stays away.
  Future<void> remove(MixSeed mix) => _save(
    MixChoices(
      added: [
        for (final m in state.added)
          if (m.key != mix.key) m,
      ],
      order: [
        for (final k in state.order)
          if (k != mix.key) k,
      ],
      removed: mix.suggested ? {...state.removed, mix.key} : state.removed,
    ),
  );
}

final mixChoicesProvider = NotifierProvider<MixChoicesNotifier, MixChoices>(
  MixChoicesNotifier.new,
);

/// Mixes for you, when the server finds songs that sound alike (the OpenSubsonic `sonicSimilarity` extension) and the device is online; empty otherwise, which hides the shelf and the page. The suggestions come from the albums played most and lately, the lists the Home shelves already load, and the pictures of the artists from the list of every artist, one cached request the Artists view also makes; until it arrives, suggestions show album covers.
final mixesForYouProvider = Provider.autoDispose<AsyncValue<List<MixSeed>>>((
  ref,
) {
  if (!ref.watch(canMixProvider) || ref.watch(isOfflineProvider)) {
    return const AsyncData([]);
  }
  final choices = ref.watch(mixChoicesProvider);
  final frequent = ref.watch(albumListProvider('frequent'));
  final recent = ref.watch(albumListProvider('recent'));
  if (!frequent.hasValue && !recent.hasValue) {
    if (frequent.isLoading || recent.isLoading) {
      // The mixes the person added show while the suggestions load.
      return choices.added.isEmpty
          ? const AsyncLoading()
          : AsyncData(arrangeMixes(const [], choices));
    }
    return AsyncData(arrangeMixes(const [], choices));
  }
  final artists = ref.watch(artistsProvider).value ?? const <Artist>[];
  final suggested = mixSeeds(
    frequent.value ?? const [],
    recent.value ?? const [],
    artistCovers: {for (final a in artists) a.id: ?a.coverArt},
  );
  return AsyncData(arrangeMixes(suggested, choices));
});

/// Loads [mix] and plays it, or says why it cannot.
Future<void> playMix(WidgetRef ref, MixSeed mix) => runPlayback(() async {
  final repository = ref.read(repositoryProvider);
  if (repository == null) return;
  final songs = await loadMix(repository, mix);
  if (songs.isEmpty) {
    showMessage('No songs sound like ${mix.name} yet');
    return;
  }
  await playFrom(ref, songs, 0);
});

/// A row of mix cards.
class MixShelf extends ConsumerWidget {
  const MixShelf(this.mixes, {super.key, this.loading = false});

  final List<MixSeed> mixes;
  final bool loading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = ref.watch(coverSizeProvider).shelfWidth;
    return SizedBox(
      height: width + 60,
      child: loading
          ? ShelfPlaceholder(width: width)
          : ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: mixes.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, i) => MixCard(mixes[i], width: width),
            ),
    );
  }
}

/// A mix: the cover of the album it starts from, marked as a mix. A tap plays it.
class MixCard extends ConsumerWidget {
  const MixCard(this.mix, {super.key, required this.width});

  final MixSeed mix;
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Pressable(
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => playMix(ref, mix),
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                Artwork(
                  mix.coverArt,
                  size: width,
                  icon: switch (mix.kind) {
                    MixKind.artist => Icons.person,
                    MixKind.album => Icons.album,
                    MixKind.song => Icons.music_note,
                  },
                ),
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.graphic_eq, size: 14, color: Colors.white),
                          SizedBox(width: 4),
                          Text(
                            'Mix',
                            style: TextStyle(color: Colors.white, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              mix.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Mixes for you, to play, reorder, remove and add to. Only where the server has sonic similarity; elsewhere the page says why.
class MixesPage extends ConsumerWidget {
  const MixesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final available =
        ref.watch(canMixProvider) && !ref.watch(isOfflineProvider);
    final mixes = ref.watch(mixesForYouProvider);
    final notifier = ref.read(mixChoicesProvider.notifier);
    return Backdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Mixes for you'),
          actions: const [PageOutputButton()],
        ),
        floatingActionButton: available
            ? FloatingActionButton(
                tooltip: 'Add a mix',
                onPressed: () => showAddMix(context),
                child: const Icon(Icons.add),
              )
            : null,
        body: !available
            ? MessageView(
                ref.watch(isOfflineProvider)
                    ? 'Mixes need the server'
                    : 'Mixes need sonic similarity on the server',
              )
            : AsyncList(
                mixes,
                (list) => ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: list.length,
                  onReorderItem: (from, to) => notifier.move(list, from, to),
                  itemBuilder: (context, i) {
                    final mix = list[i];
                    return Dismissible(
                      key: ValueKey(mix.key),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        color: Colors.redAccent,
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: const Icon(Icons.delete_outline),
                      ),
                      onDismissed: (_) => notifier.remove(mix),
                      child: ListTile(
                        leading: Artwork(
                          mix.coverArt,
                          size: 48,
                          icon: switch (mix.kind) {
                            MixKind.artist => Icons.person,
                            MixKind.album => Icons.album,
                            MixKind.song => Icons.music_note,
                          },
                        ),
                        title: Text(mix.title),
                        subtitle: Text(
                          mix.suggested ? 'Suggested' : 'Added by you',
                          style: TextStyle(color: context.muted),
                        ),
                        onTap: () => playMix(ref, mix),
                        trailing: ReorderableDragStartListener(
                          index: i,
                          child: const Icon(Icons.drag_handle),
                        ),
                      ),
                    );
                  },
                ),
                empty: 'Add a mix with the + button',
              ),
      ),
    );
  }
}

/// Searches the library for an artist, an album or a song to base a new mix on.
Future<void> showAddMix(BuildContext context) => showSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => const _AddMixSheet(),
);

class _AddMixSheet extends ConsumerStatefulWidget {
  const _AddMixSheet();

  @override
  ConsumerState<_AddMixSheet> createState() => _AddMixSheetState();
}

class _AddMixSheetState extends ConsumerState<_AddMixSheet> {
  Timer? _debounce;
  Future<List<MixSeed>>? _results;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _typed(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      final query = text.trim();
      final repository = ref.read(repositoryProvider);
      setState(() {
        _results = query.isEmpty || repository == null
            ? null
            : _search(repository, query);
      });
    });
  }

  /// Artists, then albums, then songs of the library itself; a server such as octo-fiesta offers more from outside it, which sonic similarity does not know.
  static Future<List<MixSeed>> _search(
    LibraryRepository repository,
    String query,
  ) async {
    final found = (await repository.search(query))
        .shown(showExternal: false)
        .result;
    return [
      for (final a in found.artists.take(5))
        MixSeed(
          kind: MixKind.artist,
          id: a.id,
          name: a.name,
          coverArt: a.coverArt,
        ),
      for (final a in found.albums.take(5))
        MixSeed(
          kind: MixKind.album,
          id: a.id,
          name: a.name,
          coverArt: a.coverArt,
        ),
      for (final t in found.tracks.take(10))
        MixSeed(
          kind: MixKind.song,
          id: t.id,
          name: t.title,
          coverArt: t.coverArt,
        ),
    ];
  }

  Future<void> _add(MixSeed mix) async {
    final shown = ref.read(mixesForYouProvider).value ?? const <MixSeed>[];
    await ref.read(mixChoicesProvider.notifier).add(mix, shown);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  hintText: 'An artist, an album or a song',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: _typed,
              ),
            ),
            Expanded(
              child: _results == null
                  ? const MessageView('Search for what the mix sounds like')
                  : FutureBuilder(
                      future: _results,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return const MessageView('The search failed');
                        }
                        final found = snapshot.data;
                        if (found == null) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (found.isEmpty) {
                          return const MessageView('Nothing found');
                        }
                        return ListView.builder(
                          itemCount: found.length,
                          itemBuilder: (context, i) => ListTile(
                            leading: Artwork(found[i].coverArt, size: 44),
                            title: Text(found[i].name),
                            subtitle: Text(switch (found[i].kind) {
                              MixKind.artist => 'Artist',
                              MixKind.album => 'Album',
                              MixKind.song => 'Song',
                            }),
                            trailing: const Icon(Icons.add),
                            onTap: () => _add(found[i]),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}
