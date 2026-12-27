import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:omega_school_app/core/storage/local_cache.dart';
import 'package:omega_school_app/core/sync/sync_engine.dart';

class _Transport extends OmegaApiClient {
  _Transport() : super(baseUrl: 'https://school.invalid');
  List<Map<String, dynamic>> replies = [];
  Map<String, dynamic> page = {};
  @override
  Future<Map<String, dynamic>> syncCommands(
          {required String deviceId,
          required List<Map<String, dynamic>> commands}) async =>
      {'results': replies};
  @override
  Future<Map<String, dynamic>> syncChanges(
          {required int cursor, String? scopeHash}) async =>
      page;
}

class _Disk implements CachePersistenceBackend {
  final blocker = Completer<void>();
  int writes = 0;
  String? value;
  @override
  Future<String?> readRaw(String key) async => value;
  @override
  Future<void> deleteKey(String key) async {
    value = null;
  }

  @override
  Future<void> writeRaw(String key, String data) async {
    writes++;
    if (writes == 1) await blocker.future;
    value = data;
  }
}

void main() {
  PendingSyncCommand command(String id) => PendingSyncCommand(
      clientCommandId: id, commandType: 'AttendanceBatch', payload: {});
  for (final invalid in ['missing', 'duplicate', 'unknown', 'foreign']) {
    test('Preserve whole pending batch on $invalid acknowledgement', () async {
      final cache = LocalOfflineCache()
        ..enqueue(command('a'))
        ..enqueue(command('b'));
      final api = _Transport()
        ..replies = [
          {'clientCommandId': 'a', 'status': 'Accepted'},
          if (invalid != 'missing')
            {
              'clientCommandId': invalid == 'duplicate'
                  ? 'a'
                  : invalid == 'foreign'
                      ? 'z'
                      : 'b',
              'status': invalid == 'unknown' ? 'Unknown' : 'Accepted'
            },
        ];
      await expectLater(
          SyncEngine(cache: cache, api: api).runSync('d'), throwsStateError);
      expect(cache.commands.map((c) => c.clientCommandId), ['a', 'b']);
      expect(cache.conflictCount, 0);
    });
  }
  test('No cursor regression or stalled paging', () async {
    final cache = LocalOfflineCache()
      ..lastCursor = 5
      ..scopeHash = 'original';
    for (final next in [4, 5]) {
      final api = _Transport()
        ..page = {
          'cursor': next,
          'changes': [],
          'scopeHash': 'other',
          'hasMore': true
        };
      await expectLater(
          SyncEngine(cache: cache, api: api).runSync('d'), throwsStateError);
      expect(cache.lastCursor, 5);
      expect(cache.scopeHash, 'original');
    }
  });
  test('Logout is ordered after all draft writes', () async {
    final disk = _Disk();
    final cache = LocalOfflineCache(persistence: disk)..enqueue(command('a'));
    final first = cache.saveToPersistence();
    cache.enqueue(command('b'));
    final second = cache.saveToPersistence();
    final logout = cache.clearAllAndPersist();
    await Future<void>.delayed(Duration.zero);
    expect(disk.writes, 1);
    disk.blocker.complete();
    await Future.wait([first, second, logout]);
    expect(disk.value, isNull);
  });
  test('Unreadable storage does not partially restore another account',
      () async {
    final disk = _Disk()..value = '{"queue":[{"payload":1}]}';
    final cache = LocalOfflineCache(persistence: disk)..enqueue(command('a'));
    await expectLater(cache.openFor('school', 'other'), throwsStateError);
    expect(cache.commands, isEmpty);
    expect(disk.writes, 0);
  });
}
