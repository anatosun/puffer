// Music Assistant objects, wrapping the server JSON with typed getters. Field names follow music_assistant_models.

typedef MaJson = Map<String, dynamic>;

enum MaPlaybackState { idle, paused, playing, unknown }

enum MaRepeatMode { off, one, all }

MaPlaybackState _state(Object? value) =>
    MaPlaybackState.values.asNameMap()[value] ?? MaPlaybackState.unknown;

class MaPlayer {
  const MaPlayer(this.json);

  final MaJson json;

  String get id => json['player_id'] as String;
  String get name => json['name'] as String? ?? id;
  bool get available => json['available'] as bool? ?? false;
  bool get enabled => json['enabled'] as bool? ?? true;
  bool get hidden => json['hide_in_ui'] as bool? ?? false;

  /// Belongs to a single client, such as a web browser, and is not offered as a playback target.
  bool get private => json['private'] as bool? ?? false;

  /// An ID from the shared Music Assistant icon set, such as `speaker`, `sonos` or `kitchen`.
  String get icon => json['icon'] as String? ?? 'speaker';
  String? get type => json['type'] as String?;
  MaPlaybackState get state => _state(json['playback_state']);
  int? get volume => json['volume_level'] as int?;
  bool get muted => json['volume_muted'] as bool? ?? false;

  /// The average volume of the members of a group, or the volume of a player on its own. Null when no member has volume control.
  int? get groupVolume => json['group_volume'] as int?;

  /// The volume a slider shows for this player: the group volume while it leads a group.
  int? get sliderVolume => isGroup ? groupVolume ?? volume : volume;

  /// The volume a slider shows: 0 while the player is muted, else [sliderVolume], or [volume] when [alone].
  int? shownVolume({bool alone = false}) {
    final level = alone ? volume : sliderVolume;
    return level != null && muted ? 0 : level;
  }

  String? get syncedTo => json['synced_to'] as String?;
  String? get activeGroup => json['active_group'] as String?;
  List<String> get groupMembers => [
    ...?(json['group_members'] as List?)?.cast<String>(),
  ];
  bool get isGroup => type == 'group' || groupMembers.length > 1;

  /// Players this player can be grouped with.
  Set<String> get canGroupWith => {
    ...?(json['can_group_with'] as List?)?.cast<String>(),
  };

  /// The domain of the provider of the player, such as `airplay`, `chromecast` or `sendspin`. Music Assistant names a provider instance after its domain, followed by `--` and a suffix when there are several.
  String? get providerDomain =>
      (json['provider'] as String?)?.split('--').first;

  /// Shown and able to play, whether or not it follows another player.
  bool get usable => available && enabled && !hidden && !private;

  /// Whether this player plays through the Sendspin client [clientId]: it is that client's own player, or a player that lists it among its output protocols, as Music Assistant does when it merges the protocols of one device into a single player.
  bool isBackedBy(String clientId) {
    if (id == clientId) return true;
    for (final p in (json['output_protocols'] as List?) ?? const []) {
      if (p is Map && p['output_protocol_id'] == clientId) return true;
    }
    return false;
  }

  /// Players a person can pick as output: available, enabled, shown, and not a member following another player.
  bool get selectable => usable && syncedTo == null;
}

class MaImage {
  const MaImage(this.json);

  final MaJson json;

  String get path => json['path'] as String;
  String get provider => json['provider'] as String? ?? 'builtin';
  bool get remotelyAccessible => json['remotely_accessible'] as bool? ?? false;

  /// The id under which the image proxy of Music Assistant serves the image.
  String? get proxyId => json['proxy_id'] as String?;

  /// A URL for the image: through the image proxy of Music Assistant when it sent a proxy id, otherwise the path itself when the server says it is reachable. [size] must be one the proxy accepts (80, 160, 256, 512 or 1024).
  Uri? url(Uri serverBase, {int size = 512}) {
    final id = proxyId;
    if (id != null) {
      return serverBase.replace(
        path: '${serverBase.path}/imageproxy/$id',
        queryParameters: {'size': '$size'},
      );
    }
    return remotelyAccessible ? Uri.tryParse(path) : null;
  }
}

class MaQueueItem {
  const MaQueueItem(this.json);

  final MaJson json;

  String get id => json['queue_item_id'] as String;
  String get name => json['name'] as String? ?? '';
  Duration get duration =>
      Duration(seconds: (json['duration'] as num?)?.round() ?? 0);
  MaJson? get mediaItem => json['media_item'] as MaJson?;
  MaImage? get image =>
      json['image'] == null ? null : MaImage(json['image'] as MaJson);

  String get title => mediaItem?['name'] as String? ?? name;
  String? get artist {
    final artists = mediaItem?['artists'] as List?;
    if (artists == null || artists.isEmpty) return null;
    return artists
        .map((a) => (a as MaJson)['name'])
        .whereType<String>()
        .join(', ');
  }

  String? get album => (mediaItem?['album'] as MaJson?)?['name'] as String?;

  /// How Music Assistant streams the item, once it has started it: Music Assistant fills this in for the item that plays and those played before.
  MaStreamDetails? get streamDetails => switch (json['streamdetails']) {
    final MaJson d => MaStreamDetails(d),
    _ => null,
  };

  /// The ID of the track at the given provider instance, from the provider mappings of the media item.
  String? itemIdAt(String providerInstance) {
    for (final m in (mediaItem?['provider_mappings'] as List?) ?? const []) {
      final mapping = m as MaJson;
      if (mapping['provider_instance'] == providerInstance) {
        return mapping['item_id'] as String?;
      }
    }
    return null;
  }

