import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:puffer/data/music_assistant/ma_client.dart';
import 'package:puffer/data/music_assistant/ma_models.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/playback/ma_playback_controller.dart';

/// A Music Assistant server that answers the commands the client sends and records them.
class FakeServer {
  late HttpServer _server;
  WebSocket? socket;
  final commands = <Map<String, dynamic>>[];
  String validToken = 'secret';

  /// The answer to `player_queues/items`, when a test sets one.
  List<Map<String, Object?>>? queueItems;

  /// Commands answered with an error, as a server too old to know them does.
  final rejected = <String>{};

  /// While set, commands are recorded but get no answer, as over a socket the network cut without closing it.
  bool silent = false;

  /// How many WebSocket connections the server accepted.
  int connections = 0;

  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}');

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final ws = await WebSocketTransformer.upgrade(request);
      socket = ws;
      connections++;
      ws.add(
        jsonEncode({
          'server_id': 'x',
          'server_version': '2.9.0',
          'schema_version': 30,
          'min_supported_schema_version': 28,
        }),
      );
      ws.listen((raw) {
        final msg = jsonDecode(raw as String) as Map<String, dynamic>;
        commands.add(msg);
        if (silent) return;
        if (msg['command'] == 'player_queues/items' && queueItems != null) {
          ws.add(
            jsonEncode({'message_id': msg['message_id'], 'result': queueItems}),
          );
          return;
        }
        if (msg['command'] == 'player_queues/items') {
          // Long lists arrive in parts.
          ws.add(
            jsonEncode({
              'message_id': msg['message_id'],
              'result': [
                {'queue_item_id': 'a'},
              ],
              'partial': true,
            }),
          );
          ws.add(
            jsonEncode({
              'message_id': msg['message_id'],
              'result': [
                {'queue_item_id': 'b'},
              ],
            }),
          );
          return;
        }
        ws.add(jsonEncode(_answer(msg)));
      });
    });
  }

  Map<String, dynamic> _answer(Map<String, dynamic> msg) {
    final id = msg['message_id'];
    if (rejected.contains(msg['command'])) {
      return {'message_id': id, 'error_code': 1, 'details': 'Invalid command'};
    }
    final args = msg['args'] as Map<String, dynamic>? ?? const {};
    switch (msg['command']) {
      case 'auth':
        return args['token'] == validToken
            ? {
                'message_id': id,
                'result': {'authenticated': true},
              }
            : {
                'message_id': id,
                'error_code': 23,
                'details': 'Invalid or expired token',
              };
      case 'auth/login':
        return {
          'message_id': id,
          'result': {
            'success': args['password'] == 'pw',
            'access_token': 'secret',
          },
        };
      case 'players/all':
        return {
          'message_id': id,
          'result': [
            {
              'player_id': 'kitchen',
              'name': 'Kitchen',
              'available': true,
              'playback_state': 'idle',
              'volume_level': 30,
            },
          ],
        };
      case 'player_queues/all':
        return {
          'message_id': id,
          'result': [
            {
              'queue_id': 'kitchen',
              'active': false,
              'state': 'idle',
              'items': 0,
            },
          ],
        };
      default:
        return {'message_id': id, 'result': null};
    }
  }

  void send(Map<String, dynamic> message) => socket!.add(jsonEncode(message));

  Future<void> stop() => _server.close(force: true);
}

