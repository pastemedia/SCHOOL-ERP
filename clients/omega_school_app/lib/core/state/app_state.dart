import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_api_client/omega_api_client.dart';

import '../storage/local_cache.dart';
import '../storage/secure_vault.dart';

class AppSessionState {
  final bool isPaired;
  final bool isAuthenticated;
  final bool isOffline;
  final String serverEndpoint;
  final String certPinSha256;
  final String deviceId;
  final String schoolName;
  final String academicYear;
  final String userName;
  final List<String> roles;
  final Locale locale;
  final int pendingSyncCount;
  final String backupHealthLabel;

  const AppSessionState({
    this.isPaired = false,
    this.isAuthenticated = false,
    this.isOffline = false,
    this.serverEndpoint = 'https://127.0.0.1:54800',
    this.certPinSha256 = '',
    this.deviceId = '',
    this.schoolName = 'Kangla Valley Public School',
    this.academicYear = '2026-27',
    this.userName = '',
    this.roles = const [],
    this.locale = const Locale('en'),
    this.pendingSyncCount = 0,
    this.backupHealthLabel = 'Verified',
  });

  bool hasAnyRole(List<String> required) =>
      roles.any((r) => required.any((req) => r.toLowerCase() == req.toLowerCase()));

  AppSessionState copyWith({
    bool? isPaired,
    bool? isAuthenticated,
    bool? isOffline,
    String? serverEndpoint,
    String? certPinSha256,
    String? deviceId,
    String? schoolName,
    String? academicYear,
    String? userName,
    List<String>? roles,
    Locale? locale,
    int? pendingSyncCount,
    String? backupHealthLabel,
  }) =>
      AppSessionState(
        isPaired: isPaired ?? this.isPaired,
        isAuthenticated: isAuthenticated ?? this.isAuthenticated,
        isOffline: isOffline ?? this.isOffline,
        serverEndpoint: serverEndpoint ?? this.serverEndpoint,
        certPinSha256: certPinSha256 ?? this.certPinSha256,
        deviceId: deviceId ?? this.deviceId,
        schoolName: schoolName ?? this.schoolName,
        academicYear: academicYear ?? this.academicYear,
        userName: userName ?? this.userName,
        roles: roles ?? this.roles,
        locale: locale ?? this.locale,
        pendingSyncCount: pendingSyncCount ?? this.pendingSyncCount,
        backupHealthLabel: backupHealthLabel ?? this.backupHealthLabel,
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

  void setOfflineMode(bool offline) {
    state = state.copyWith(isOffline: offline);
  }

  void enterDemoWorkspace({required List<String> roles, String userName = 'Demo Admin'}) {
    state = state.copyWith(
      isPaired: true,
      isAuthenticated: true,
      userName: userName,
      roles: roles,
      schoolName: 'Kangla Valley Public School (Demo)',
      academicYear: '2026-27',
    );
  }

  void pairServer({required String endpoint, required String certPinSha256, required String deviceId}) {
    client = OmegaApiClient(baseUrl: endpoint, certPinSha256: certPinSha256);
    state = state.copyWith(
      isPaired: true,
      serverEndpoint: endpoint,
      certPinSha256: certPinSha256,
      deviceId: deviceId,
    );
  }

  void enqueueOfflineAttendanceDraft(Map<String, dynamic> payload) {
    cache.enqueue(PendingSyncCommand(commandType: 'AttendanceBatch', payload: payload));
    state = state.copyWith(pendingSyncCount: cache.pendingCount);
  }

  Future<void> logout() async {
    try {
      await client?.logout();
    } catch (_) {}
    cache.clearAll();
    await vault.clearAll();
    state = AppSessionState(locale: state.locale);
  }
}

final localCacheProvider = Provider<LocalOfflineCache>((ref) => LocalOfflineCache());
final secureVaultProvider = Provider<SecureVault>((ref) => SecureVault());
final appSessionProvider = StateNotifierProvider<AppSessionNotifier, AppSessionState>((ref) {
  return AppSessionNotifier(
    cache: ref.watch(localCacheProvider),
    vault: ref.watch(secureVaultProvider),
  );
});
