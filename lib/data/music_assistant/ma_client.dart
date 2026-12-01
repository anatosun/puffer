import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'ma_models.dart';
import '../../l10n/l10n.dart';

class MaException implements Exception {
  const MaException(this.code, this.message);

  final int code;
  final String message;

  @override
  String toString() => message;
}

class MaEvent {
  const MaEvent(this.event, this.objectId, this.data);

  final String event;
  final String? objectId;
  final Object? data;
}

enum MaConnectionStatus { connecting, connected, disconnected, unauthorized }

typedef ChannelFactory = WebSocketChannel Function(Uri uri);

/// How long to wait before reconnecting after [attempt] failed attempts: 1, 2, 4, 8, 16 and then 30 seconds, or [MusicAssistantClient.eagerRetryDelay] while a screen waits for the connection.
Duration maRetryDelay(int attempt, {required bool waiting}) => waiting
    ? MusicAssistantClient.eagerRetryDelay
    : Duration(seconds: min(30, 1 << min(attempt, 5)));

/// The base URL of a Music Assistant server as the person wrote it, which must name its scheme. Nothing is added, not even a port, since Music Assistant may sit behind a proxy on any port; a trailing slash, query and fragment are dropped.
Uri normaliseMaUrl(String input) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    throw FormatException(l10n.enterFullUrlMusicAssistant);
  }
  final path = uri.path.endsWith('/')
      ? uri.path.substring(0, uri.path.length - 1)
      : uri.path;
  return uri.replace(path: path, query: null, fragment: null);
}

Uri _wsUri(Uri base) => base.replace(
  scheme: base.scheme == 'https' ? 'wss' : 'ws',
  path: '${base.path}/ws',
);

/// How long a sign-in waits for Music Assistant before it counts as out of reach.
const maSignInTimeout = Duration(seconds: 10);

/// Sends one [command] in a WebSocket session of its own and returns its result, for signing in before a client exists. Throws [MaException] when Music Assistant answers with an error, and [TimeoutException] when it does not answer within [maSignInTimeout].
Future<MaJson> _askOnce(
  Uri base,
  String command,
  MaJson args,
  ChannelFactory? connect,
) async {
  final channel = (connect ?? WebSocketChannel.connect)(_wsUri(base));
  Future<MaJson> exchange() async {
    await channel.ready;
    final iterator = StreamIterator(
      channel.stream.map((m) => jsonDecode(m as String) as MaJson),
    );
    // Music Assistant speaks first, with its server info.
    if (!await iterator.moveNext()) {
      throw MaException(0, l10n.serverClosedConnection);
    }
    channel.sink.add(
      jsonEncode({'message_id': 'once', 'command': command, 'args': args}),
    );
    while (await iterator.moveNext()) {
      final message = iterator.current;
      if (message['message_id'] != 'once') continue;
      if (message.containsKey('error_code')) {
        throw MaException(
          message['error_code'] as int,
          message['details'] as String? ?? l10n.musicAssistantRefused,
        );
      }
      return message['result'] as MaJson? ?? const <String, dynamic>{};
    }
    throw MaException(0, l10n.serverClosedConnection);
  }

  try {
    return await exchange().timeout(maSignInTimeout);
  } finally {
    unawaited(channel.sink.close());
  }
}

/// Logs in with a username and a password and returns a long-lived token.
Future<String> maLogin(
  Uri base, {
  required String username,
  required String password,
  String deviceName = 'Puffer',
  ChannelFactory? connect,
}) async {
  final result = await _askOnce(base, 'auth/login', {
    'username': username,
    'password': password,
    'device_name': deviceName,
  }, connect);
  final token = result['access_token'] as String?;
  if (result['success'] != true || token == null) {
    throw MaException(
      401,
      result['error'] as String? ?? l10n.wrongUsernamePassword,
    );
  }
  return token;
}

/// Checks that Music Assistant is reachable at [base] and accepts [token], before the token is stored.
Future<void> maCheckToken(
  Uri base,
  String token, {
  String deviceName = 'Puffer',
  ChannelFactory? connect,
}) => _askOnce(base, 'auth', {
  'token': token,
  'device_name': deviceName,
}, connect);

