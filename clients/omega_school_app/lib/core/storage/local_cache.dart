import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'secure_vault.dart';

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

  Map<String, dynamic> toJson() => {
        'clientCommandId': clientCommandId,
        'commandType': commandType,
        'baseVersion': baseVersion,
        'payload': payload,
        'createdAtLocal': createdAtLocal.toIso8601String(),
        'status': status.name,
        if (serverMessage != null) 'serverMessage': serverMessage,
      };

  factory PendingSyncCommand.fromJson(Map<String, dynamic> json) =>
      PendingSyncCommand(
        clientCommandId: json['clientCommandId']?.toString(),
        commandType: json['commandType']?.toString() ?? 'Unknown',
        baseVersion: (json['baseVersion'] as num?)?.toInt() ?? 0,
        payload: Map<String, dynamic>.from(json['payload'] as Map? ?? {}),
        createdAtLocal:
            DateTime.tryParse(json['createdAtLocal']?.toString() ?? '') ??
                DateTime.now(),
        status: SyncCommandStatus.values.firstWhere(
          (s) => s.name == json['status']?.toString(),
          orElse: () => SyncCommandStatus.pending,
        ),
        serverMessage: json['serverMessage']?.toString(),
      );
}

abstract class CachePersistenceBackend {
  Future<String?> readRaw(String key);
  Future<void> writeRaw(String key, String value);
  Future<void> deleteKey(String key);
}

class VaultBackedCachePersistence implements CachePersistenceBackend {
  final SecureVault vault;
  VaultBackedCachePersistence(this.vault);

  @override
  Future<String?> readRaw(String key) => vault.readPersistent(key);

  @override
  Future<void> writeRaw(String key, String value) =>
      vault.writePersistent(key, value);

  @override
  Future<void> deleteKey(String key) => vault.delete(key);
}

/// Scoped local offline cache and pending command queue with persistence.
/// Minimizes cached student records and wipes completely on logout or device revocation.
class LocalOfflineCache {
  String _storageKey = 'omega_offline_cache_v1';

  Future<void> openFor(String schoolId, String userId) async {
    if (schoolId.isEmpty || userId.isEmpty) {
      throw StateError('Missing offline account identity.');
    }
    await _pendingWrite;
    clearAll();
    _storageKey = 'omega_offline_cache_v2_${schoolId}_$userId';
    await loadFromPersistence();
  }

  void resetSnapshots() {
    _cachedSnapshot.clear();
    lastCursor = 0;
    scopeHash = null;
  }

  final CachePersistenceBackend? persistence;
  final List<PendingSyncCommand> _queue = [];
  final Map<String, dynamic> _cachedSnapshot = {};
  int lastCursor = 0;
  String? scopeHash;
  DateTime? lastSyncAtUtc;

  LocalOfflineCache({this.persistence});

  List<PendingSyncCommand> get commands => List.unmodifiable(_queue);
  int get pendingCount =>
      _queue.where((c) => c.status != SyncCommandStatus.accepted).length;
  int get conflictCount => _queue
      .where((c) =>
          c.status == SyncCommandStatus.conflict ||
          c.status == SyncCommandStatus.rejected)
      .length;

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

  void markStatus(String clientCommandId, SyncCommandStatus status,
      {String? message}) {
    final idx = _queue.indexWhere((c) => c.clientCommandId == clientCommandId);
    if (idx >= 0) {
      _queue[idx].status = status;
      _queue[idx].serverMessage = message;
    }
  }

  Map<String, dynamic> toJson() => {
        'lastCursor': lastCursor,
        'scopeHash': scopeHash,
        'lastSyncAtUtc': lastSyncAtUtc?.toIso8601String(),
        'queue': _queue.map((c) => c.toJson()).toList(),
        'snapshots': _cachedSnapshot,
      };

  void loadJson(Map<String, dynamic> json) {
    _queue.clear();
    _cachedSnapshot.clear();
    lastCursor = (json['lastCursor'] as num?)?.toInt() ?? 0;
    scopeHash = json['scopeHash']?.toString();
    lastSyncAtUtc = DateTime.tryParse(json['lastSyncAtUtc']?.toString() ?? '');
    final rawQueue = json['queue'] as List<dynamic>? ?? [];
    for (final item in rawQueue) {
      if (item is Map) {
        _queue
            .add(PendingSyncCommand.fromJson(Map<String, dynamic>.from(item)));
      }
    }
    final rawSnap = json['snapshots'];
    if (rawSnap is Map) {
      _cachedSnapshot.addAll(Map<String, dynamic>.from(rawSnap));
    }
  }

  // Serialize snapshots with logout so an older write cannot resurrect discarded records.
  Future<void> _pendingWrite = Future.value();
  Future<void> _serialize(Future<void> Function() write) {
    final next = _pendingWrite.then((_) => write());
    _pendingWrite = next.catchError((Object _) {});
    return next;
  }

  Future<void> saveToPersistence() {
    final store = persistence;
    if (store == null) return Future.value();
    final key = _storageKey;
    final snapshot = jsonEncode(toJson());
    return _serialize(() => store.writeRaw(key, snapshot));
  }

  Future<void> loadFromPersistence() async {
    if (persistence == null) return;
    final raw = await persistence!.readRaw(_storageKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['queue'] is! List) {
        throw const FormatException();
      }
      loadJson(Map<String, dynamic>.from(decoded));
      for (final cmd in _queue) {
        if (cmd.status == SyncCommandStatus.syncing) {
          cmd.status = SyncCommandStatus.pending;
        }
      }
    } catch (_) {
      clearAll();
      throw StateError(
          'Cannot read saved drafts. Preserve device storage for recovery.');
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

  Future<void> clearAllAndPersist() async {
    clearAll();
    if (persistence != null) {
      final key = _storageKey;
      await _serialize(() => persistence!.deleteKey(key));
    }
  }
}
