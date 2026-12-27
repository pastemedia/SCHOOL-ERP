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

    if (pending.isNotEmpty) {
      final resp = await api.syncCommands(
        deviceId: deviceId,
        commands: pending.map((c) => c.toApiJson()).toList(),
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
          cache.markStatus(cid, SyncCommandStatus.conflict, message: 'Server version changed. Review required.');
          conflicts++;
        } else {
          cache.markStatus(cid, SyncCommandStatus.rejected, message: item['reason']?.toString());
          rejected++;
        }
      }
    }

    final delta = await api.syncChanges(cursor: cache.lastCursor, scopeHash: cache.scopeHash);
    final fullResync = delta['fullResyncRequired'] == true;
    if (fullResync) {
      cache.lastCursor = 0;
    } else {
      cache.lastCursor = (delta['cursor'] as num?)?.toInt() ?? cache.lastCursor;
    }
    cache.scopeHash = delta['scopeHash']?.toString();
    cache.lastSyncAtUtc = DateTime.now().toUtc();

    return SyncRunResult(
      accepted: accepted,
      conflicts: conflicts,
      rejected: rejected,
      fullResyncTriggered: fullResync,
    );
  }
}