/// What a sign-in that failed with [error] tells the person, for Music Assistant at the address [url].
String maSignInError(Object error, String url) => switch (error) {
  FormatException(:final message) => message,
  MaException(code: 20 || 21 || 23) => l10n.musicAssistantRejectedTokenCheck,
  MaException(:final message) => message,
  _ => l10n.cannotReachMusicAssistantCheck(url),
};

/// A connection to Music Assistant that authenticates with a token, reconnects after drops, and keeps the state of players and queues current from events.
class MusicAssistantClient {
  MusicAssistantClient(
    this.baseUrl,
    this.token, {
    ChannelFactory? connect,
    this.checkTimeout = const Duration(seconds: 5),
  }) : _connect = connect ?? WebSocketChannel.connect;

  final Uri baseUrl;
  final String token;
  final ChannelFactory _connect;

  /// How long [check] waits for Music Assistant to answer before it takes the connection for dead.
  final Duration checkTimeout;

  WebSocketChannel? _channel;
  int _nextId = 0;
  final _pending = <String, Completer<Object?>>{};
  final _partial = <String, List<Object?>>{};
  bool _closed = false;

  /// Set by [rest]: the connection stays down until [wake].
  bool _resting = false;
  int _attempt = 0;
  Timer? _retry;
  bool _connecting = false;

  /// How many screens wait for the connection, such as the open speaker sheet. While any does, a lost connection is retried every [eagerRetryDelay] instead of backing off.
  int _waiting = 0;
  static const eagerRetryDelay = Duration(seconds: 2);

  final _events = StreamController<MaEvent>.broadcast();
  final _statusController = StreamController<MaConnectionStatus>.broadcast();
  final _playersController =
      StreamController<Map<String, MaPlayer>>.broadcast();
  final _queuesController = StreamController<Map<String, MaQueue>>.broadcast();
  final _syncedController = StreamController<void>.broadcast();

  MaConnectionStatus status = MaConnectionStatus.disconnected;
  MaJson? serverInfo;
  Map<String, MaPlayer> players = const {};
  Map<String, MaQueue> queues = const {};

  Stream<MaEvent> get events => _events.stream;
  Stream<MaConnectionStatus> get statusStream => _statusController.stream;
  Stream<Map<String, MaPlayer>> get playersStream => _playersController.stream;
  Stream<Map<String, MaQueue>> get queuesStream => _queuesController.stream;

  /// Fires after each [refresh], when players and queues were loaded again in full, as after a reconnection. Events sent while the connection was down are lost, so whatever follows them, such as the items of a queue, loads again.
  Stream<void> get synced => _syncedController.stream;

  void _setStatus(MaConnectionStatus value) {
    status = value;
    _statusController.add(value);
  }

  /// A screen that needs Music Assistant opened: an attempt starts now unless one runs or the connection stands, and until [stopWaiting] retries come every [eagerRetryDelay].
  void startWaiting() {
    _waiting++;
    if (_closed || _connecting || status == MaConnectionStatus.connected) {
      return;
    }
    _retry?.cancel();
    _attempt = 0;
    unawaited(connect());
  }

  /// The screen of [startWaiting] closed; retries back off again.
  void stopWaiting() {
    if (_waiting > 0) _waiting--;
  }

  /// Drops the connection without retrying, so the events Music Assistant sends each second while a speaker plays stop waking the phone. [wake] connects again.
  Future<void> rest() async {
    if (_closed || _resting) return;
    _resting = true;
    _retry?.cancel();
    final channel = _channel;
    if (channel == null) return;
    _onClosed(channel);
    await channel.sink.close();
  }

  /// Connects again after [rest].
  void wake() {
    if (_closed || !_resting) return;
    _resting = false;
    _attempt = 0;
    unawaited(connect());
  }

