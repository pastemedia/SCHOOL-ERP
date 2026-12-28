import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_api_client/omega_api_client.dart';

import '../network/lan_discovery.dart';
import '../network/local_pin.dart';
import '../storage/local_cache.dart';
import '../storage/secure_vault.dart';
import '../sync/sync_engine.dart';

class AppSessionState {
  final bool isPaired;
  final bool isAuthenticated;
  final bool isDemoMode;
  final bool isOffline;
  final String serverEndpoint;
  final String certPinSha256;
  final String deviceId;
  final String schoolId;
  final String schoolName;
  final String academicYear;
  final String userId;
  final String userName;
  final List<String> roles;
  final Locale locale;
  final int pendingSyncCount;
  final int conflictSyncCount;
  final String? lastSyncLabel;
  final String backupHealthLabel;
  final bool highContrast;

  const AppSessionState({
    this.isPaired = false,
    this.isAuthenticated = false,
    this.isDemoMode = true,
    this.isOffline = false,
    this.serverEndpoint = 'https://127.0.0.1:54800',
    this.certPinSha256 = '',
    this.deviceId = '',
    this.schoolId = '',
    this.schoolName = 'Kangla Valley Public School',
    this.academicYear = '2026-27',
    this.userId = '',
    this.userName = '',
    this.roles = const [],
    this.locale = const Locale('en'),
    this.pendingSyncCount = 0,
    this.conflictSyncCount = 0,
    this.lastSyncLabel,
    this.backupHealthLabel = 'Verified',
    this.highContrast = false,
  });

  bool hasAnyRole(List<String> required) =>
      roles.any((r) => required.any((req) => r.toLowerCase() == req.toLowerCase()));

  AppSessionState copyWith({
    bool? isPaired,
    bool? isAuthenticated,
    bool? isDemoMode,
    bool? isOffline,
    String? serverEndpoint,
    String? certPinSha256,
    String? deviceId,
    String? schoolId,
    String? schoolName,
    String? academicYear,
    String? userId,
    String? userName,
    List<String>? roles,
    Locale? locale,
    int? pendingSyncCount,
    int? conflictSyncCount,
    String? lastSyncLabel,
    String? backupHealthLabel,
    bool? highContrast,
  }) =>
      AppSessionState(
        isPaired: isPaired ?? this.isPaired,
        isAuthenticated: isAuthenticated ?? this.isAuthenticated,
        isDemoMode: isDemoMode ?? this.isDemoMode,
        isOffline: isOffline ?? this.isOffline,
        serverEndpoint: serverEndpoint ?? this.serverEndpoint,
        certPinSha256: certPinSha256 ?? this.certPinSha256,
        deviceId: deviceId ?? this.deviceId,
        schoolId: schoolId ?? this.schoolId,
        schoolName: schoolName ?? this.schoolName,
        academicYear: academicYear ?? this.academicYear,
        userId: userId ?? this.userId,
        userName: userName ?? this.userName,
        roles: roles ?? this.roles,
        locale: locale ?? this.locale,
        pendingSyncCount: pendingSyncCount ?? this.pendingSyncCount,
        conflictSyncCount: conflictSyncCount ?? this.conflictSyncCount,
        lastSyncLabel: lastSyncLabel ?? this.lastSyncLabel,
        backupHealthLabel: backupHealthLabel ?? this.backupHealthLabel,
        highContrast: highContrast ?? this.highContrast,
      );
}

class AppSessionNotifier extends StateNotifier<AppSessionState> {
  final LocalOfflineCache cache;
  final SecureVault vault;
  OmegaApiClient? client;

  AppSessionNotifier({required this.cache, required this.vault}) : super(const AppSessionState());

  void setLocale(Locale locale) {
    state = state.copyWith(locale: locale);
  }

  void setHighContrast(bool enabled) {
    state = state.copyWith(highContrast: enabled);
  }

  void toggleHighContrast() {
    state = state.copyWith(highContrast: !state.highContrast);
  }

