import 'dart:async';
import 'dart:io';

import 'dart:convert';

import 'package:drift/drift.dart' show Value;

import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/data/db/database.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/downloads/download_manager.dart';
import 'package:puffer/downloads/download_settings.dart';
import 'package:puffer/downloads/library_folder.dart';
import 'package:puffer/downloads/transfer_backend.dart';

class FakeBackend implements TransferBackend {
  final controller = StreamController<TransferUpdate>.broadcast();
  final enqueued = <String>[];
  final cancelled = <String>[];

  @override
  Stream<TransferUpdate> get updates => controller.stream;

  @override
  Future<void> start() async {}

  @override
  Future<void> enqueue({
    required String id,
    required Uri url,
    required String directory,
    required String filename,
    bool absolute = false,
    int? expectedBytes,
  }) async {
    enqueued.add(id);
    targets[id] = absolute ? '$directory/$filename' : filename;
  }

  /// Where each transfer was told to write: an absolute path in a library folder, the file name otherwise.
  final targets = <String, String>{};

  @override
  Future<void> cancel(String id) async => cancelled.add(id);

  @override
  Future<void> setMaxConcurrent(int count) async {}
}

Track track(String id) => Track({'id': id, 'title': id, 'suffix': 'flac'});

void main() {
  late AppDatabase db;
  late FakeBackend backend;
  late DownloadManager manager;
  late Directory dir;
  late Map<(PinKind, String), List<Track>> library;
  var settings = const DownloadSettings();

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    backend = FakeBackend();
    dir = await Directory.systemTemp.createTemp('downloads_test');
    settings = const DownloadSettings();
    library = {
      (PinKind.album, 'album1'): [track('t1'), track('t2')],
      (PinKind.playlist, 'pl1'): [track('t2'), track('t3')],
      (PinKind.track, 't1'): [track('t1')],
    };
    manager = DownloadManager(
      db: db,
      backend: backend,
      resolve: (kind, id) async => library[(kind, id)]!,
      urlFor: (t, q) async =>
          (url: Uri.parse('http://server/${t.id}'), extension: t.suffix),
      settings: () => settings,
    );
    await manager.start();
  });

  tearDown(() async {
    await manager.dispose();
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<void> complete(String id, {int bytes = 100}) async {
    final file = File('${dir.path}/$id')
      ..writeAsBytesSync(List.filled(bytes, 0));
    backend.controller.add(
      TransferUpdate(id, status: FileStatus.complete, path: file.path),
    );
    // The update reads the file from disk, which can outlast a fixed number of event-loop turns on a slow machine.
    await pumpEventQueue();
    await manager.settled;
  }

  Future<Set<String>> fileIds() async => {
    for (final f in await db.select(db.trackFiles).get()) f.trackId,
  };

  test('pinning an album downloads its tracks', () async {
    await manager.pin(PinKind.album, 'album1');
    expect(backend.enqueued, ['t1', 't2']);
    expect(await fileIds(), {'t1', 't2'});
  });

  test('removing an album keeps tracks a downloaded playlist holds', () async {
    await manager.pin(PinKind.album, 'album1');
    await manager.pin(PinKind.playlist, 'pl1');
    expect(backend.enqueued, ['t1', 't2', 't3']);

    await manager.unpin(PinKind.album, 'album1');
    expect(await fileIds(), {'t2', 't3'});
    expect(backend.cancelled, ['t1']);
  });

  test('a downloaded playlist follows changes on sync', () async {
    await manager.pin(PinKind.playlist, 'pl1');
    library[(PinKind.playlist, 'pl1')] = [track('t3'), track('t4')];

    await manager.syncPins();
    expect(await fileIds(), {'t3', 't4'});
  });

  test(
    'a sync counts the downloads it could not check, and keeps their files',
    () async {
      await manager.pin(PinKind.album, 'album1');
      await manager.pin(PinKind.playlist, 'pl1');
      // The playlist is gone from the server, or the server does not answer.
      library.remove((PinKind.playlist, 'pl1'));
      expect(await manager.syncPins(), 1);
      expect(await fileIds(), {'t1', 't2', 't3'});
    },
  );

  test('automatic downloads do not take over a pin the person made', () async {
    await manager.pin(PinKind.track, 't1');
    await manager.syncAutomatic(
      Starred(artists: const [], albums: const [], tracks: [track('t1')]),
    );
    final pin = await db.select(db.pins).getSingle();
    expect(pin.automatic, isFalse);

    await manager.syncAutomatic(
      const Starred(artists: [], albums: [], tracks: []),
    );
    expect(await fileIds(), {'t1'});
  });

  test('unstarring an item releases its automatic pin', () async {
    await manager.syncAutomatic(
      Starred(artists: const [], albums: const [], tracks: [track('t1')]),
    );
    expect(await fileIds(), {'t1'});

    await manager.syncAutomatic(
      const Starred(artists: [], albums: [], tracks: []),
    );
    expect(await fileIds(), isEmpty);
  });

  test('pin state aggregates track progress', () async {
    await manager.pin(PinKind.album, 'album1');
    expect(
      await manager.watchPin(PinKind.album, 'album1').first,
      isA<PinState>().having((s) => s.isDownloading, 'downloading', isTrue),
    );

    await complete('t1');
    await complete('t2');
    final state = await manager.watchPin(PinKind.album, 'album1').first;
    expect(state.isComplete, isTrue);
    expect(state.total, 2);
  });

  test('a download whose tracks cannot be listed pins nothing', () async {
    await expectLater(
      manager.pin(PinKind.album, 'unknown'),
      throwsA(isA<TypeError>()),
    );
    expect(
      await manager.watchPin(PinKind.album, 'unknown').first,
      PinState.none,
    );
  });

  test('a file deleted outside Puffer streams, and the next sync downloads '
      'it again', () async {
    await manager.pin(PinKind.album, 'album1');
    await complete('t1');
    await complete('t2');
    await File('${dir.path}/t1').delete();
    expect(await manager.localPath('t1'), isNull);
    expect(await manager.localPath('t2'), '${dir.path}/t2');

    backend.enqueued.clear();
    await manager.syncPins();
    expect(backend.enqueued, ['t1']);
    final t1 = await (db.select(
      db.trackFiles,
    )..where((t) => t.trackId.equals('t1'))).getSingle();
    expect(t1.status, FileStatus.queued);
    expect(t1.path, isNull);
  });

  test('files in a folder that is gone are left as they are, as on a drive '
      'that is not mounted', () async {
    await manager.pin(PinKind.album, 'album1');
    await complete('t1');
    await (db.update(db.trackFiles)..where((t) => t.trackId.equals('t1')))
        .write(TrackFilesCompanion(path: Value('${dir.path}/gone/t1')));
    expect(await manager.verifyFiles(), 0);
    final t1 = await (db.select(
      db.trackFiles,
    )..where((t) => t.trackId.equals('t1'))).getSingle();
    expect(t1.status, FileStatus.complete);
  });

  test('a pin that fails to sync does not stop the others', () async {
    await manager.pin(PinKind.album, 'album1');
    await manager.pin(PinKind.playlist, 'pl1');
    library.remove((PinKind.album, 'album1'));
    library[(PinKind.playlist, 'pl1')] = [track('t3'), track('t4')];

    await manager.syncPins();
    expect(backend.enqueued, contains('t4'));
    expect(await fileIds(), containsAll(['t1', 't2']));
  });

  test('a pinned playlist without tracks is complete', () async {
    library[(PinKind.playlist, 'empty')] = [];
    await manager.pin(PinKind.playlist, 'empty');
    final state = await manager.watchPin(PinKind.playlist, 'empty').first;
    expect(state.isComplete, isTrue);
    expect(state.isDownloading, isFalse);
  });

  test('a pin shows as downloading while its tracks are listed', () async {
    final listed = Completer<List<Track>>();
    await manager.dispose();
    manager = DownloadManager(
      db: db,
      backend: backend,
      resolve: (kind, id) => listed.future,
      urlFor: (t, q) async =>
          (url: Uri.parse('http://server/${t.id}'), extension: t.suffix),
      settings: () => settings,
    );
    final states = <PinState>[];
    final subscription = manager
        .watchPin(PinKind.playlist, 'slow')
        .listen(states.add);
    final pinning = manager.pin(PinKind.playlist, 'slow');
    await pumpEventQueue();
    expect(states.last.isDownloading, isTrue);

    listed.complete([]);
    await pinning;
    await pumpEventQueue();
    expect(states.last.isComplete, isTrue);
    await subscription.cancel();
  });

  test('optimize storage evicts only files held by automatic pins', () async {
    settings = const DownloadSettings(
      optimizeStorage: true,
      storageLimitBytes: 150,
    );
    await manager.pin(PinKind.album, 'album1');
    library[(PinKind.track, 't3')] = [track('t3')];
    await manager.syncAutomatic(
      Starred(artists: const [], albums: const [], tracks: [track('t3')]),
    );

    await complete('t1');
    await complete('t2');
    await complete('t3');

    final files = {
      for (final f in await db.select(db.trackFiles).get()) f.trackId: f.status,
    };
    expect(files, {
      't1': FileStatus.complete,
      't2': FileStatus.complete,
      't3': FileStatus.evicted,
    });
  });

  Future<double> progressOf(String id) async => (await (db.select(
    db.trackFiles,
  )..where((t) => t.trackId.equals(id))).getSingle()).progress;

  Future<void> tick(String id, double progress) async {
    backend.controller.add(TransferUpdate(id, progress: progress));
    await pumpEventQueue();
    await manager.settled;
  }

  test('progress ticks are written at most once a second or per 5 %', () async {
    await manager.pin(PinKind.album, 'album1');
    // Small steps in quick succession: only the first is written.
    for (final p in [0.10, 0.11, 0.12, 0.13]) {
      await tick('t1', p);
    }
    expect(await progressOf('t1'), 0.10);
    // A step of 5 % or more is written at once.
    await tick('t1', 0.16);
    expect(await progressOf('t1'), 0.16);
    // A change of status is always written.
    backend.controller.add(
      const TransferUpdate('t1', status: FileStatus.paused, progress: 0.17),
    );
    await pumpEventQueue();
    await manager.settled;
    expect(await progressOf('t1'), 0.17);
  });

  test(
    'the state of a pin is not repeated when another file changes',
    () async {
      await manager.pin(PinKind.album, 'album1');
      await manager.pin(PinKind.playlist, 'pl1');
      final states = <PinState>[];
      final sub = manager.watchPin(PinKind.album, 'album1').listen(states.add);
      await pumpEventQueue();
      final before = states.length;
      // t3 belongs to the playlist only.
      await tick('t3', 0.5);
      await pumpEventQueue();
      expect(states.length, before);
      await tick('t1', 0.5);
      await pumpEventQueue();
      expect(states.length, before + 1);
      await sub.cancel();
    },
  );

  test(
    'transfers list downloading files first and leave out complete ones',
    () async {
      await manager.pin(PinKind.album, 'album1');
      await manager.pin(PinKind.playlist, 'pl1');
      await complete('t1');
      backend.controller.add(
        const TransferUpdate(
          't3',
          status: FileStatus.downloading,
          progress: 0.5,
        ),
      );
      await pumpEventQueue();
      final transfers = await manager.watchTransfers().first;
      expect(transfers.map((f) => f.trackId), ['t3', 't2']);
      expect(transfers.first.progress, 0.5);
    },
  );

  test('held downloads stay queued until released', () async {
    for (final id in ['t1', 't2']) {
      await db
          .into(db.cachedItems)
          .insert(
            CachedItemsCompanion.insert(
              kind: 'track',
              id: id,
              json: '{"id": "$id", "title": "$id", "suffix": "flac"}',
              updatedAt: DateTime(2026),
            ),
          );
    }
    await manager.setHeld(true);
    await manager.pin(PinKind.album, 'album1');
    expect(backend.enqueued, isEmpty);
    expect((await manager.watchTransfers().first).map((f) => f.status), [
      FileStatus.queued,
      FileStatus.queued,
    ]);

    await manager.setHeld(false);
    expect(backend.enqueued, unorderedEquals(['t1', 't2']));
  });

  test('holding cancels transfers in progress and queues them again', () async {
    await manager.pin(PinKind.album, 'album1');
    backend.controller.add(
      const TransferUpdate('t1', status: FileStatus.downloading, progress: 0.5),
    );
    await pumpEventQueue();
    await manager.setHeld(true);
    expect(backend.cancelled, containsAll(['t1', 't2']));
    final t1 = await manager.watchTrack('t1').first;
    expect(t1!.status, FileStatus.queued);
    expect(t1.progress, 0);
  });

  test('remove all deletes every pin and file', () async {
    await manager.pin(PinKind.album, 'album1');
    await complete('t1');
    await manager.removeAll();
    expect(await fileIds(), isEmpty);
    expect(await db.select(db.pins).get(), isEmpty);
    expect(File('${dir.path}/t1').existsSync(), isFalse);
  });

  group('library folder', () {
    late String root;
    late String private;
    late DownloadManager inFolder;
    final songs = {
      't1': const Track({
        'id': 't1',
        'title': 'One',
        'artist': 'X',
        'album': 'A',
        'track': 1,
        'duration': 100,
        'suffix': 'flac',
      }),
      't2': const Track({
        'id': 't2',
        'title': 'Two',
        'artist': 'X',
        'album': 'A',
        'track': 2,
        'suffix': 'flac',
      }),
      // The same name as t1, from another server entry.
      't3': const Track({
        'id': 't3',
        'title': 'One',
        'artist': 'X',
        'album': 'A',
        'track': 1,
        'suffix': 'flac',
      }),
    };

    setUp(() async {
      root = p.join(dir.path, 'Music');
      private = p.join(dir.path, 'support');
      for (final t in songs.values) {
        await db
            .into(db.cachedItems)
            .insert(
              CachedItemsCompanion.insert(
                kind: 'track',
                id: t.id,
                json: jsonEncode(t.json),
                updatedAt: DateTime.now(),
              ),
            );
      }
      library = {
        (PinKind.album, 'A'): [songs['t1']!, songs['t2']!],
        (PinKind.playlist, 'pl'): [songs['t2']!, songs['t1']!],
        (PinKind.track, 't3'): [songs['t3']!],
      };
      await manager.dispose();
      inFolder = manager = DownloadManager(
        db: db,
        backend: backend,
        resolve: (kind, id) async => library[(kind, id)]!,
        urlFor: (t, q) async =>
            (url: Uri.parse('http://server/${t.id}'), extension: t.suffix),
        settings: () => settings,
        folder: root,
        privateRoot: private,
        cachedPlaylist: (id) async => Playlist({
          'id': id,
          'name': 'Road trip',
          'entry': [for (final t in library[(PinKind.playlist, id)]!) t.json],
        }),
      );
      await manager.start();
    });

    /// Writes the file where the transfer was told to, as the downloader does.
    Future<void> land(String id) async {
      final target = backend.targets[id]!;
      await File(target).create(recursive: true);
      await File(target).writeAsBytes(List.filled(10, 0));
      backend.controller.add(
        TransferUpdate(id, status: FileStatus.complete, path: target),
      );
      await pumpEventQueue();
      await inFolder.settled;
    }

    String at(String relative) => p.joinAll([root, ...relative.split('/')]);

    test('downloads land as Artist/Album/01 Title, with the playlist files '
        'beside them', () async {
      await inFolder.pin(PinKind.album, 'A');
      await inFolder.pin(PinKind.playlist, 'pl');
      expect(backend.targets['t1'], at('Music/X/A/01 One.flac'));
      expect(backend.targets['t2'], at('Music/X/A/02 Two.flac'));
      await land('t1');
      await land('t2');
      expect(await inFolder.localPath('t1'), at('Music/X/A/01 One.flac'));

      await inFolder.writePlaylists();
      expect(
        await File(at('Playlists/Road trip.m3u8')).readAsString(),
        '#EXTM3U\n#PLAYLIST:Road trip\n'
        '#EXTINF:0,X - Two\n${at('Music/X/A/02 Two.flac')}\n'
        '#EXTINF:100,X - One\n${at('Music/X/A/01 One.flac')}\n',
      );
      expect(await File(at(itunesLibraryFile)).exists(), isTrue);
    });

    test('a second song with the same name gets a number, and removing it '
        'leaves the first', () async {
      await inFolder.pin(PinKind.album, 'A');
      await land('t1');
      await inFolder.pin(PinKind.track, 't3');
      expect(backend.targets['t3'], at('Music/X/A/01 One (2).flac'));
      await land('t3');

      await inFolder.unpin(PinKind.track, 't3');
      expect(await File(at('Music/X/A/01 One (2).flac')).exists(), isFalse);
      expect(await File(at('Music/X/A/01 One.flac')).exists(), isTrue);
    });

    test('an album folder deleted outside Puffer is downloaded again, but '
        'not while the library folder itself is missing', () async {
      await inFolder.pin(PinKind.album, 'A');
      await land('t1');
      await land('t2');
      final rootGone = Directory('$root.away');
      await Directory(root).rename(rootGone.path);
      expect(await inFolder.verifyFiles(), 0);
      await rootGone.rename(root);

      await Directory(at('Music/X/A')).delete(recursive: true);
      backend.enqueued.clear();
      await inFolder.syncPins();
      expect(backend.enqueued, ['t1', 't2']);
      expect(backend.targets['t1'], at('Music/X/A/01 One.flac'));
    });

    test('removing the last song of an album removes its folders', () async {
      await inFolder.pin(PinKind.album, 'A');
      await land('t1');
      await land('t2');
      await inFolder.unpin(PinKind.album, 'A');
      expect(await Directory(at('Music/X')).exists(), isFalse);
      expect(await Directory(root).exists(), isTrue);
    });

    test(
      'turning the folder off moves the songs back to the private store and '
      'removes the playlist files; turning it on moves them out again',
      () async {
        await inFolder.pin(PinKind.playlist, 'pl');
        await land('t1');
        await land('t2');
        await inFolder.writePlaylists();

        await inFolder.moveTo(null);
        expect(inFolder.folder, isNull);
        expect(
          await inFolder.localPath('t1'),
          p.join(private, 'music', 't1.flac'),
        );
        expect(
          await File(p.join(private, 'music', 't1.flac')).exists(),
          isTrue,
        );
        expect(await File(at('Playlists/Road trip.m3u8')).exists(), isFalse);
        expect(await File(at(itunesLibraryFile)).exists(), isFalse);
        expect(await Directory(at('Music/X')).exists(), isFalse);

        final other = p.join(dir.path, 'Elsewhere');
        await inFolder.moveTo(other);
        expect(
          await inFolder.localPath('t2'),
          p.join(other, 'Music', 'X', 'A', '02 Two.flac'),
        );
        expect(
          await File(p.join(other, 'Playlists', 'Road trip.m3u8')).exists(),
          isTrue,
        );
      },
    );

    test('a transfer in progress starts again in the new folder', () async {
      await inFolder.pin(PinKind.album, 'A');
      backend.enqueued.clear();
      final other = p.join(dir.path, 'Elsewhere');
      await inFolder.moveTo(other);
      expect(backend.enqueued, containsAll(['t1', 't2']));
      expect(
        backend.targets['t1'],
        p.join(other, 'Music', 'X', 'A', '01 One.flac'),
      );
    });

    test('paths follow a container that moved', () async {
      await inFolder.pin(PinKind.album, 'A');
      await land('t1');
      await inFolder.rebase(root, '/new/container/Music');
      final t1 = await (db.select(
        db.trackFiles,
      )..where((t) => t.trackId.equals('t1'))).getSingle();
      expect(
        t1.path,
        p.join('/new/container/Music', 'Music', 'X', 'A', '01 One.flac'),
      );
    });

    test('a folder written by an earlier version moves to the current '
        'layout, leaving songs without metadata', () async {
      await inFolder.pin(PinKind.album, 'A');
      await inFolder.pin(PinKind.track, 't3');
      // As an earlier version left them: no Music folder.
      for (final (id, old) in [
        ('t1', at('X/A/01 One.flac')),
        ('t3', at('X/A/01 One (2).flac')),
      ]) {
        await File(old).create(recursive: true);
        await (db.update(
          db.trackFiles,
        )..where((t) => t.trackId.equals(id))).write(
          TrackFilesCompanion(
            status: const Value(FileStatus.complete),
            path: Value(old),
          ),
        );
      }
      await (db.delete(db.cachedItems)..where((t) => t.id.equals('t3'))).go();

      await inFolder.relayout();
      expect(await inFolder.localPath('t1'), at('Music/X/A/01 One.flac'));
      expect(await File(at('Music/X/A/01 One.flac')).exists(), isTrue);
      expect(await inFolder.localPath('t3'), at('X/A/01 One (2).flac'));
    });
  });
}