void main() {
  late FakeServer server;

  setUp(() async {
    server = FakeServer();
    await server.start();
  });

  tearDown(() => server.stop());

  Future<MusicAssistantClient> connected() async {
    final client = MusicAssistantClient(server.base, 'secret');
    await client.connect();
    return client;
  }

  test('keeps the URL as written, without adding a port', () {
    expect(
      normaliseMaUrl(' http://ma.local:8095/ ').toString(),
      'http://ma.local:8095',
    );
    expect(normaliseMaUrl('http://ma.local').toString(), 'http://ma.local');
    expect(
      normaliseMaUrl('https://ma.example.com/music-assistant/').toString(),
      'https://ma.example.com/music-assistant',
    );
  });

  test('refuses an address without http or https', () {
    for (final input in ['ma.local', 'ma.local:8095', 'ws://ma.local', '']) {
      expect(() => normaliseMaUrl(input), throwsFormatException, reason: input);
    }
  });

  test('logs in and returns the access token', () async {
    expect(
      await maLogin(server.base, username: 'me', password: 'pw'),
      'secret',
    );
    await expectLater(
      maLogin(server.base, username: 'me', password: 'wrong'),
      throwsA(isA<MaException>()),
    );
  });

  test('a token is checked against the server before it is stored', () async {
    await maCheckToken(server.base, 'secret');
    await expectLater(
      maCheckToken(server.base, 'wrong'),
      throwsA(isA<MaException>().having((e) => e.code, 'code', 23)),
    );
  });

  test(
    'a server out of reach fails the sign-in with a clear message',
    () async {
      // Nothing listens on a port just released.
      final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final url = 'http://127.0.0.1:${closed.port}';
      await closed.close();
      Object? error;
      try {
        await maCheckToken(Uri.parse(url), 'secret');
      } on Object catch (e) {
        error = e;
      }
      expect(error, isNotNull);
      expect(
        maSignInError(error!, url),
        contains('Cannot reach Music Assistant'),
      );
      expect(
        maSignInError(const MaException(23, 'Invalid'), url),
        contains('rejected the token'),
      );
    },
  );

  test('authenticates and loads players and queues', () async {
    final client = await connected();
    expect(client.status, MaConnectionStatus.connected);
    expect(client.players['kitchen']!.name, 'Kitchen');
    expect(client.queues['kitchen']!.state, MaPlaybackState.idle);
    await client.close();
  });

  test('an invalid token stops reconnecting', () async {
    server.validToken = 'other';
    final client = await connected();
    expect(client.status, MaConnectionStatus.unauthorized);
    await client.close();
  });

  test('events update players and queues', () async {
    final client = await connected();
    final update = client.playersStream.first;
    server.send({
      'event': 'player_updated',
      'object_id': 'kitchen',
      'data': {
        'player_id': 'kitchen',
        'name': 'Kitchen',
        'available': true,
        'playback_state': 'playing',
        'volume_level': 50,
      },
    });
    expect((await update)['kitchen']!.volume, 50);
    await client.close();
  });

  test(
    'raising the volume of a muted player unmutes it, and its group members',
    () async {
      final client = await connected();
      MaPlayer player(String id, {bool muted = false, List<String>? members}) =>
          MaPlayer({
            'player_id': id,
            'available': true,
            'volume_level': 0,
            'volume_muted': muted,
            'group_members': ?members,
          });
      client.players = {
        'living': player('living', members: ['living', 'kitchen', 'hall']),
        'kitchen': player('kitchen', muted: true),
        'hall': player('hall'),
      };
      List<Map<String, dynamic>> mutes() => [
        for (final c in server.commands)
          if (c['command'] == 'players/cmd/volume_mute') c['args'],
      ];

      await client.setVolume(player('kitchen', muted: true), 0);
      expect(mutes(), isEmpty);

      await client.setVolume(client.players['living']!, 20);
      expect(mutes(), [
        {'player_id': 'kitchen', 'muted': false},
      ]);
      await client.close();
    },
  );

  test('a muted player shows a volume of 0', () {
    const muted = MaPlayer({
      'player_id': 'kitchen',
      'volume_level': 40,
      'volume_muted': true,
    });
    const unmuted = MaPlayer({'player_id': 'hall', 'volume_level': 40});
    expect(muted.shownVolume(), 0);
    expect(muted.shownVolume(alone: true), 0);
    expect(unmuted.shownVolume(), 40);
    expect(const MaPlayer({'player_id': 'x'}).shownVolume(), isNull);
  });

  test('joins partial results', () async {
    final client = await connected();
    final items = await client.queueItems('kitchen');
    expect(items.map((i) => i.id), ['a', 'b']);
    await client.close();
  });

  test('the controller sends tracks as provider URIs or stream URLs', () async {
    final client = await connected();
    final tracks = [
      Track({'id': 't1', 'title': 'One'}),
      Track({'id': 't2', 'title': 'Two'}),
    ];

    final withProvider = MusicAssistantPlaybackController(
      client,
      'kitchen',
      providerInstance: 'opensubsonic--abc',
      streamUri: (t) => Uri.parse('http://subsonic/rest/stream?id=${t.id}'),
    );
    await withProvider.playTracks(tracks);
    final play = server.commands.lastWhere(
      (c) => c['command'] == 'player_queues/play_media',
    );
    expect(play['args'], {
      'queue_id': 'kitchen',
      'media': ['opensubsonic--abc://track/t1', 'opensubsonic--abc://track/t2'],
      'option': 'replace',
      'shuffle': false,
    });

    final withUrls = MusicAssistantPlaybackController(
      client,
      'kitchen',
      streamUri: (t) => Uri.parse('http://subsonic/rest/stream?id=${t.id}'),
    );
    await withUrls.addTracks(tracks.take(1).toList());
    final add = server.commands.lastWhere(
      (c) => c['command'] == 'player_queues/play_media',
    );
    expect((add['args'] as Map)['media'], [
      'http://subsonic/rest/stream?id=t1',
    ]);
    expect((add['args'] as Map)['option'], 'add');

    withProvider.dispose();
    withUrls.dispose();
    await client.close();
  });

  test(
    'a song picked in a list starts playing, with the songs before it kept',
    () async {
      final client = await connected();
      final controller = MusicAssistantPlaybackController(
        client,
        'kitchen',
        providerInstance: 'opensubsonic--abc',
        streamUri: (t) => Uri.parse('http://subsonic/rest/stream?id=${t.id}'),
      );
      final before = server.commands.length;
      await controller.playTracks([
        Track({'id': 't1', 'title': 'One'}),
        Track({'id': 't2', 'title': 'Two'}),
        Track({'id': 't3', 'title': 'Three'}),
      ], index: 1);
      // The controller also reads the queue in the background; only the playback commands count.
      const playback = {
        'player_queues/clear',
        'player_queues/play_media',
        'player_queues/play_index',
        'player_queues/play',
      };
      final sent = [
        for (final c in server.commands.skip(before))
          if (playback.contains(c['command'])) c,
      ];
      expect(
        [for (final c in sent) c['command']],
        [
          'player_queues/clear',
          'player_queues/play_media',
          'player_queues/play_index',
        ],
      );
      expect(sent[1]['args'], {
        'queue_id': 'kitchen',
        'media': [
          'opensubsonic--abc://track/t1',
          'opensubsonic--abc://track/t2',
          'opensubsonic--abc://track/t3',
        ],
        'option': 'add',
        'shuffle': false,
      });
      expect(sent[2]['args'], {'queue_id': 'kitchen', 'index': 1});
      controller.dispose();
      await client.close();
    },
  );

  test('a queue item keeps its track when an update leaves out its provider mappings', () async {
    final client = await connected();
    final controller = MusicAssistantPlaybackController(
      client,
      'kitchen',
      providerInstance: 'opensubsonic--abc',
      streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
    );
    // Three tracks sent against the two items the fake server lists, so the queue order cannot stand in for the mappings.
    await controller.playTracks([
      Track({'id': 't1', 'title': 'One'}),
      Track({'id': 't2', 'title': 'Two'}),
      Track({'id': 't3', 'title': 'Three'}),
    ]);
    Map<String, dynamic> update(Map<String, dynamic> media) => {
      'event': 'queue_updated',
      'object_id': 'kitchen',
      'data': {
        'queue_id': 'kitchen',
        'state': 'playing',
        'items': 2,
        'current_index': 0,
        'current_item': {
          'queue_item_id': 'q1',
          'name': 'One',
          'media_item': media,
        },
      },
    };
    final mapped = controller.state.firstWhere((np) => np?.track != null);
    server.send(
      update({
        'name': 'One',
        'provider_mappings': [
          {'item_id': 't1', 'provider_instance': 'opensubsonic--abc'},
        ],
      }),
    );
    expect((await mapped)!.track?.id, 't1');

    // As after a seek: the same item, described without its mappings.
    final after = controller.state.skip(1).first;
    server.send(update({'name': 'One'}));
    expect((await after)!.track?.id, 't1');
    controller.dispose();
    await client.close();
  });

  test('now playing maps the queue item back to the Subsonic track', () async {
    final client = await connected();
    final controller = MusicAssistantPlaybackController(
      client,
      'kitchen',
      providerInstance: 'opensubsonic--abc',
      streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
    );
    await controller.playTracks([
      Track({'id': 't1', 'title': 'One', 'coverArt': 'al-1'}),
    ]);
    // Until the player plays, the song shows as loading.
    final next = controller.state.firstWhere((np) => np?.playing ?? false);
    server.send({
      'event': 'queue_updated',
      'object_id': 'kitchen',
      'data': {
        'queue_id': 'kitchen',
        'active': true,
        'state': 'playing',
        'items': 1,
        'current_index': 0,
        'elapsed_time': 12,
        'current_item': {
          'queue_id': 'kitchen',
          'queue_item_id': 'q1',
          'name': 'One',
          'duration': 200,
          'media_item': {
            'name': 'One',
            'provider_mappings': [
              {'item_id': 't1', 'provider_instance': 'opensubsonic--abc'},
            ],
          },
        },
      },
    });
    final np = (await next)!;
    expect(np.track?.id, 't1');
    expect(np.coverArt, 'al-1');
    expect(np.playing, isTrue);
    expect(np.outputName, 'Kitchen');
    controller.dispose();
    await client.close();
  });

  test('a picked song shows as loading until the player plays it', () async {
    final client = await connected();
    final errors = <Object>[];
    final controller = MusicAssistantPlaybackController(
      client,
      'kitchen',
      providerInstance: 'opensubsonic--abc',
      streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
      onError: errors.add,
      startTimeout: const Duration(milliseconds: 200),
    );
    await controller.playTracks([
      Track({'id': 't1', 'title': 'One'}),
      Track({'id': 't2', 'title': 'Two'}),
    ], index: 1);
    final loading = controller.current!;
    expect(loading.buffering, isTrue);
    expect(loading.playing, isFalse);
    expect(loading.track?.id, 't2');
    expect(loading.index, 1);
    expect(loading.queue.map((e) => e.trackId), ['t1', 't2']);

    // Nothing plays: after the timeout the person is told, and the wait ends.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(errors.single, isA<MaStartTimeout>());
    expect(controller.current?.buffering ?? false, isFalse);
    controller.dispose();
    await client.close();
  });

  test('pausing ends the wait for the start', () async {
    final client = await connected();
    final errors = <Object>[];
    final controller = MusicAssistantPlaybackController(
      client,
      'kitchen',
      streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
      onError: errors.add,
      startTimeout: const Duration(milliseconds: 100),
    );
    await controller.playTracks([
      Track({'id': 't1', 'title': 'One'}),
    ]);
    expect(controller.current!.buffering, isTrue);
    await controller.pause();
    expect(controller.current?.buffering ?? false, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(errors, isEmpty);
    controller.dispose();
    await client.close();
  });

  test('a paused queue that reports idle still shows', () async {
    final client = await connected();
    final controller = MusicAssistantPlaybackController(
      client,
      'kitchen',
      streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
    );
    final shown = controller.state.firstWhere((np) => np != null);
    server.send({
      'event': 'queue_updated',
      'object_id': 'kitchen',
      'data': {
        'queue_id': 'kitchen',
        'active': true,
        'state': 'idle',
        'items': 1,
        'current_index': 0,
        'elapsed_time': 42,
        'current_item': {
          'queue_id': 'kitchen',
          'queue_item_id': 'q1',
          'name': 'One',
          'media_item': {'name': 'One'},
        },
      },
    });
    final np = (await shown)!;
    expect(np.title, 'One');
    expect(np.playing, isFalse);
    expect(np.position, const Duration(seconds: 42));
    controller.dispose();
    await client.close();
  });

  test(
    'a controller replaced before its queue items arrive stays quiet',
    () async {
      final client = await connected();
      MusicAssistantPlaybackController(
        client,
        'kitchen',
        streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
      ).dispose();
      // The items the controller asked for at its start arrive after it closed.
      await pumpEventQueue();
      await client.close();
    },
  );

  test('now playing looks up a track queued by another client', () async {
    final client = await connected();
    final controller = MusicAssistantPlaybackController(
      client,
      'kitchen',
      streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
      lookupTrack: (id) async => Track({'id': id, 'title': 'Looked up'}),
    );
    final resolved = controller.state.firstWhere((np) => np?.track?.id == 't9');
    server.send({
      'event': 'queue_updated',
      'object_id': 'kitchen',
      'data': {
        'queue_id': 'kitchen',
        'active': true,
        'state': 'playing',
        'items': 1,
        'current_index': 0,
        'current_item': {
          'queue_id': 'kitchen',
          'queue_item_id': 'q1',
          'name': 'Nine',
          'media_item': {
            'name': 'Nine',
            'uri': 'http://navidrome/rest/stream?u=me&id=t9&v=1.16.1',
          },
        },
      },
    });
    expect((await resolved)!.title, 'Looked up');
    controller.dispose();
    await client.close();
  });

  test(
    'the queue shows the Subsonic tracks of items another client queued',
    () async {
      final client = await connected();
      Map<String, Object?> item(String id, String name) => {
        'queue_item_id': 'q-$id',
        'name': name,
        'media_item': {
          'name': name,
          'uri': 'http://navidrome/rest/stream?u=me&id=$id&v=1.16.1',
        },
      };
      server.queueItems = [item('t1', 'One'), item('t2', 'Two')];
      final looked = <String>[];
      final controller = MusicAssistantPlaybackController(
        client,
        'kitchen',
        streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
        lookupTrack: (id) async {
          looked.add(id);
          return Track({'id': id, 'title': 'Looked up $id'});
        },
      );
      final resolved = controller.state.firstWhere(
        (np) => np?.queue.length == 2 && np!.queue[1].title == 'Looked up t2',
      );
      server.send({
        'event': 'queue_updated',
        'object_id': 'kitchen',
        'data': {
          'queue_id': 'kitchen',
          'active': true,
          'state': 'playing',
          'items': 2,
          'current_index': 0,
          'current_item': item('t1', 'One'),
        },
      });
      final np = (await resolved)!;
      expect(np.title, 'Looked up t1');
      expect(
        [for (final e in np.queue) e.title],
        ['Looked up t1', 'Looked up t2'],
      );
      expect(looked, ['t1', 't2']);
      controller.dispose();
      await client.close();
    },
  );

  test(
    'the controller groups players, transfers the queue and stops',
    () async {
      final client = await connected();
      final controller = MusicAssistantPlaybackController(
        client,
        'kitchen',
        streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
      );
      await controller.setMembers(add: ['living']);
      await controller.transferTo('living');
      await controller.stop();
      final sent = server.commands
          .skip(3)
          .where((c) => c['command'] != 'player_queues/items')
          .map((c) => [c['command'], c['args']])
          .toList();
      expect(sent, [
        [
          'players/cmd/set_members',
          {
            'target_player': 'kitchen',
            'player_ids_to_add': ['living'],
          },
        ],
        [
          'player_queues/transfer',
          {'source_queue_id': 'kitchen', 'target_queue_id': 'living'},
        ],
        [
          'player_queues/stop',
          {'queue_id': 'kitchen'},
        ],
        [
          'player_queues/clear',
          {'queue_id': 'kitchen'},
        ],
      ]);
      controller.dispose();
      await client.close();
    },
  );

  test('a snapshot maps the queue items to Subsonic tracks', () async {
    final client = await connected();
    final controller = MusicAssistantPlaybackController(
      client,
      'kitchen',
      providerInstance: 'opensubsonic--abc',
      streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
      lookupTrack: (id) async => Track({'id': id, 'title': 'Looked up $id'}),
    );
    await pumpEventQueue();
    server.send({
      'event': 'queue_updated',
      'object_id': 'kitchen',
      'data': {
        'queue_id': 'kitchen',
        'active': true,
        'state': 'playing',
        'items': 2,
        'current_index': 1,
        'elapsed_time': 30,
      },
    });
    // The fake answers player_queues/items with items a and b, which have no provider mappings.
    await pumpEventQueue();
    expect(await controller.snapshot(), isNull);
    controller.dispose();
    await client.close();
  });

  test('images go through the proxy id, or the path when reachable', () {
    final base = Uri.parse('http://ma:8095');
    expect(
      const MaImage({'path': 'al-1', 'provider': 'x', 'proxy_id': 'abc'})
          .url(base)
          .toString(),
      'http://ma:8095/imageproxy/abc?size=512',
    );
    expect(
      const MaImage({'path': 'https://img/x.jpg', 'remotely_accessible': true})
          .url(base)
          .toString(),
      'https://img/x.jpg',
    );
    expect(const MaImage({'path': 'al-1', 'provider': 'x'}).url(base), isNull);
  });

  test(
    'a queue item from the Subsonic provider shows the Subsonic cover',
    () async {
      final client = await connected();
      final controller = MusicAssistantPlaybackController(
        client,
        'kitchen',
        providerInstance: 'opensubsonic--abc',
        streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
      );
      final next = controller.state.firstWhere((np) => np != null);
      server.send({
        'event': 'queue_updated',
        'object_id': 'kitchen',
        'data': {
          'queue_id': 'kitchen',
          'active': true,
          'state': 'paused',
          'items': 1,
          'current_index': 0,
          'current_item': {
            'queue_id': 'kitchen',
            'queue_item_id': 'q1',
            'name': 'Song added elsewhere',
            'image': {
              'path': 'al-9',
              'provider': 'opensubsonic--abc',
              'proxy_id': 'p9',
            },
          },
        },
      });
      final np = (await next)!;
      expect(np.coverArt, 'al-9');
      expect(np.title, 'Song added elsewhere');
      controller.dispose();
      await client.close();
    },
  );

  test(
    'reconnecting backs off to half a minute, but not while a screen waits',
    () {
      expect(
        [for (var i = 0; i < 8; i++) maRetryDelay(i, waiting: false).inSeconds],
        [1, 2, 4, 8, 16, 30, 30, 30],
      );
      expect(
        maRetryDelay(7, waiting: true),
        MusicAssistantClient.eagerRetryDelay,
      );
    },
  );

  test('a screen waiting for Music Assistant retries at once', () async {
    // A port nothing listens on: every attempt fails at once.
    final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = closed.port;
    await closed.close();
    var attempts = 0;
    final client = MusicAssistantClient(
      Uri.parse('http://127.0.0.1:$port'),
      't',
      connect: (uri) {
        attempts++;
        return WebSocketChannel.connect(uri);
      },
    );
    await client.connect();
    expect(attempts, 1);
    expect(client.status, MaConnectionStatus.disconnected);

    // The next retry would come in a second; the sheet opening tries now.
    client.startWaiting();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(attempts, 2);
    client.stopWaiting();
    await client.close();
  });

  test('a resting client stays down until it wakes', () async {
    final client = await connected();
    await client.rest();
    expect(client.status, MaConnectionStatus.disconnected);
    // Longer than the first retry would wait.
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(client.status, MaConnectionStatus.disconnected);

    client.wake();
    await client.statusStream.firstWhere(
      (s) => s == MaConnectionStatus.connected,
    );
    await client.close();
  });

  test(
    'a check reloads players and queues over a connection that answers',
    () async {
      final client = await connected();
      final synced = client.synced.first;
      await client.check();
      await synced;
      expect(server.connections, 1);
      expect(client.status, MaConnectionStatus.connected);
      await client.close();
    },
  );

  test('a check opens again a connection that no longer answers', () async {
    final client = MusicAssistantClient(
      server.base,
      'secret',
      checkTimeout: const Duration(milliseconds: 200),
    );
    await client.connect();
    server.silent = true;
    final check = client.check();
    // A second check while the first runs shares it.
    expect(identical(client.check(), check), isTrue);
    await client.statusStream.firstWhere(
      (s) => s == MaConnectionStatus.connecting,
    );
    server.silent = false;
    await check;
    expect(server.connections, 2);
    expect(client.status, MaConnectionStatus.connected);
    await client.close();
  });

  test('a check connects at once instead of waiting out the backoff', () async {
    final client = await connected();
    await server.socket!.close();
    await client.statusStream.firstWhere(
      (s) => s == MaConnectionStatus.disconnected,
    );
    // The first retry would come after a second.
    await client.check();
    expect(client.status, MaConnectionStatus.connected);
    await client.close();
  });

  test('the queue loads again after a resync, since events were missed while disconnected', () async {
    final client = await connected();
    final controller = MusicAssistantPlaybackController(
      client,
      'kitchen',
      streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
    );
    int loads() => server.commands
        .where((c) => c['command'] == 'player_queues/items')
        .length;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(loads(), 1);
    await client.check();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(loads(), 2);
    controller.dispose();
    await client.close();
  });

  test('Play album on a speaker replaces only what follows the song that plays', () async {
    final client = await connected();
    final controller = MusicAssistantPlaybackController(
      client,
      'kitchen',
      providerInstance: 'opensubsonic--abc',
      streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
    );
    final before = server.commands.length;
    await controller.continueWith([
      Track({'id': 't1', 'title': 'One'}),
      Track({'id': 't2', 'title': 'Two'}),
      Track({'id': 't3', 'title': 'Three'}),
    ], 1);
    final sent = [
      for (final c in server.commands.skip(before))
        if ((c['command'] as String).startsWith('player_queues/') &&
            c['command'] != 'player_queues/items')
          c,
    ];
    // One command, which leaves the song playing and what came before it alone.
    expect(sent.single['command'], 'player_queues/play_media');
    expect(sent.single['args'], {
      'queue_id': 'kitchen',
      'media': ['opensubsonic--abc://track/t3'],
      'option': 'replace_next',
      'shuffle': false,
    });
    controller.dispose();
    await client.close();
  });

  test(
    'a radio on a speaker replaces only what follows the song that plays',
    () async {
      final client = await connected();
      final controller = MusicAssistantPlaybackController(
        client,
        'kitchen',
        providerInstance: 'opensubsonic--abc',
        streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
      );
      // The queue plays its first item.
      server.send({
        'event': 'queue_updated',
        'object_id': 'kitchen',
        'data': {
          'queue_id': 'kitchen',
          'state': 'playing',
          'items': 2,
          'current_index': 0,
          'current_item': {'queue_item_id': 'a', 'name': 'Playing'},
        },
      });
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final before = server.commands.length;
      await controller.replaceUpcoming([
        Track({'id': 'r1', 'title': 'Similar'}),
        Track({'id': 'r2', 'title': 'Also similar'}),
      ]);
      final sent = [
        for (final c in server.commands.skip(before))
          if ((c['command'] as String).startsWith('player_queues/') &&
              c['command'] != 'player_queues/items')
            c,
      ];
      expect(sent.single['command'], 'player_queues/play_media');
      expect(sent.single['args'], {
        'queue_id': 'kitchen',
        'media': [
          'opensubsonic--abc://track/r1',
          'opensubsonic--abc://track/r2',
        ],
        'option': 'replace_next',
        'shuffle': false,
      });
      controller.dispose();
      await client.close();
    },
  );

  test(
    'Play album from its last song drops what was queued after it',
    () async {
      final client = await connected();
      final controller = MusicAssistantPlaybackController(
        client,
        'kitchen',
        streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
      );
      // The queue plays its first item, with one more after it.
      server.send({
        'event': 'queue_updated',
        'object_id': 'kitchen',
        'data': {
          'queue_id': 'kitchen',
          'state': 'playing',
          'items': 2,
          'current_index': 0,
          'current_item': {'queue_item_id': 'a', 'name': 'Last of the album'},
        },
      });
      server.send({'event': 'queue_items_updated', 'object_id': 'kitchen'});
      await Future<void>.delayed(const Duration(milliseconds: 100));

      final before = server.commands.length;
      await controller.continueWith([
        Track({'id': 't1', 'title': 'First'}),
        Track({'id': 't2', 'title': 'Last of the album'}),
      ], 1);
      final deletes = [
        for (final c in server.commands.skip(before))
          if (c['command'] == 'player_queues/delete_item') c['args'],
      ];
      expect(deletes, [
        {'queue_id': 'kitchen', 'item_id_or_index': 'b'},
      ]);
      expect(
        server.commands
            .skip(before)
            .where((c) => c['command'] == 'player_queues/play_media'),
        isEmpty,
      );
      controller.dispose();
      await client.close();
    },
  );

  group('Autoplay', () {
    Future<MusicAssistantPlaybackController> playingQueue(
      MusicAssistantClient client,
    ) async {
      final controller = MusicAssistantPlaybackController(
        client,
        'kitchen',
        streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
      );
      server.send({
        'event': 'queue_updated',
        'object_id': 'kitchen',
        'data': {
          'queue_id': 'kitchen',
          'state': 'playing',
          'items': 1,
          'current_index': 0,
          'repeat_mode': 'off',
          'autoplay_enabled': false,
          'current_item': {'queue_item_id': 'q1', 'name': 'Song'},
        },
      });
      await controller.state.firstWhere((np) => np != null);
      return controller;
    }

    List<Map<String, dynamic>> sentSince(int before) => [
      for (final c in server.commands.skip(before))
        if ({
          'player_queues/repeat',
          'player_queues/autoplay',
          'player_queues/dont_stop_the_music',
        }.contains(c['command']))
          c,
    ];

    test(
      'the queue reports its Autoplay, and turning it on is one command',
      () async {
        final client = await connected();
        final controller = await playingQueue(client);
        expect(controller.current!.autoplay, isFalse);

        final before = server.commands.length;
        await controller.setAutoplay(true);
        final sent = sentSince(before);
        // Repeat is left alone: the player offers no Autoplay while it is on.
        expect(
          [for (final c in sent) c['command']],
          ['player_queues/autoplay'],
        );
        expect((sent.single['args'] as Map)['autoplay_enabled'], isTrue);
        controller.dispose();
        await client.close();
      },
    );

    test('an older server gets the command under its former name', () async {
      server.rejected.add('player_queues/autoplay');
      final client = await connected();
      final errors = <Object>[];
      final controller = MusicAssistantPlaybackController(
        client,
        'kitchen',
        streamUri: (t) => Uri.parse('http://subsonic/${t.id}'),
        onError: errors.add,
      );
      final before = server.commands.length;
      await controller.setAutoplay(false);
      final sent = sentSince(before);
      expect(sent.last['command'], 'player_queues/dont_stop_the_music');
      expect(
        (sent.last['args'] as Map)['dont_stop_the_music_enabled'],
        isFalse,
      );
      expect(errors, isEmpty);
      controller.dispose();
      await client.close();
    });
  });
}