  void setOfflineMode(bool offline) {
    state = state.copyWith(isOffline: offline);
  }

  void setServerEndpoint(String endpoint) {
    state = state.copyWith(serverEndpoint: endpoint.trim());
  }

  void enterDemoWorkspace({required List<String> roles, String userName = 'Demo Admin'}) {
    state = state.copyWith(
      isPaired: true,
      isAuthenticated: true,
      isDemoMode: true,
      userName: userName,
      roles: roles,
      schoolName: 'Kangla Valley Public School (Demo)',
      academicYear: '2026-27',
    );
  }

  static const _profilesKey = 'paired_servers_v1';

  Future<Map<String, dynamic>> _profiles() async {
    final saved = await vault.read(_profilesKey);
    return saved == null ? {} : jsonDecode(saved) as Map<String, dynamic>;
  }

  Future<List<String>> pairedSchools() async => (await _profiles()).keys.toList()..sort();

  Future<void> rememberPairing() async {
    if (state.isAuthenticated || !state.isPaired || state.certPinSha256.isEmpty ||
        state.deviceId.isEmpty || !state.serverEndpoint.startsWith('https://')) {
      throw StateError('Pair this school first.');
    }
    final profiles = await _profiles();
    profiles[state.serverEndpoint] = {'pin':state.certPinSha256,'device':state.deviceId};
    await vault.write(_profilesKey, jsonEncode(profiles));
  }

  Future<void> selectSchool(String endpoint) async {
    final saved = (await _profiles())[endpoint];
    if (state.isAuthenticated || saved == null) throw StateError('Sign out and pair the school first.');
    pairServer(endpoint:endpoint, certPinSha256:saved['pin'], deviceId:saved['device']);
  }

  Future<void> forgetSchool(String endpoint) async {
    if (state.isAuthenticated) throw StateError('Sign out first.');
    final profiles = (await _profiles())..remove(endpoint);
    await vault.write(_profilesKey, jsonEncode(profiles));
    if (state.serverEndpoint == endpoint) {
      client = null;
      state = AppSessionState(locale:state.locale);
      for(final key in ['server_endpoint','cert_pin','device_id']) {
        await vault.delete(key);
      }
    }
  }

  void pairServer({required String endpoint, required String certPinSha256, required String deviceId}) {
    client = _buildClient(endpoint, certPinSha256);
    state = state.copyWith(
      isPaired: true,
      serverEndpoint: endpoint,
      certPinSha256: certPinSha256,
      deviceId: deviceId,
    );
  }

  OmegaApiClient _buildClient(String endpoint, String? certPin) => OmegaApiClient(
        baseUrl: endpoint,
        certPinSha256: (certPin ?? '').isEmpty ? installedPin(endpoint) : certPin,
        onTokensRefreshed: (tokens) {
          vault.write('access_token', tokens.accessToken);
          vault.write('refresh_token', tokens.refreshToken);
        },
      );

  Future<Map<String, dynamic>> probeHealth(String endpoint) async {
    final c = _buildClient(endpoint, state.certPinSha256);
    return c.getHealthReady();
  }

  Future<QrPairingPayload> redeemPairingQr(String rawJson, {String deviceName = 'Omega Client', String platform = 'CrossPlatform'}) async {
    final parsed = QrPairingPayload.parse(rawJson.trim());
    final c = _buildClient(parsed.endpoint, parsed.certPinSha256);
    final res = await c.redeemPairingToken(
      token: parsed.token,
      deviceName: deviceName,
      platform: platform,
    );
    final devId = res['deviceId']?.toString();
    if (devId == null || devId.isEmpty || res['schoolId'] != parsed.instanceId ||
        res['endpoint'] != parsed.endpoint || res['certPinSha256'] != parsed.certPinSha256) {
      throw const FormatException('The pairing response does not match this school.');
    }
    client = c;
    await vault.write('server_endpoint', parsed.endpoint);
    await vault.write('cert_pin', parsed.certPinSha256);
    await vault.write('device_id', devId);
    state = state.copyWith(
      isPaired: true,
      serverEndpoint: parsed.endpoint,
      certPinSha256: parsed.certPinSha256,
      deviceId: devId,
    );
    return parsed;
  }

