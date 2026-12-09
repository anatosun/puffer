import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/app/playback_providers.dart';
import 'package:puffer/app/providers.dart';
import 'package:puffer/data/db/database.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/ui/widgets/format_badge.dart';
import 'package:puffer/ui/widgets/tiles.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;

  /// The downloaded files of the songs, by song ID.
  var files = <String, TrackFile>{};

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    files = {};
  });

  /// The rows of [songs] on a phone: as on the page of an album by [albumArtist], or as in a playlist without one.
  Widget rows(List<Track> songs, {String? albumArtist}) => ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      connectivityProvider.overrideWithValue(const AsyncData([])),
      nowPlayingProvider.overrideWithValue(const AsyncData(null)),
      maClientProvider.overrideWithValue(null),
      trackFileProvider.overrideWith((ref, id) => Stream.value(files[id])),
    ],
    child: MaterialApp(
      home: Material(
        child: Consumer(
          builder: (context, ref, _) {
            final album = albumArtist != null;
            return ListView(
              children: [
                for (var i = 0; i < songs.length; i++)
                  TrackTile(
                    key: ValueKey(songs[i].id),
                    tracks: songs,
                    index: i,
                    showArtwork: !album,
                    showNumber: album,
                    showArtist: !album || albumShowsArtists(albumArtist, songs),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );

  Track song(String id, String artist, {int rating = 0}) => Track({
    'id': id,
    'title': 'Song $id',
    'artist': artist,
    'duration': 200,
    'userRating': ?(rating > 0 ? rating : null),
  });

  double heightOf(WidgetTester tester, String id) =>
      tester.getSize(find.byKey(ValueKey(id))).height;

  testWidgets('in a playlist the stars sit below the artist, and every row '
      'keeps their room', (tester) async {
    await tester.pumpWidget(
      rows([song('1', 'Someone', rating: 4), song('2', 'Someone else')]),
    );
    final artist = tester.getTopLeft(find.text('Someone'));
    final stars = tester.getTopLeft(find.byType(TrackStars));
    expect(stars.dy, greaterThan(artist.dy));
    expect(stars.dx, closeTo(artist.dx, 1));
    expect(heightOf(tester, '1'), heightOf(tester, '2'));
  });

  testWidgets('a list without ratings has no line for the stars', (
    tester,
  ) async {
    await tester.pumpWidget(rows([song('1', 'Someone'), song('2', 'Other')]));
    final rated = heightOf(tester, '1');
    await tester.pumpWidget(
      rows([song('3', 'Someone', rating: 2), song('4', 'Other')]),
    );
    expect(heightOf(tester, '4'), greaterThan(rated));
  });

  testWidgets('an album hides the artist when every song is by the album '
      'artist', (tester) async {
    await tester.pumpWidget(
      rows([
        song('1', 'The band', rating: 3),
        song('2', 'The band'),
      ], albumArtist: 'The band'),
    );
    expect(find.text('The band'), findsNothing);
    // The stars go below the title, and the unrated song keeps their room.
    final title = tester.getCenter(find.text('Song 1'));
    final stars = tester.getCenter(find.byType(TrackStars));
    expect(stars.dy, greaterThan(title.dy));
    expect(heightOf(tester, '1'), heightOf(tester, '2'));
  });

  testWidgets('one song by another artist shows the artist on every row of '
      'the album', (tester) async {
    await tester.pumpWidget(
      rows([
        song('1', 'The band', rating: 5),
        song('2', 'The band feat. Guest'),
        song('3', 'The band'),
      ], albumArtist: 'The band'),
    );
    expect(find.text('The band'), findsNWidgets(2));
    expect(find.text('The band feat. Guest'), findsOneWidget);
    // The stars go below the artist, and every row has the same height.
    final artist = tester.getCenter(find.text('The band').first);
    final stars = tester.getCenter(find.byType(TrackStars));
    expect(stars.dy, greaterThan(artist.dy));
    expect(heightOf(tester, '1'), heightOf(tester, '2'));
    expect(heightOf(tester, '1'), heightOf(tester, '3'));
  });

  testWidgets('quality badges show the codec and the quality of the file, and '
      'the codec alone when the quality is unknown, only once turned on', (
    tester,
  ) async {
    Track file(String id, Map<String, Object> format) => Track({
      'id': id,
      'title': 'Song $id',
      'artist': 'Someone',
      'duration': 200,
      ...format,
    });
    final songs = [
      file('1', {'suffix': 'flac', 'bitDepth': 24, 'samplingRate': 96000}),
      file('2', {'suffix': 'mp3', 'bitRate': 320}),
      file('3', {'suffix': 'opus'}),
    ];

    /// The badge of a song with [label], leaving out the invisible one that holds the width of the column.
    Finder badge(String label) => find.descendant(
      of: find.byType(TrackFormatBadge),
      matching: find.text(label),
    );

    await tester.pumpWidget(rows(songs));
    expect(find.byType(TrackQuality), findsNothing);

    await prefs.setBool('experience.trackQuality', true);
    // A new scope reads the setting again.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(rows(songs));
    // The labels of a list leave out the units.
    expect(badge('FLAC 24/96'), findsOneWidget);
    expect(badge('MP3 320k'), findsOneWidget);
    expect(badge('OPUS'), findsOneWidget);
    // The badges start at the same left edge, whatever the length of their label.
    final left = tester.getTopLeft(badge('FLAC 24/96')).dx;
    expect(tester.getTopLeft(badge('MP3 320k')).dx, left);
    expect(tester.getTopLeft(badge('OPUS')).dx, left);

    // A song downloaded as MP3 shows the stored file: 8 MB over 200 seconds is 320 kbit/s.
    files = {
      '1': TrackFile(
        trackId: '1',
        status: FileStatus.complete,
        progress: 1,
        path: '/music/01 Song 1.mp3',
        size: 8000000,
        createdAt: DateTime(2026),
      ),
    };
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(rows(songs));
    await tester.pump();
    expect(badge('FLAC 24/96'), findsNothing);
    expect(badge('MP3 320k'), findsNWidgets(2));
  });

  testWidgets('the badges of a page take its colour, and else the accent', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'experience.trackQuality': true});
    prefs = await SharedPreferences.getInstance();
    final songs = [
      Track(const {'id': '1', 'title': 'Song 1', 'suffix': 'mp3'}),
    ];
    Color colourOf() => tester.widget<Text>(find.text('MP3')).style!.color!;

    await tester.pumpWidget(rows(songs));
    final accent = Theme.of(tester.element(find.text('MP3'))).colorScheme;
    expect(colourOf(), accent.primary);

    const album = Color(0xFF3366CC);
    await tester.pumpWidget(
      FormatBadgeColour(color: album, child: rows(songs)),
    );
    expect(colourOf(), album);
  });
}
