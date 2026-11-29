import 'dart:convert';

import 'subsonic/models.dart';
import '../l10n/l10n.dart';

/// A filter of one view of the library: albums, songs, artists or playlists. It is what the filter button of the view sets, and what a shelf pinned to Home shows. It is stored as JSON, and two filters with the same JSON are equal.
///
/// The Subsonic API lists albums by one thing at a time (a genre, years, recent, newest, …), so a filter names one server list, its source, and refines it on the device: downloaded only, favourites only, kinds of release. Refining loads more than it shows, up to the 500 albums a request returns.
sealed class LibraryFilter {
  const LibraryFilter();

  Map<String, Object?> toJson();

  /// The filter of [json], or null when it comes from a later version and is not understood.
  static LibraryFilter? fromJson(Map<String, dynamic> json) {
    try {
      return switch (json['kind']) {
        'albums' => AlbumFilter._fromJson(json),
        'songs' => SongFilter._fromJson(json),
        'artists' => ArtistFilter._fromJson(json),
        'playlists' => PlaylistFilter._fromJson(json),
        _ => null,
      };
    } on Object {
      return null;
    }
  }

  /// A name for a shelf pinned from this filter, which the person may change.
  String get label;

  /// Whether the filter leaves the view as it is without one.
  bool get isDefault;

  String get _key => jsonEncode(toJson());

  @override
  bool operator ==(Object other) =>
      other is LibraryFilter && other._key == _key;

  @override
  int get hashCode => _key.hashCode;
}

/// The years a filter keeps, both included.
typedef YearRange = ({int from, int to});

bool _inYears(int? year, YearRange? years) =>
    years == null || (year != null && year >= years.from && year <= years.to);

bool _ofGenre(String? genre, String? wanted) =>
    wanted == null || (genre?.toLowerCase() == wanted.toLowerCase());

String _yearsLabel(YearRange years) =>
    years.from % 10 == 0 && years.to == years.from + 9
    ? l10n.decade(years.from)
    : '${years.from}–${years.to}';

/// The list an album filter starts from. [type] is its `getAlbumList2` type; favourites come from `getStarred2` with the albums of starred songs, and downloaded albums from this device.
enum AlbumSource {
  alphabetical('alphabeticalByName'),
  recent('recent'),
  newest('newest'),
  frequent('frequent'),
  random('random'),
  favourites(null),
  downloaded(null),
  genre('byGenre'),
  years('byYear');

  const AlbumSource(this.type);

  /// The name shown, in the language of the app.
  String get label => switch (this) {
    AlbumSource.alphabetical => l10n.albumSourceAlphabetical,
    AlbumSource.recent => l10n.albumSourceRecent,
    AlbumSource.newest => l10n.albumSourceNewest,
    AlbumSource.frequent => l10n.albumSourceFrequent,
    AlbumSource.random => l10n.albumSourceRandom,
    AlbumSource.favourites => l10n.albumSourceFavourites,
    AlbumSource.downloaded => l10n.albumSourceDownloaded,
    AlbumSource.genre => l10n.albumSourceGenre,
    AlbumSource.years => l10n.albumSourceYears,
  };
  final String? type;
}

class AlbumFilter extends LibraryFilter {
  const AlbumFilter({
    this.source = AlbumSource.alphabetical,
    this.genre,
    this.years,
    this.kinds = const {},
    this.downloadedOnly = false,
    this.favouritesOnly = false,
  });

  final AlbumSource source;

  /// The genre of [AlbumSource.genre].
  final String? genre;

  /// The years of [AlbumSource.years].
  final YearRange? years;

  /// The kinds of release kept; empty keeps every kind.
  final Set<ReleaseKind> kinds;
  final bool downloadedOnly;
  final bool favouritesOnly;

  /// Whether the device drops some of what the server lists, so the whole list is loaded rather than page by page.
  bool get refines => kinds.isNotEmpty || downloadedOnly || favouritesOnly;

  /// The server type and its arguments, null for the sources that are not a list of `getAlbumList2`; a source missing its genre or years lists from A to Z.
  ({String type, String? genre, int? fromYear, int? toYear})? get serverList =>
      switch (source) {
        AlbumSource.favourites || AlbumSource.downloaded => null,
        AlbumSource.genre when genre != null => (
          type: 'byGenre',
          genre: genre,
          fromYear: null,
          toYear: null,
        ),
        AlbumSource.years when years != null => (
          type: 'byYear',
          genre: null,
          fromYear: years!.from,
          toYear: years!.to,
        ),
        AlbumSource.genre || AlbumSource.years => (
          type: 'alphabeticalByName',
          genre: null,
          fromYear: null,
          toYear: null,
        ),
        _ => (type: source.type!, genre: null, fromYear: null, toYear: null),
      };

