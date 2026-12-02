import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/app/providers.dart';
import 'package:puffer/app/signal_path_providers.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/features/now_playing/signal_path_sheet.dart';
import 'package:puffer/playback/signal_path.dart';

void main() {
  testWidgets(
    'the signal path shows its verdict and stages, and leads to the song info',
    (tester) async {
      final track = Track({'id': 't1', 'title': 'Song', 'suffix': 'flac'});
      const path = SignalPath([
        SignalStage(
          title: 'Source',
          detail: 'FLAC · 24 bit · 96 kHz',
          mark: StageMark.intact,
        ),
        SignalStage(
          title: 'Output',
          detail: 'AirPods Pro',
          note: 'Bluetooth',
          mark: StageMark.lossy,
        ),
      ]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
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
      // The verdict is a coloured dot, without a word or a legend; screen readers read it.
      expect(find.text('Lossy'), findsNothing);
      expect(find.text('Bit-perfect'), findsNothing);
      expect(find.bySemanticsLabel('Lossy'), findsOneWidget);
      semantics.dispose();
      expect(find.text('FLAC · 24 bit · 96 kHz'), findsOneWidget);
      expect(find.text('AirPods Pro'), findsOneWidget);
      expect(find.text('Song info'), findsOneWidget);
      // Offline, nothing streams, so the streaming quality is not offered.
      expect(find.text('Streaming quality'), findsNothing);
    },
  );
}
