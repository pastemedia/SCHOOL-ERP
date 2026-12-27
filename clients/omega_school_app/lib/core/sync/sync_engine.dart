import 'package:omega_api_client/omega_api_client.dart';

import '../storage/local_cache.dart';

class SyncRunResult {
  final int accepted;
  final int conflicts;
  final int rejected;
  final bool fullResyncTriggered;
  const SyncRunResult({
    this.accepted = 0,
    this.conflicts = 0,
    this.rejected = 0,
    this.fullResyncTriggered = false,
  });
}

/// Synchronizes queued offline commands and pulls scope-filtered incremental changes.
/// Never fabricates confirmed official fee receipts offline.
class SyncEngine {
  final LocalOfflineCache cache;
  final OmegaApiClient api;

  SyncEngine({required this.cache, required this.api});

  Future<SyncRunResult> runSync(String deviceId) async {
    int accepted = 0, conflicts = 0, rejected = 0;

    final pending = cache.commands
        .where((c) => c.status == SyncCommandStatus.pending)
        .toList();

    // The server accepts at most 100 commands per transaction.
    for (var start = 0; start < pending.length; start += 100) {
      final resp = await api.syncCommands(
        deviceId: deviceId,
        commands:
            pending.skip(start).take(100).map((c) => c.toApiJson()).toList(),
      );
      final results = resp['results'] as List<dynamic>? ?? [];
      for (final raw in results) {
        final item = raw as Map<String, dynamic>;
        final cid = item['clientCommandId'].toString();
        final status = item['status']?.toString() ?? 'Rejected';
        if (status == 'Accepted' || status == 'DuplicateAccepted') {
          cache.markAccepted(cid);
          accepted++;
        } else if (status == 'Conflict') {
          cache.markStatus(cid, SyncCommandStatus.conflict,
              message: item['reason'] == 'SessionLocked'
                  ? 'Session locked. Use an audited correction.'
                  : 'Server version changed. Review required.');
          conflicts++;
        } else {
          cache.markStatus(cid, SyncCommandStatus.rejected,
              message: item['reason']?.toString());
          rejected++;
        }
      }
      // Persist acknowledgements even if the following download fails.
      await cache.saveToPersistence();
    }

    bool fullResync = false;
    while (true) {
      final previous = cache.lastCursor;
      final delta =
          await api.syncChanges(cursor: previous, scopeHash: cache.scopeHash);
      if (delta['fullResyncRequired'] == true) {
        fullResync = true;
        cache.resetSnapshots();
        await cache.saveToPersistence();
        final baseline = await api.getSyncBaseline();
        cache.scopeHash = baseline['scopeHash']?.toString();
        cache.lastCursor = (baseline['cursor'] as num).toInt();
        cache.putSnapshot('notices', baseline['notices'] ?? []);
        break;
      }
      cache.scopeHash = delta['scopeHash']?.toString();
      cache.lastCursor = (delta['cursor'] as num?)?.toInt() ?? previous;
      if (cache.lastCursor == previous) break;
      if (cache.lastCursor < previous) {
        throw StateError('Sync cursor moved backwards.');
      }
      for (final change in delta['changes'] as List? ?? []) {
        if (change['entityType'] == 'Notice') cache.putSnapshot('notices', []);
      }
      if (delta['hasMore'] != true) break;
    }
    cache.lastSyncAtUtc = DateTime.now().toUtc();

    return SyncRunResult(
      accepted: accepted,
      conflicts: conflicts,
      rejected: rejected,
      fullResyncTriggered: fullResync,
    );
  }
}