  Future<void> loginLive({
    required String endpoint,
    required String email,
    required String password,
    String? totpCode,
  }) async {
    if (state.isPaired && state.serverEndpoint != endpoint) {
      throw StateError('Select or pair the matching school before signing in.');
    }
    if (!state.isPaired && (await pairedSchools()).contains(endpoint)) await selectSchool(endpoint);
    final c = _buildClient(endpoint, state.certPinSha256);
    final tokens = await c.login(
      email.trim(),
      password,
      totpCode: totpCode?.trim(),
      deviceId: state.deviceId.isNotEmpty ? state.deviceId : null,
    );
    final me = await c.getMe();
    client = c;
    await vault.write('cert_pin', state.certPinSha256);
    await vault.write('device_id', state.deviceId);
    await vault.write('server_endpoint', endpoint);
    await vault.write('access_token', tokens.accessToken);
    await vault.write('refresh_token', tokens.refreshToken);
    await cache.openFor(me['schoolId']?.toString() ?? tokens.schoolId ?? '', me['userId']?.toString() ?? tokens.userId ?? '');
    final roles = (me['roles'] as List<dynamic>? ?? tokens.roles).map((e) => e.toString()).toList();
    state = state.copyWith(
      isPaired: true,
      isAuthenticated: true,
      isDemoMode: false,
      isOffline: false,
      serverEndpoint: endpoint,
      schoolId: me['schoolId']?.toString() ?? tokens.schoolId ?? '',
      schoolName: me['schoolName']?.toString() ?? 'Omega School',
      userId: me['userId']?.toString() ?? tokens.userId ?? '',
      userName: me['userName']?.toString() ?? tokens.fullName ?? email,
      roles: roles,
      pendingSyncCount: cache.pendingCount,
      conflictSyncCount: cache.conflictCount,
    );
  }

  Future<void> bootstrapLiveServer({
    required String endpoint,
    required String bootstrapToken,
    required String schoolName,
    required String board,
    required String city,
    required String stateName,
    required String academicYearCode,
    required String startDate,
    required String endDate,
    required String adminFullName,
    required String adminEmail,
    required String adminPassword,
  }) async {
    final c = _buildClient(endpoint, '');
    final tokens = await c.bootstrapSchool(
      bootstrapToken: bootstrapToken.trim(),
      schoolName: schoolName.trim(),
      board: board.trim(),
      city: city.trim(),
      state: stateName.trim(),
      academicYearCode: academicYearCode.trim(),
      academicYearStart: startDate.trim(),
      academicYearEnd: endDate.trim(),
      defaultLanguage: state.locale.languageCode,
      adminFullName: adminFullName.trim(),
      adminEmail: adminEmail.trim(),
      adminPassword: adminPassword,
    );
    client = c;
    await vault.write('server_endpoint', endpoint);
    await vault.write('access_token', tokens.accessToken);
    await vault.write('refresh_token', tokens.refreshToken);

    await cache.openFor(tokens.schoolId ?? '', tokens.userId ?? '');
    state = state.copyWith(
      isPaired: true,
      isAuthenticated: true,
      isDemoMode: false,
      isOffline: false,
      serverEndpoint: endpoint,
      schoolId: tokens.schoolId ?? '',
      schoolName: schoolName.trim(),
      academicYear: academicYearCode.trim(),
      userId: tokens.userId ?? '',
      userName: adminEmail.trim(),
      roles: ['SchoolAdmin', 'Principal'],
    );
  }

