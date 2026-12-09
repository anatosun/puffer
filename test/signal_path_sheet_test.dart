import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/app/providers.dart';
import 'package:puffer/app/signal_path_providers.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/features/now_playing/signal_path_sheet.dart';
import 'package:puffer/playback/signal_path.dart';
import 'package:puffer/ui/widgets/format_badge.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'the signal path shows its verdict and stages, and leads to the song info',
    (tester) async {
      final track = Track({'id': 't1', 'title': 'Song', 'suffix': 'flac'});
      const path = SignalPath([
        SignalStage(
          title: 'Source',
          detail: 'File on the server',
          badge: 'FLAC 24/96',
          mark: StageMark.intact,
        ),
        SignalStage(
          title: 'Output',
          detail: 'AirPods Pro',
          note: 'Bluetooth',
          badge: '48 kHz',
          mark: StageMark.lossy,
        ),
      ]);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            signalPathProvider.overrideWithValue(path),
            isOfflineProvider.overrideWithValue(true),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => showSignalPath(context, track),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      final semantics = tester.ensureSemantics();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Signal path'), findsOneWidget);
      // The stages show their format in the badge of the player, in a column at the right, each badge at its left edge.
      Finder shown(String label) =>
          find.widgetWithText(FormatBadge, label).hitTestable();
      final source = shown('FLAC 24/96');
      final output = shown('48 kHz');
      expect(source, findsOneWidget);
      expect(tester.getTopLeft(source).dx, tester.getTopLeft(output).dx);
      expect(
        tester.getTopRight(source).dx,
        greaterThan(tester.getTopRight(find.text('AirPods Pro')).dx),
      );
      // The verdict is a coloured dot, without a word or a legend; screen readers read it.
      expect(find.text('Lossy'), findsNothing);
      expect(find.text('Bit-perfect'), findsNothing);
      expect(find.bySemanticsLabel('Lossy'), findsOneWidget);
      semantics.dispose();
      expect(find.text('AirPods Pro'), findsOneWidget);
      expect(find.text('Song info'), findsOneWidget);
      // Offline, nothing streams, so the streaming quality is not offered.
      expect(find.text('Streaming quality'), findsNothing);
    },
  );
}
