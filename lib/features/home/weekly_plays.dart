import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/subsonic/models.dart';

/// The play counts of the albums the Home lists held on one day, by album ID. The Subsonic API only gives the plays of all time, so the plays of a week are the difference between the counts of today and those of a week ago.
class PlayCountSnapshot {
  const PlayCountSnapshot(this.day, this.counts);

  /// Midnight of the day, local time.
  final DateTime day;
  final Map<String, int> counts;

  Map<String, Object?> toJson() => {
    'day': day.toIso8601String(),
    'counts': counts,
  };

  static PlayCountSnapshot? fromJson(Map<String, dynamic> json) {
    try {
      return PlayCountSnapshot(DateTime.parse(json['day'] as String), {
        for (final e in (json['counts'] as Map<String, dynamic>).entries)
          e.key: e.value as int,
      });
    } on Object {
      return null;
    }
  }
}

/// How far back the plays of the week reach.
const playWeek = Duration(days: 7);

/// How long a snapshot is kept: a week, and a week more so that one at least a week old always remains.
const _keep = Duration(days: 14);

DateTime _midnight(DateTime t) => DateTime(t.year, t.month, t.day);

/// [history] with the counts of [albums] added to the snapshot of the day [now] falls on. A count already in that snapshot stays as it was first seen, so an album that enters the lists later in the day, once played, is counted from then. Snapshots older than two weeks go. Returns [history] itself when nothing changed, so nothing is written.
List<PlayCountSnapshot> recordPlayCounts(
  List<PlayCountSnapshot> history,
  Iterable<Album> albums,
  DateTime now,
) {
  final today = _midnight(now);
  final kept = [
    for (final s in history)
      if (!s.day.isBefore(today.subtract(_keep))) s,
  ];
  final current = kept.where((s) => s.day == today).firstOrNull;
  final counts = {...?current?.counts};
  for (final album in albums) {
    counts.putIfAbsent(album.id, () => album.playCount);
  }
  if (kept.length == history.length &&
      current != null &&
      counts.length == current.counts.length) {
    return history;
  }
  return [
    for (final s in kept)
      if (s.day != today) s,
    PlayCountSnapshot(today, counts),
  ]..sort((a, b) => a.day.compareTo(b.day));
}

/// The plays each of [albums] gained over the last week: since the newest snapshot at least a week old that holds the album, or, for an album the lists hold for less than a week, since the first snapshot that holds it.
Map<String, int> weeklyPlays(
  Iterable<Album> albums,
  List<PlayCountSnapshot> history,
  DateTime now,
) {
  final weekAgo = _midnight(now).subtract(playWeek);
  final gains = <String, int>{};
  for (final album in albums) {
    int? base;
    for (final s in history) {
      final count = s.counts[album.id];
      if (count == null) continue;
      if (!s.day.isAfter(weekAgo) || base == null) base = count;
      if (s.day.isAfter(weekAgo)) break;
    }
    final gain = album.playCount - (base ?? album.playCount);
    if (gain > 0) gains[album.id] = gain;
  }
  return gains;
}

/// The artists played most over the week, most first, each with the album of theirs played most that week. An artist is known by its ID, or by its name when the server gives none.
List<({String id, String name, Album album})> weeklyArtists(
  List<Album> albums,
  Map<String, int> gains,
) {
  final total = <String, int>{};
  final best = <String, Album>{};
  final names = <String, String>{};
  for (final album in albums) {
    final gain = gains[album.id];
    final artist = album.artist;
    if (gain == null || artist == null || artist.isEmpty) continue;
    final id = album.artistId ?? artist.toLowerCase();
    total[id] = (total[id] ?? 0) + gain;
    names[id] = artist;
    if (gain > (gains[best[id]?.id] ?? 0)) best[id] = album;
  }
  final ids = _byPlays(total.keys.toList(), total);
  return [for (final id in ids) (id: id, name: names[id]!, album: best[id]!)];
}

/// [ids] sorted by [plays], most first; equal ones keep the order of the lists, which [List.sort] does not promise.
List<String> _byPlays(List<String> ids, Map<String, int> plays) {
  final indexed = [for (final (i, id) in ids.indexed) (i, id)]
    ..sort((a, b) {
      final byPlays = plays[b.$2]!.compareTo(plays[a.$2]!);
      return byPlays != 0 ? byPlays : a.$1.compareTo(b.$1);
    });
  return [for (final (_, id) in indexed) id];
}

/// The snapshots of the play counts, stored under `home.playCounts`: about forty albums a day for two weeks, a few kilobytes.
class PlayCountHistoryNotifier extends Notifier<List<PlayCountSnapshot>> {
  static const key = 'home.playCounts';

  @override
  List<PlayCountSnapshot> build() {
    final raw = ref.read(sharedPreferencesProvider).getString(key);
    if (raw == null) return const [];
    try {
      return [
        for (final j in jsonDecode(raw) as List)
          ?PlayCountSnapshot.fromJson(j as Map<String, dynamic>),
      ];
    } on FormatException {
      return const [];
    }
  }

  Future<void> save(List<PlayCountSnapshot> history) async {
    if (identical(history, state)) return;
    state = history;
    await ref
        .read(sharedPreferencesProvider)
        .setString(key, jsonEncode([for (final s in history) s.toJson()]));
  }
}

final playCountHistoryProvider =
    NotifierProvider<PlayCountHistoryNotifier, List<PlayCountSnapshot>>(
      PlayCountHistoryNotifier.new,
    );