  /// Makes sure the connection stands and the state is current, for when the app comes back to the screen or the network changes. A socket the system dropped while the app slept, or that a change of network cut, often reports nothing and looks open; so a standing connection reloads players and queues, and one that does not answer within [checkTimeout] is dropped and opened again. A client waiting out its backoff connects now. A resting client stays down.
  Future<void> check() =>
      _checking ??= _check().whenComplete(() => _checking = null);

  Future<void>? _checking;

  Future<void> _check() async {
    if (_closed || _resting || _connecting) return;
    final channel = _channel;
    if (channel == null || status != MaConnectionStatus.connected) {
      _retry?.cancel();
      _attempt = 0;
      return connect();
    }
    try {
      await refresh().timeout(checkTimeout);
    } on Object {
      if (_channel != channel || _closed) return;
      _onClosed(channel);
      unawaited(channel.sink.close());
      _retry?.cancel();
      _attempt = 0;
      await connect();
    }
  }

  Future<void> connect() async {
    if (_closed || _resting) return;
    _connecting = true;
    _setStatus(MaConnectionStatus.connecting);
    final channel = _connect(_wsUri(baseUrl));
    _channel = channel;
    final serverInfoReceived = Completer<void>();
    try {
      // An unreachable host can hold the socket open until the system gives up, minutes later.
      await channel.ready.timeout(const Duration(seconds: 10));
      channel.stream.listen(
        (raw) {
          final message = jsonDecode(raw as String) as MaJson;
          if (!serverInfoReceived.isCompleted &&
              message.containsKey('server_id')) {
            serverInfo = message;
            serverInfoReceived.complete();
            return;
          }
          _onMessage(message);
        },
        onDone: () => _onClosed(channel),
        onError: (Object _) => _onClosed(channel),
      );
      await serverInfoReceived.future.timeout(const Duration(seconds: 10));
      await command('auth', {'token': token, 'device_name': 'Puffer'});
      _attempt = 0;
      _connecting = false;
      _setStatus(MaConnectionStatus.connected);
      await refresh();
    } on MaException catch (e) {
      _connecting = false;
      if (e.code == 20 || e.code == 21 || e.code == 23) {
        _closed = true;
        _setStatus(MaConnectionStatus.unauthorized);
        await channel.sink.close();
        return;
      }
      _onClosed(channel);
    } on Object {
      _connecting = false;
      _onClosed(channel);
    }
  }

  /// Reloads all players and queues.
  Future<void> refresh() async {
    final playerList = await command('players/all') as List? ?? const [];
    players = {
      for (final p in playerList)
        (p as MaJson)['player_id'] as String: MaPlayer(p),
    };
    _playersController.add(players);
    final queueList = await command('player_queues/all') as List? ?? const [];
    queues = {
      for (final q in queueList)
        (q as MaJson)['queue_id'] as String: MaQueue(q),
    };
    _queuesController.add(queues);
    _syncedController.add(null);
  }

  void _onClosed(WebSocketChannel channel) {
    if (_channel != channel) return;
    _channel = null;
    for (final c in _pending.values) {
      if (!c.isCompleted) {
        c.completeError(MaException(0, l10n.connectionMusicAssistantLost));
      }
    }
    _pending.clear();
    _partial.clear();
    if (_closed) return;
    _setStatus(MaConnectionStatus.disconnected);
    if (_resting) return;
    final delay = maRetryDelay(_attempt++, waiting: _waiting > 0);
    _retry?.cancel();
    _retry = Timer(delay, connect);
  }

  void _onMessage(MaJson message) {
    if (message.containsKey('event')) {
      _onEvent(
        MaEvent(
          message['event'] as String,
          message['object_id'] as String?,
          message['data'],
        ),
      );
      return;
    }
    final id = message['message_id'] as String?;
    final completer = _pending[id];
    if (id == null || completer == null) return;
    if (message.containsKey('error_code')) {
      _pending.remove(id);
      _partial.remove(id);
      completer.completeError(
        MaException(
          message['error_code'] as int? ?? 0,
          message['details'] as String? ?? l10n.commandFailed,
        ),
      );
      return;
    }
    // Long lists arrive in several messages marked partial, followed by a final one.
    if (message['partial'] == true) {
      _partial
          .putIfAbsent(id, () => [])
          .addAll((message['result'] as List?) ?? const []);
      return;
    }
    _pending.remove(id);
    final earlier = _partial.remove(id);
    final result = message['result'];
    completer.complete(
      earlier == null ? result : [...earlier, ...?(result as List?)],
    );
  }

