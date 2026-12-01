import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:puffer/app/playback_providers.dart';
import 'package:puffer/app/providers.dart';
import 'package:puffer/data/music_assistant/ma_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeClient extends Mock implements MusicAssistantClient {}

class _Output extends OutputNotifier {
  @override
  String? build() => null;

  void set(String? id) => state = id;
}

class _Visible extends AppVisibleNotifier {
  @override
  bool build() => true;

  void set(bool value) => state = value;
}

void main() {
  late _FakeClient client;
  late ProviderContainer container;
  late StreamController<List<ConnectivityResult>> networks;
  late List<ConnectivityResult> networksNow;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    networksNow = [ConnectivityResult.wifi];
    client = _FakeClient();
    when(() => client.check()).thenAnswer((_) async {});
    when(() => client.status).thenReturn(MaConnectionStatus.connected);
    when(() => client.statusStream).thenAnswer((_) => const Stream.empty());
    when(() => client.players).thenReturn(const {});
    when(() => client.playersStream).thenAnswer((_) => const Stream.empty());
    networks = StreamController<List<ConnectivityResult>>.broadcast();
    addTearDown(networks.close);
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        connectivityProvider.overrideWith((ref) => networks.stream),
        connectivityCheckProvider.overrideWithValue(() async => networksNow),
        maClientProvider.overrideWithValue(client),
        outputProvider.overrideWith(_Output.new),
        appVisibleProvider.overrideWith(_Visible.new),
      ],
    );
    addTearDown(container.dispose);
    container.listen(maEagerReconnectProvider, (_, _) {});
    container.listen(maResyncProvider, (_, _) {});
  });

  _Output output() => container.read(outputProvider.notifier) as _Output;
  _Visible visible() => container.read(appVisibleProvider.notifier) as _Visible;

  test('playing on this device, retries back off', () {
    verifyNever(() => client.startWaiting());
  });

  test('on a speaker, a lost connection is retried at once', () async {
    output().set('kitchen');
    await container.pump();
    verify(() => client.startWaiting()).called(1);

    output().set(null);
    await container.pump();
    verify(() => client.stopWaiting()).called(1);
  });

  test('hidden, retries back off even on a speaker', () async {
    output().set('kitchen');
    await container.pump();
    verify(() => client.startWaiting()).called(1);

    visible().set(false);
    await container.pump();
    verify(() => client.stopWaiting()).called(1);
    verifyNever(() => client.startWaiting());

    visible().set(true);
    await container.pump();
    verify(() => client.startWaiting()).called(1);
  });

  group('coming back to the screen', () {
    Future<void> comeBack() async {
      visible().set(false);
      await container.pump();
      visible().set(true);
      await container.pump();
      await pumpEventQueue();
    }

    test('playing on this device, does nothing', () async {
      await comeBack();
      verifyNever(() => client.check());
    });

    test('on a speaker, checks the connection', () async {
      output().set('kitchen');
      await container.pump();
      await comeBack();
      verify(() => client.check()).called(1);
    });

    test(
      'on a speaker away from home, leaves it when the setting is on',
      () async {
        output().set('kitchen');
        await container.pump();
        networksNow = [ConnectivityResult.mobile];
        await comeBack();
        // Off, the app stays on the speaker.
        expect(container.read(outputProvider), 'kitchen');
        verify(() => client.check()).called(1);

        await container.read(leaveSpeakerAwayProvider.notifier).set(true);
        await comeBack();
        expect(container.read(outputProvider), isNull);
        verifyNever(() => client.check());
      },
    );
  });

  test('a change of network checks the connection only on a speaker', () async {
    output().set('kitchen');
    await container.pump();
    // The first report is no change.
    networks.add([ConnectivityResult.wifi]);
    await pumpEventQueue();
    verifyNever(() => client.check());
    networks.add([ConnectivityResult.mobile]);
    await pumpEventQueue();
    verify(() => client.check()).called(1);

    output().set(null);
    await container.pump();
    networks.add([ConnectivityResult.wifi]);
    await pumpEventQueue();
    verifyNever(() => client.check());
  });
}
