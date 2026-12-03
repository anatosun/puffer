import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:puffer/app/playback_providers.dart';
import 'package:puffer/app/providers.dart';
import 'package:puffer/data/db/database.dart';
import 'package:puffer/data/repositories/library_repository.dart';
import 'package:puffer/data/subsonic/subsonic_client.dart';
import 'package:puffer/features/now_playing/waveform.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _credentials = ServerCredentials(
  baseUrl: 'http://navidrome',
  username: 'u',
  token: 't',
  salt: 's',
);

http.Response _ok(Map<String, Object?> body) => http.Response(
  jsonEncode({
    'subsonic-response': {'status': 'ok', ...body},
  }),
  200,
);

final _extensions = {
  'openSubsonicExtensions': [
    {
      'name': 'songWaveform',
      'versions': [1],
    },
  ],
};

final _waveform = {
  'waveform': {
    'id': 'song-1',
    'duration': 12.5,
    'samples': 4,
    'peaks': [0, 64, 255, 128],
  },
};

// A server with waveforms turned off answers getWaveform with a Subsonic error.
final _disabled = http.Response(
  jsonEncode({
    'subsonic-response': {
      'status': 'failed',
      'error': {'code': 0, 'message': 'waveforms are disabled on this server'},
    },
  }),
  200,
);

/// A client whose server answers each endpoint with [responses], and Subsonic error 70 for the rest.
SubsonicClient _client(
  Map<String, http.Response> responses, {
  List<Uri>? requests,
}) => SubsonicClient(
  _credentials,
  httpClient: MockClient((request) async {
    requests?.add(request.url);
    return responses[request.url.pathSegments.last] ??
        http.Response(
          jsonEncode({
            'subsonic-response': {
              'status': 'failed',
              'error': {'code': 70, 'message': 'not found'},
            },
          }),
          200,
        );
  }),
);

