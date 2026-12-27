import 'package:flutter_test/flutter_test.dart';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:omega_school_app/core/storage/local_cache.dart';
import 'package:omega_school_app/core/storage/secure_vault.dart';
import 'package:omega_school_app/core/sync/sync_engine.dart';

class _Api extends OmegaApiClient {
  _Api() : super(baseUrl: 'https://school.invalid');
  final sizes = <int>[];
  bool failDownload = false;
  @override
  Future<Map<String, dynamic>> syncCommands(
      {required String deviceId,
      required List<Map<String, dynamic>> commands}) async {
    sizes.add(commands.length);
    return {
      'results': [
        for (final cmd in commands)
          {
            'clientCommandId': cmd['clientCommandId'],
            'status': switch (cmd['clientCommandId']) {
              '0' => 'Conflict',
              '1' => 'Rejected',
              _ => 'Accepted'
            }
          }
      ]
    };
  }

  @override
  Future<Map<String, dynamic>> syncChanges(
      {required int cursor, String? scopeHash}) async {
    if (failDownload) throw StateError('disconnected');
    return {'fullResyncRequired': true};
  }

  @override
  Future<Map<String, dynamic>> getSyncBaseline() async =>
      {'scopeHash': 'new', 'cursor': 45, 'notices': []};
}

void main() {
  test(
      'Commands are scoped by school and account and survive download failures',
      () async {
    final cache = LocalOfflineCache(
        persistence:
            VaultBackedCachePersistence(SecureVault(useMemoryOnly: true)));
    await cache.openFor('school', 'teacher');
    for (var i = 0; i < 205; i++) {
      cache.enqueue(PendingSyncCommand(
          clientCommandId: i.toString(),
          commandType: 'AttendanceBatch',
          payload: {}));
    }
    await cache.saveToPersistence();
    final api = _Api()..failDownload = true;
    final sync = SyncEngine(cache: cache, api: api);
    await expectLater(sync.runSync('device'), throwsStateError);
    expect(api.sizes, [100, 100, 5]);
    await cache.openFor('school', 'another');
    expect(cache.commands, isEmpty);
    await cache.openFor('other', 'teacher');
    expect(cache.commands, isEmpty);
    await cache.openFor('school', 'teacher');
    expect(cache.pendingCount, 2);
    expect(cache.conflictCount, 2);
    api.failDownload = false;
    cache.putSnapshot('old', true);
    final result = await sync.runSync('device');
    expect(result.fullResyncTriggered, isTrue);
    expect(cache.getSnapshot<bool>('old'), isNull);
    expect(cache.lastCursor, 45);
    expect(cache.scopeHash, 'new');
    expect(cache.pendingCount, 2);
    expect(api.sizes, [100, 100, 5]);
  });
}