  /// Whether [album], listed by the source, stays. [downloaded] holds the IDs of albums with downloaded songs.
  bool keeps(Album album, {Set<String> downloaded = const {}}) =>
      (kinds.isEmpty || kinds.contains(album.releaseKind)) &&
      (!downloadedOnly || downloaded.contains(album.id)) &&
      (!favouritesOnly || album.starred);

  /// Whether [album] stays among the downloaded albums, which no server source ordered: the genre and years of the source apply on the device.
  bool keepsOffline(Album album) =>
      keeps(album, downloaded: {album.id}) &&
      (source != AlbumSource.genre || _ofGenre(album.genre, genre)) &&
      (source != AlbumSource.years || _inYears(album.year, years)) &&
      (source != AlbumSource.favourites || album.starred);

  /// Whether the albums come from this device, so downloaded only says nothing more.
  bool get fromDevice => source == AlbumSource.downloaded;

  @override
  bool get isDefault => this == const AlbumFilter();

  @override
  String get label {
    final base = switch (source) {
      AlbumSource.genre when genre != null => genre!,
      AlbumSource.years when years != null => _yearsLabel(years!),
      AlbumSource.alphabetical => l10n.releaseKindAlbum,
      _ => source.label,
    };
    final kind = kinds.length == 1 ? ' · ${kinds.single.label}' : '';
    final more = [
      if (favouritesOnly && source != AlbumSource.favourites) 'favourites',
      if (downloadedOnly) 'downloaded',
    ];
    return '$base$kind${more.isEmpty ? '' : ' · ${more.join(', ')}'}';
  }

  AlbumFilter copyWith({
    AlbumSource? source,
    String? Function()? genre,
    YearRange? Function()? years,
    Set<ReleaseKind>? kinds,
    bool? downloadedOnly,
    bool? favouritesOnly,
  }) => AlbumFilter(
    source: source ?? this.source,
    genre: genre == null ? this.genre : genre(),
    years: years == null ? this.years : years(),
    kinds: kinds ?? this.kinds,
    downloadedOnly: downloadedOnly ?? this.downloadedOnly,
    favouritesOnly: favouritesOnly ?? this.favouritesOnly,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'albums',
    'source': source.name,
    'genre': ?genre,
    if (years case final y?) 'years': [y.from, y.to],
    if (kinds.isNotEmpty)
      'kinds': [
        for (final k in ReleaseKind.values)
          if (kinds.contains(k)) k.name,
      ],
    if (downloadedOnly) 'downloadedOnly': true,
    if (favouritesOnly) 'favouritesOnly': true,
  };

  factory AlbumFilter._fromJson(Map<String, dynamic> json) => AlbumFilter(
    source: AlbumSource.values.byName(json['source'] as String),
    genre: json['genre'] as String?,
    years: _years(json['years']),
    kinds: {
      for (final k in (json['kinds'] as List?) ?? const [])
        ReleaseKind.values.byName(k as String),
    },
    downloadedOnly: json['downloadedOnly'] == true,
    favouritesOnly: json['favouritesOnly'] == true,
  );
}

YearRange? _years(Object? value) => value is List && value.length == 2
    ? (from: value[0] as int, to: value[1] as int)
    : null;

/// Where the songs of a song filter come from.
enum SongSource {
  /// The downloaded songs, as the Songs view lists without a filter.
  downloaded,

  /// A random mix from the server, of the genre and years when given.
  mix,

  /// The starred songs.
  favourites;

  /// The name shown, in the language of the app.
  String get label => switch (this) {
    SongSource.downloaded => l10n.songSourceDownloaded,
    SongSource.mix => l10n.songSourceMix,
    SongSource.favourites => l10n.songSourceFavourites,
  };
}

class SongFilter extends LibraryFilter {
  const SongFilter({
    this.source = SongSource.downloaded,
    this.genre,
    this.years,
  });

  final SongSource source;
  final String? genre;
  final YearRange? years;

  /// Whether [track] stays among the songs of the source. The server already chose the genre and years of a mix.
  bool keeps(Track track) =>
      source == SongSource.mix ||
      (_ofGenre(track.genre, genre) && _inYears(track.year, years));

  @override
  bool get isDefault => this == const SongFilter();

  @override
  String get label {
    final parts = [?genre, if (years case final y?) _yearsLabel(y)];
    final base = switch (source) {
      SongSource.mix =>
        parts.isEmpty ? l10n.songSourceMix : '${parts.join(' ')} mix',
      SongSource.favourites => l10n.favouriteSongs,
      SongSource.downloaded => l10n.downloadedSongs,
    };
    return source == SongSource.mix || parts.isEmpty
        ? base
        : '$base · ${parts.join(', ')}';
  }

  SongFilter copyWith({
    SongSource? source,
    String? Function()? genre,
    YearRange? Function()? years,
  }) => SongFilter(
    source: source ?? this.source,
    genre: genre == null ? this.genre : genre(),
    years: years == null ? this.years : years(),
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'songs',
    'source': source.name,
    'genre': ?genre,
    if (years case final y?) 'years': [y.from, y.to],
  };