Future<ProviderContainer> _container(
  SubsonicClient client, {
  bool offline = false,
  Set<String> downloaded = const {},
  AppDatabase? database,
  Map<String, Object> settings = const {},
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues(settings);
  final prefs = await SharedPreferences.getInstance();
  final db = database ?? AppDatabase(NativeDatabase.memory());
  if (database == null) addTearDown(db.close);
  final c = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      clientProvider.overrideWithValue(client),
      isOfflineProvider.overrideWithValue(offline),
      databaseProvider.overrideWithValue(db),
      downloadedTrackIdSetProvider.overrideWithValue(downloaded),
      ...overrides,
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  group('SubsonicClient', () {
    test('getWaveform sends the id and the number of samples', () async {
      final requests = <Uri>[];
      final client = _client({
        'getWaveform': _ok(_waveform),
      }, requests: requests);
      expect(await client.getWaveform('song-1', samples: 4), [0, 64, 255, 128]);
      expect(requests.single.queryParameters['id'], 'song-1');
      expect(requests.single.queryParameters['samples'], '4');
    });

    test('supports waits for the extensions requested at login', () async {
      final client = _client({'getOpenSubsonicExtensions': _ok(_extensions)});
      final loading = client.loadExtensions();
      expect(await client.supports('songWaveform'), isTrue);
      expect(await client.supports('sonicSimilarity'), isFalse);
      await loading;
    });

    test('supports is false when the extensions cannot be loaded', () async {
      final client = SubsonicClient(
        _credentials,
        httpClient: MockClient((_) async => throw http.ClientException('down')),
      );
      final loading = client.loadExtensions(retryDelays: const []);
      expect(await client.supports('songWaveform'), isFalse);
      expect(await loading, isEmpty);
    });

    test(
      'the extensions load again when the server does not answer at first',
      () async {
        var calls = 0;
        final client = SubsonicClient(
          _credentials,
          httpClient: MockClient((_) async {
            if (++calls == 1) throw http.ClientException('down');
            return _ok(_extensions);
          }),
        );
        final extensions = await client.loadExtensions(
          retryDelays: const [Duration.zero],
        );
        expect(extensions, contains('songWaveform'));
        expect(calls, 2);
      },
    );

    test('octo-fiesta is recognised by its extension', () {
      expect(reportsOctoFiesta({'songWaveform', 'octoFiesta'}), isTrue);
      expect(reportsOctoFiesta({'songWaveform'}), isFalse);
    });
  });

  group('waveformProvider', () {
    test('returns the peaks when the server has the extension', () async {
      final client = _client({
        'getOpenSubsonicExtensions': _ok(_extensions),
        'getWaveform': _ok(_waveform),
      });
      client.loadExtensions();
      final c = await _container(client);
      expect(await c.read(waveformProvider('song-1').future), [
        0,
        64,
        255,
        128,
      ]);
    });

    test(
      'does not call getWaveform without the songWaveform extension',
      () async {
        final requests = <Uri>[];
        final client = _client({
          'getOpenSubsonicExtensions': _ok({'openSubsonicExtensions': []}),
        }, requests: requests);
        client.loadExtensions();
        final c = await _container(client);
        expect(await c.read(waveformProvider('song-1').future), isNull);
        expect(
          requests.map((u) => u.pathSegments.last),
          isNot(contains('getWaveform')),
        );
      },
    );

    test('returns null when the server refuses the request', () async {
      final client = _client({
        'getOpenSubsonicExtensions': _ok(_extensions),
        'getWaveform': _disabled,
      });
      client.loadExtensions();
      final c = await _container(client);
      expect(await c.read(waveformProvider('song-1').future), isNull);
    });

    test('returns null without a request when waveforms are off', () async {
      final requests = <Uri>[];
      final client = _client({
        'getOpenSubsonicExtensions': _ok(_extensions),
        'getWaveform': _ok(_waveform),
      }, requests: requests);
      client.loadExtensions();
      final c = await _container(
        client,
        settings: {'experience.waveformStyle': 'off'},
      );
      expect(await c.read(waveformProvider('song-1').future), isNull);
      expect(
        requests.map((u) => u.pathSegments.last),
        isNot(contains('getWaveform')),
      );
    });

    test('a downloaded song keeps its waveform, which shows offline', () async {
      final client = _client({
        'getOpenSubsonicExtensions': _ok(_extensions),
        'getWaveform': _ok(_waveform),
      });
      client.loadExtensions();
      final online = await _container(client, downloaded: {'song-1'});
      await online.read(waveformProvider('song-1').future);
      final db = online.read(databaseProvider);
      final requests = <Uri>[];
      final offline = await _container(
        _client(const {}, requests: requests),
        offline: true,
        database: db,
      );
      expect(await offline.read(waveformSupportedProvider.future), isTrue);
      expect(await offline.read(waveformProvider('song-1').future), [
        0,
        64,
        255,
        128,
      ]);
      expect(await offline.read(waveformProvider('song-2').future), isNull);
      expect(requests, isEmpty);
    });

    test('a song that is not downloaded keeps no waveform', () async {
      final client = _client({
        'getOpenSubsonicExtensions': _ok(_extensions),
        'getWaveform': _ok(_waveform),
      });
      client.loadExtensions();
      final c = await _container(client);
      await c.read(waveformProvider('song-1').future);
      expect(
        await c.read(repositoryProvider)!.storedWaveform('song-1'),
        isNull,
      );
    });

    test('returns null offline without any request', () async {
      final requests = <Uri>[];
      final client = _client({
        'getWaveform': _ok(_waveform),
      }, requests: requests);
      final c = await _container(client, offline: true);
      expect(await c.read(waveformProvider('song-1').future), isNull);
      expect(requests, isEmpty);
    });
  });

  test('the waveforms of the songs fetched ahead load with them', () async {
    final requests = <Uri>[];
    final client = _client({
      'getOpenSubsonicExtensions': _ok(_extensions),
      'getWaveform': _ok(_waveform),
    }, requests: requests);
    client.loadExtensions();
    final c = await _container(
      client,
      overrides: [
        nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
      ],
    );
    c.listen(playingWaveformProvider, (_, _) {});
    c.read(prefetchedTrackIdsProvider.notifier).set(['song-2', 'song-3']);
    c.read(playingWaveformProvider);
    await Future<void>.delayed(Duration.zero);
    await c.read(waveformProvider('song-3').future);
    expect(
      [
        for (final u in requests)
          if (u.pathSegments.last == 'getWaveform') u.queryParameters['id'],
      ],
      ['song-2', 'song-3'],
    );
  });

  group('timelineParts', () {
    test('the line is played up to the position, then loaded, then not', () {
      expect(timelineParts(0.25, 0.6), (played: 0.25, loaded: 0.6));
    });

    test('a load behind the position leaves no loaded part', () {
      expect(timelineParts(0.5, 0.2), (played: 0.5, loaded: 0.5));
    });

    test('both ends stay on the line', () {
      expect(timelineParts(-0.1, 1.4), (played: 0.0, loaded: 1.0));
    });
  });

  group('waveformBars', () {
    test('squares the quadratic mean of each group, relative to the loudest '
        'peak', () {
      expect(waveformBars([255, 255, 0, 0], 2), [1.0, 0.0]);
      // sqrt((255² + 0²) / 2) / 255 = 0.707…, squared 0.5
      expect(waveformBars([255, 0, 255, 255], 2)[0], closeTo(0.5, 1e-9));
    });

    test('repeats peaks when there are more bars than peaks', () {
      expect(waveformBars([255, 0], 4), [1.0, 1.0, 0.0, 0.0]);
    });

    test('draws silence as zero heights', () {
      expect(waveformBars([0, 0], 2), [0.0, 0.0]);
    });

    test('returns no bars without peaks', () {
      expect(waveformBars([], 10), isEmpty);
      expect(waveformBars([1, 2], 0), isEmpty);
    });
  });

  group('smoothBars', () {
    test('a lone peak spreads to its neighbours, nearest most', () {
      final smoothed = smoothBars([0, 0, 1, 0, 0]);
      expect(smoothed[2], closeTo(6 / 16, 1e-9));
      expect(smoothed[1], greaterThan(smoothed[0]));
      expect(smoothed[1], closeTo(smoothed[3], 1e-9));
    });

    test('even levels stay even, ends included', () {
      expect(smoothBars([0.5, 0.5, 0.5]), [0.5, 0.5, 0.5]);
      expect(smoothBars([]), isEmpty);
    });
  });

  group('waveforms of downloads', () {
    test('are fetched once each, one song at a time, and never without the extension', () async {
      final requests = <Uri>[];
      var running = 0;
      var most = 0;
      final client = SubsonicClient(
        _credentials,
        httpClient: MockClient((request) async {
          requests.add(request.url);
          if (request.url.pathSegments.last == 'getOpenSubsonicExtensions') {
            return _ok(_extensions);
          }
          running++;
          most = running > most ? running : most;
          await Future<void>.delayed(const Duration(milliseconds: 5));
          running--;
          return _ok(_waveform);
        }),
      );
      client.loadExtensions();
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repository = LibraryRepository(client, db, isOffline: () => false);
      await Future.wait([
        repository.storeWaveforms(['a', 'b']),
        repository.storeWaveforms(['b', 'c']),
      ]);
      final asked = [
        for (final u in requests)
          if (u.pathSegments.last == 'getWaveform') u.queryParameters['id'],
      ];
      expect(asked, ['a', 'b', 'c']);
      expect(most, 1);
      expect(await repository.storedWaveform('c'), [0, 64, 255, 128]);

      final bare = _client({
        'getOpenSubsonicExtensions': _ok({'openSubsonicExtensions': []}),
      }, requests: requests..clear());
      bare.loadExtensions();
      await LibraryRepository(
        bare,
        db,
        isOffline: () => false,
      ).storeWaveforms(['d']);
      expect(
        requests.map((u) => u.pathSegments.last),
        isNot(contains('getWaveform')),
      );
    });
  });

  test('a moment without network, as when the phone wakes, keeps the waveform and asks no more', () async {
    final requests = <Uri>[];
    final client = _client({
      'getOpenSubsonicExtensions': _ok(_extensions),
      'getWaveform': _ok(_waveform),
    }, requests: requests);
    client.loadExtensions();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final offline = NotifierProvider<_Flag, bool>(_Flag.new);
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        clientProvider.overrideWithValue(client),
        isOfflineProvider.overrideWith((ref) => ref.watch(offline)),
        databaseProvider.overrideWithValue(db),
        downloadedTrackIdSetProvider.overrideWithValue(const {}),
      ],
    );
    addTearDown(c.dispose);
    final seen = <List<int>?>[];
    c.listen(
      waveformProvider('song-1'),
      (_, next) => seen.add(next.value),
      fireImmediately: true,
    );
    await c.read(waveformProvider('song-1').future);
    final fetched = requests
        .where((u) => u.path.endsWith('getWaveform'))
        .length;

    c.read(offline.notifier).state = true;
    expect(await c.read(waveformSupportedProvider.future), isTrue);
    expect(await c.read(waveformProvider('song-1').future), [0, 64, 255, 128]);
    c.read(offline.notifier).state = false;
    expect(await c.read(waveformProvider('song-1').future), [0, 64, 255, 128]);

    expect(
      requests.where((u) => u.path.endsWith('getWaveform')),
      hasLength(fetched),
    );
    // Once loaded, the waveform never went away.
    expect(seen.skipWhile((p) => p == null), everyElement(isNotNull));
  });
}

class _Flag extends Notifier<bool> {
  @override
  bool build() => false;

  @override
  set state(bool value) => super.state = value;
}
