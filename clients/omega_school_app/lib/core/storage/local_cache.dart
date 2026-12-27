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

  factory PendingSyncCommand.fromJson(Map<String, dynamic> json) => PendingSyncCommand(
        clientCommandId: json['clientCommandId']?.toString(),
        commandType: json['commandType']?.toString() ?? 'Unknown',
        baseVersion: (json['baseVersion'] as num?)?.toInt() ?? 0,
        payload: Map<String, dynamic>.from(json['payload'] as Map? ?? {}),
        createdAtLocal: DateTime.tryParse(json['createdAtLocal']?.toString() ?? '') ?? DateTime.now(),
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
  Future<String?> readRaw(String key) => vault.read(key);

  @override
  Future<void> writeRaw(String key, String value) => vault.write(key, value);

  @override
  Future<void> deleteKey(String key) => vault.write(key, '');
}

/// Scoped local offline cache and pending command queue with persistence.
/// Minimizes cached student records and wipes completely on logout or device revocation.
class LocalOfflineCache {
  String _storageKey = 'omega_offline_cache_v1';

  Future<void> openFor(String schoolId, String userId) async {
    if (schoolId.isEmpty || userId.isEmpty) throw StateError('Missing offline account identity.');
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
  int get pendingCount => _queue
      .where((c) => c.status != SyncCommandStatus.accepted)
      .length;
  int get conflictCount => _queue.where((c) => c.status == SyncCommandStatus.conflict || c.status == SyncCommandStatus.rejected).length;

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
        _queue.add(PendingSyncCommand.fromJson(Map<String, dynamic>.from(item)));
      }
    }
    final rawSnap = json['snapshots'];
    if (rawSnap is Map) {
      _cachedSnapshot.addAll(Map<String, dynamic>.from(rawSnap));
    }
  }

  Future<void> saveToPersistence() async {
    if (persistence == null) return;
    await persistence!.writeRaw(_storageKey, jsonEncode(toJson()));
  }

  Future<void> loadFromPersistence() async {
    if (persistence == null) return;
    final raw = await persistence!.readRaw(_storageKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        loadJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      // Ignore corrupted cache safely and keep clean state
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
      await persistence!.deleteKey(_storageKey);
    }
  }
}
