import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/app/playback_providers.dart';
import 'package:puffer/app/providers.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/features/now_playing/song_info.dart';
import 'package:puffer/ui/widgets/format_badge.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the song info shows the format of the file on the server '
      'beside the title, with the badges of the player turned off, even when '
      'the stream is transcoded', (tester) async {
    SharedPreferences.setMockInitialValues({'experience.playerFormat': false});
    final prefs = await SharedPreferences.getInstance();
    const track = Track({
      'id': 't1',
      'title': 'A song',
      'suffix': 'flac',
      'bitDepth': 24,
      'samplingRate': 96000,
      'duration': 200,
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          isOfflineProvider.overrideWithValue(true),
          deliveryProvider.overrideWith(
            (ref, id) => (
              source: PlayingSource.stream,
              format: 'opus',
              maxBitRate: 128,
              size: null,
            ),
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSongInfo(context, track),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final badge = find.widgetWithText(FormatBadge, 'FLAC 24/96');
    expect(badge, findsOneWidget);
    // At the right of the line of the title.
    expect(
      tester.getTopRight(badge).dx,
      closeTo(tester.getTopRight(find.byType(ListView)).dx - 16, 1),
    );
    expect(
      tester.getCenter(badge).dy,
      closeTo(tester.getCenter(find.text('A song').first).dy, 8),
    );
  });
}