  Future<void> enqueueOfflineAttendanceDraft(Map<String, dynamic> payload, {int baseVersion = 0}) async {
    cache.enqueue(PendingSyncCommand(commandType: 'AttendanceBatch', baseVersion: baseVersion, payload: payload));
    try {
      if (!state.isDemoMode) await cache.saveToPersistence();
    } finally {
      state = state.copyWith(pendingSyncCount:cache.pendingCount, conflictSyncCount:cache.conflictCount);
    }
  }

  Future<SyncRunResult>? _running;

  Future<SyncRunResult> runLiveSync() =>
      _running ??= _sync().whenComplete(() => _running = null);

  Future<void> removeReviewedDraft(String id) async {
    cache.markAccepted(id);
    if (!state.isDemoMode) await cache.saveToPersistence();
    state = state.copyWith(pendingSyncCount: cache.pendingCount, conflictSyncCount: cache.conflictCount);
  }

  Future<SyncRunResult> _sync() async {
    if (state.isDemoMode || client == null || state.isOffline) return const SyncRunResult();
    final engine = SyncEngine(cache: cache, api: client!);
    final devId = state.deviceId.isNotEmpty ? state.deviceId : '00000000-0000-0000-0000-000000000001';
    try {
      final res = await engine.runSync(devId);
      await cache.saveToPersistence();
      final now = DateTime.now();
      state = state.copyWith(lastSyncLabel: '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}');
      return res;
    } finally {
      state = state.copyWith(pendingSyncCount: cache.pendingCount, conflictSyncCount: cache.conflictCount);
    }
  }

  Future<void> tryRestoreSession() async {
    final endpoint = await vault.read('server_endpoint');
    final accessToken = await vault.read('access_token');
    final refreshToken = await vault.read('refresh_token');
    if (endpoint == null || endpoint.isEmpty ||
        ((accessToken == null || accessToken.isEmpty) &&
            (refreshToken == null || refreshToken.isEmpty))) {
      return;
    }

    final certPin = await vault.read('cert_pin') ?? '';
    final devId = await vault.read('device_id') ?? '';
    final c = _buildClient(endpoint, certPin);
    c.setTokens(accessToken, refreshToken);
    try {
      final me = await c.getMe();
      await cache.openFor(me['schoolId']?.toString() ?? '', me['userId']?.toString() ?? '');
      client = c;
      final roles = (me['roles'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList();
      state = state.copyWith(
        isPaired: true,
        isAuthenticated: true,
        isDemoMode: false,
        isOffline: false,
        serverEndpoint: endpoint,
        certPinSha256: certPin,
        deviceId: devId,
        schoolId: me['schoolId']?.toString() ?? '',
        schoolName: me['schoolName']?.toString() ?? 'Omega School',
        userId: me['userId']?.toString() ?? '',
        userName: me['userName']?.toString() ?? '',
        roles: roles,
        pendingSyncCount: cache.pendingCount,
        conflictSyncCount: cache.conflictCount,
      );
    } catch (_) {
      await vault.delete('access_token');
      await vault.delete('refresh_token');
    }
  }

  Future<void> logout() async {
    try { await _running; } catch (_) { /* Explicit logout still clears the device. */ }
    try {
      await client?.logout();
    } catch (_) {}
    client = null;
    await cache.clearAllAndPersist();
    final schools = await vault.read(_profilesKey);
    await vault.clearAll();
    if (schools != null) await vault.write(_profilesKey, schools);
    state = AppSessionState(locale: state.locale);
  }
}

final secureVaultProvider = Provider<SecureVault>((ref) => SecureVault());
final localCacheProvider = Provider<LocalOfflineCache>((ref) {
  return LocalOfflineCache(persistence: VaultBackedCachePersistence(ref.watch(secureVaultProvider)));
});
final appSessionProvider = StateNotifierProvider<AppSessionNotifier, AppSessionState>((ref) {
  return AppSessionNotifier(
    cache: ref.watch(localCacheProvider),
    vault: ref.watch(secureVaultProvider),
  );
});