  void _onEvent(MaEvent event) {
    final data = event.data;
    switch (event.event) {
      case 'player_added' || 'player_updated' when data is MaJson:
        players = {...players, data['player_id'] as String: MaPlayer(data)};
        _playersController.add(players);
      case 'player_removed':
        players = {...players}..remove(event.objectId);
        _playersController.add(players);
      case 'queue_added' || 'queue_updated' when data is MaJson:
        queues = {...queues, data['queue_id'] as String: MaQueue(data)};
        _queuesController.add(queues);
      case 'queue_time_updated' when event.objectId != null && data is num:
        final queue = queues[event.objectId];
        if (queue != null) {
          queues = {
            ...queues,
            queue.id: MaQueue({
              ...queue.json,
              'elapsed_time': data,
              'elapsed_time_last_updated':
                  DateTime.now().millisecondsSinceEpoch / 1000,
            }),
          };
          _queuesController.add(queues);
        }
    }
    _events.add(event);
  }

  /// Sets the volume of [player] from 0 to 100: of every member when it leads a group, unless [alone], which sets that of the player itself. A volume above 0 unmutes the players it sets, since a muted player would otherwise stay silent at the new volume.
  Future<void> setVolume(
    MaPlayer player,
    int volume, {
    bool alone = false,
  }) async {
    final group = player.isGroup && !alone;
    await command(
      group ? 'players/cmd/group_volume' : 'players/cmd/volume_set',
      {'player_id': player.id, 'volume_level': volume},
    );
    if (volume <= 0) return;
    final targets = [
      player,
      if (group)
        for (final id in player.groupMembers)
          if (id != player.id) ?players[id],
    ];
    await Future.wait([
      for (final p in targets)
        if (p.muted)
          command('players/cmd/volume_mute', {
            'player_id': p.id,
            'muted': false,
          }),
    ]);
  }

  /// Pauses [player] while it plays and resumes it otherwise, whichever device chose what it plays. With its [queue], the queue toggles, which also resumes a player that went idle with the queue loaded.
  Future<void> playPause(MaPlayer player, [MaQueue? queue]) => queue == null
      ? command('players/cmd/play_pause', {'player_id': player.id})
      : command('player_queues/play_pause', {'queue_id': queue.id});

  /// Sends a command. Loading media into a queue makes Music Assistant resolve every item first, so it answers late.
  Future<Object?> command(String command, [MaJson args = const {}]) {
    final timeout = command == 'player_queues/play_media'
        ? const Duration(minutes: 2)
        : const Duration(seconds: 30);
    final channel = _channel;
    if (channel == null) {
      return Future.error(MaException(0, l10n.notConnectedMusicAssistant));
    }
    final id = '${++_nextId}';
    final completer = Completer<Object?>();
    _pending[id] = completer;
    channel.sink.add(
      jsonEncode({'message_id': id, 'command': command, 'args': args}),
    );
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        throw MaException(0, '$command timed out');
      },
    );
  }

  Future<List<MaProvider>> musicProviders() async {
    final list =
        await command('providers', {'provider_type': 'music'}) as List? ??
        const [];
    return [for (final p in list) MaProvider(p as MaJson)];
  }

  Future<List<MaQueueItem>> queueItems(
    String queueId, {
    int limit = 500,
    int offset = 0,
  }) async {
    final list =
        await command('player_queues/items', {
          'queue_id': queueId,
          'limit': limit,
          'offset': offset,
        }) as List? ??
        const [];
    return [for (final i in list) MaQueueItem(i as MaJson)];
  }

  Future<void> close() async {
    _closed = true;
    _retry?.cancel();
    await _channel?.sink.close();
    _channel = null;
    await _events.close();
    await _statusController.close();
    await _playersController.close();
    await _queuesController.close();
    await _syncedController.close();
  }
}
