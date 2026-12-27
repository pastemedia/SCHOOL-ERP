import 'package:uuid/uuid.dart';

enum SyncCommandStatus { pending, syncing, accepted, conflict, rejected }

class PendingSyncCommand {
  final String clientCommandId;
  final String commandType;
  final int baseVersion;
  final Map<String, dynamic> payload;
  final DateTime createdAtLocal;
  SyncCommandStatus status;
  String? serverMessage;

  PendingSyncCommand({
    String? clientCommandId,
    required this.commandType,
    this.baseVersion = 0,
    required this.payload,
    DateTime? createdAtLocal,
    this.status = SyncCommandStatus.pending,
    this.serverMessage,
  })  : clientCommandId = clientCommandId ?? const Uuid().v4(),
        createdAtLocal = createdAtLocal ?? DateTime.now();

  Map<String, dynamic> toApiJson() => {
        'clientCommandId': clientCommandId,
        'commandType': commandType,
        'baseVersion': baseVersion,
        'payload': payload,
      };
}

/// Scoped local offline cache and pending command queue.
/// Minimizes cached student records and wipes completely on logout or device revocation.
class LocalOfflineCache {
  final List<PendingSyncCommand> _queue = [];
  final Map<String, dynamic> _cachedSnapshot = {};
  int lastCursor = 0;
  String? scopeHash;
  DateTime? lastSyncAtUtc;

  List<PendingSyncCommand> get commands => List.unmodifiable(_queue);
  int get pendingCount => _queue.where((c) => c.status == SyncCommandStatus.pending || c.status == SyncCommandStatus.conflict).length;

  void enqueue(PendingSyncCommand command) {
    _queue.add(command);
  }

  void putSnapshot(String key, dynamic value) {
    _cachedSnapshot[key] = value;
  }

  T? getSnapshot<T>(String key) => _cachedSnapshot[key] as T?;

  void markAccepted(String clientCommandId) {
    _queue.removeWhere((c) => c.clientCommandId == clientCommandId);
  }

  void markStatus(String clientCommandId, SyncCommandStatus status, {String? message}) {
    final idx = _queue.indexWhere((c) => c.clientCommandId == clientCommandId);
    if (idx >= 0) {
      _queue[idx].status = status;
      _queue[idx].serverMessage = message;
    }
  }

  /// Purges all cached student data, cursors, and pending queues on logout or revocation.
  void clearAll() {
    _queue.clear();
    _cachedSnapshot.clear();
    lastCursor = 0;
    scopeHash = null;
    lastSyncAtUtc = null;
  }
}