  /// The Subsonic track ID of an item sent as a Subsonic `stream` URL, read from the `id` parameter of that URL.
  String? get streamId {
    final candidates = [
      mediaItem?['uri'],
      for (final m in (mediaItem?['provider_mappings'] as List?) ?? const [])
        (m as MaJson)['item_id'],
    ];
    for (final candidate in candidates.whereType<String>()) {
      final uri = Uri.tryParse(candidate);
      if (uri == null || !uri.path.contains('/rest/stream')) continue;
      final id = uri.queryParameters['id'];
      if (id != null && id.isNotEmpty) return id;
    }
    return null;
  }
}

class MaQueue {
  const MaQueue(this.json);

  final MaJson json;

  String get id => json['queue_id'] as String;
  bool get active => json['active'] as bool? ?? false;
  MaPlaybackState get state => _state(json['state']);
  int? get currentIndex => json['current_index'] as int?;
  int get itemCount => json['items'] as int? ?? 0;
  bool get shuffle => json['shuffle_enabled'] as bool? ?? false;

  /// Whether Music Assistant adds similar songs when the queue runs out; older servers call it Don't Stop the Music.
  bool get autoplay =>
      json['autoplay_enabled'] as bool? ??
      json['dont_stop_the_music_enabled'] as bool? ??
      false;
  MaRepeatMode get repeat =>
      MaRepeatMode.values.asNameMap()[json['repeat_mode']] ?? MaRepeatMode.off;
  MaQueueItem? get currentItem => json['current_item'] == null
      ? null
      : MaQueueItem(json['current_item'] as MaJson);
  double get elapsed => (json['elapsed_time'] as num?)?.toDouble() ?? 0;

  /// UTC timestamp in seconds of [elapsed].
  double get elapsedUpdatedAt =>
      (json['elapsed_time_last_updated'] as num?)?.toDouble() ?? 0;

  /// The position now, advanced from [elapsed] while playing.
  Duration position(DateTime now) {
    var seconds = elapsed;
    if (state == MaPlaybackState.playing && elapsedUpdatedAt > 0) {
      seconds += now.millisecondsSinceEpoch / 1000 - elapsedUpdatedAt;
    }
    return Duration(milliseconds: (seconds * 1000).round().clamp(0, 1 << 40));
  }
}

class MaProvider {
  const MaProvider(this.json);

  final MaJson json;

  String get instanceId => json['instance_id'] as String;
  String get domain => json['domain'] as String;
  String get name => json['name'] as String? ?? instanceId;
  bool get available => json['available'] as bool? ?? false;
}

/// An audio format as Music Assistant describes it.
class MaAudioFormat {
  const MaAudioFormat(this.json);

  final MaJson json;

  /// The container or codec, such as `flac`, `mp3` or `pcm_s16le`.
  String? get contentType => json['content_type'] as String?;
  int? get sampleRate => (json['sample_rate'] as num?)?.toInt();
  int? get bitDepth => (json['bit_depth'] as num?)?.toInt();
  int? get channels => (json['channels'] as num?)?.toInt();

  /// The bit rate in kbit/s, for lossy formats.
  int? get bitRate => (json['bit_rate'] as num?)?.toInt();
}

/// What a player does to the audio before it plays it: an equaliser and gains, set per player in Music Assistant.
class MaDspDetails {
  const MaDspDetails(this.json);

  final MaJson json;

  /// `enabled`, `disabled`, or `disabled_by_unsupported_group` when the player plays in a group that cannot apply it.
  String? get state => json['state'] as String?;
  bool get enabled => state == 'enabled';
  double get inputGain => (json['input_gain'] as num?)?.toDouble() ?? 0;
  double get outputGain => (json['output_gain'] as num?)?.toDouble() ?? 0;

  /// The types of the filters turned on, such as `parametric_eq` or `tone_control`.
  List<String> get filters => [
    for (final f in (json['filters'] as List?) ?? const [])
      if (f is MaJson && f['enabled'] != false && f['type'] is String)
        f['type'] as String,
  ];

  /// The format the player receives.
  MaAudioFormat? get outputFormat => switch (json['output_format']) {
    final MaJson f => MaAudioFormat(f),
    _ => null,
  };
}

/// How Music Assistant streams a queue item: the format it reads, the loudness it measured and the gain it applies, and the DSP of each player.
class MaStreamDetails {
  const MaStreamDetails(this.json);

  final MaJson json;

  /// The format Music Assistant reads from the provider.
  MaAudioFormat? get audioFormat => switch (json['audio_format']) {
    final MaJson f => MaAudioFormat(f),
    _ => null,
  };

  /// The integrated loudness of the song, in LUFS, as Music Assistant measured it.
  double? get loudness => (json['loudness'] as num?)?.toDouble();

  /// The integrated loudness of the album, in LUFS.
  double? get albumLoudness => (json['loudness_album'] as num?)?.toDouble();
  bool get prefersAlbumLoudness =>
      json['prefer_album_loudness'] as bool? ?? false;

  /// The loudness the normalisation aims at, in LUFS.
  double? get targetLoudness => (json['target_loudness'] as num?)?.toDouble();

  /// `disabled`, `dynamic`, `measurement_only`, `fixed_gain`, `fallback_fixed_gain` or `fallback_dynamic`.
  String? get normalizationMode => json['volume_normalization_mode'] as String?;

  /// The DSP of [playerId], or null when Music Assistant reports none.
  MaDspDetails? dspFor(String playerId) => switch (json['dsp']) {
    final MaJson all => switch (all[playerId]) {
      final MaJson d => MaDspDetails(d),
      _ => null,
    },
    _ => null,
  };
}