  factory SongFilter._fromJson(Map<String, dynamic> json) => SongFilter(
    source: SongSource.values.byName(json['source'] as String),
    genre: json['genre'] as String?,
    years: _years(json['years']),
  );
}

class ArtistFilter extends LibraryFilter {
  const ArtistFilter({
    this.favouritesOnly = false,
    this.downloadedOnly = false,
  });

  final bool favouritesOnly;
  final bool downloadedOnly;

  /// Whether [artist] stays. [downloaded] holds the IDs of artists with downloaded songs.
  bool keeps(Artist artist, {Set<String> downloaded = const {}}) =>
      (!favouritesOnly || artist.starred) &&
      (!downloadedOnly || downloaded.contains(artist.id));

  @override
  bool get isDefault => !favouritesOnly && !downloadedOnly;

  @override
  String get label => switch ((favouritesOnly, downloadedOnly)) {
    (true, true) => l10n.favouriteArtistsDownloaded,
    (true, false) => l10n.favouriteArtists,
    (false, true) => l10n.downloadedArtists,
    (false, false) => l10n.librarySectionArtists,
  };

  @override
  Map<String, Object?> toJson() => {
    'kind': 'artists',
    if (favouritesOnly) 'favouritesOnly': true,
    if (downloadedOnly) 'downloadedOnly': true,
  };

  factory ArtistFilter._fromJson(Map<String, dynamic> json) => ArtistFilter(
    favouritesOnly: json['favouritesOnly'] == true,
    downloadedOnly: json['downloadedOnly'] == true,
  );
}

/// Whose playlists a playlist filter keeps. Navidrome lists the public playlists of every user to everyone.
enum PlaylistOwner {
  all,
  mine,
  others,

  /// The users of [PlaylistFilter.users].
  users;

  /// The name shown, in the language of the app.
  String get label => switch (this) {
    PlaylistOwner.all => l10n.playlistOwnerAll,
    PlaylistOwner.mine => l10n.playlistOwnerMine,
    PlaylistOwner.others => l10n.playlistOwnerOthers,
    PlaylistOwner.users => l10n.playlistOwnerUsers,
  };
}

class PlaylistFilter extends LibraryFilter {
  const PlaylistFilter({
    this.owner = PlaylistOwner.all,
    this.users = const {},
    this.downloadedOnly = false,
  });

  final PlaylistOwner owner;

  /// The owners kept with [PlaylistOwner.users]; none keeps no playlist.
  final Set<String> users;
  final bool downloadedOnly;

  PlaylistFilter copyWith({
    PlaylistOwner? owner,
    Set<String>? users,
    bool? downloadedOnly,
  }) => PlaylistFilter(
    owner: owner ?? this.owner,
    users: users ?? this.users,
    downloadedOnly: downloadedOnly ?? this.downloadedOnly,
  );

  /// Whether [playlist] stays, for the person signed in as [username]. A playlist without an owner counts as theirs, as some servers leave the owner out. [downloaded] holds the IDs of downloaded playlists.
  bool keeps(
    Playlist playlist, {
    required String? username,
    Set<String> downloaded = const {},
  }) {
    final mine = playlist.owner == null || playlist.owner == username;
    return switch (owner) {
          PlaylistOwner.all => true,
          PlaylistOwner.mine => mine,
          PlaylistOwner.others => !mine,
          PlaylistOwner.users => users.contains(playlist.owner),
        } &&
        (!downloadedOnly || downloaded.contains(playlist.id));
  }

  @override
  bool get isDefault => owner == PlaylistOwner.all && !downloadedOnly;

  @override
  String get label {
    final base = switch (owner) {
      PlaylistOwner.all => l10n.librarySectionPlaylists,
      PlaylistOwner.mine => l10n.myPlaylists,
      PlaylistOwner.others => l10n.sharedPlaylists,
      PlaylistOwner.users when users.isNotEmpty => l10n.playlists3(
        (users.toList()..sort()).join(', '),
      ),
      PlaylistOwner.users => l10n.librarySectionPlaylists,
    };
    return downloadedOnly ? '$base · downloaded' : base;
  }

  @override
  Map<String, Object?> toJson() => {
    'kind': 'playlists',
    if (owner != PlaylistOwner.all) 'owner': owner.name,
    if (owner == PlaylistOwner.users) 'users': users.toList()..sort(),
    if (downloadedOnly) 'downloadedOnly': true,
  };

  factory PlaylistFilter._fromJson(Map<String, dynamic> json) => PlaylistFilter(
    owner: json['owner'] == null
        ? PlaylistOwner.all
        : PlaylistOwner.values.byName(json['owner'] as String),
    users: {for (final u in (json['users'] as List?) ?? const []) '$u'},
    downloadedOnly: json['downloadedOnly'] == true,
  );
}
