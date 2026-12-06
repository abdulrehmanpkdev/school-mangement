import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import 'parent_credential_service.dart';

/// Runs ParentCredentialService.syncPending automatically for owner/teacher:
/// once when the app opens and again whenever connectivity returns.
/// The "Sync parent logins" button uses the same instance.
class ParentSyncCoordinator {
  ParentSyncCoordinator._();
  static final ParentSyncCoordinator instance = ParentSyncCoordinator._();

  final ValueNotifier<bool> syncing = ValueNotifier<bool>(false);
  final ParentCredentialService _service = ParentCredentialService();

  StreamSubscription<List<ConnectivityResult>>? _sub;
  String? _schoolId;
  String _uid = '';

  void start({required String schoolId, required String uid}) {
    if (_sub != null && _schoolId == schoolId && _uid == uid) return;
    stop();
    _schoolId = schoolId;
    _uid = uid;
    _sub = Connectivity().onConnectivityChanged.listen((results) {
      if (!results.contains(ConnectivityResult.none)) syncNow();
    });
    syncNow();
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _schoolId = null;
  }

  /// Returns null when a sync is already running, nothing is started yet, or
  /// the run failed (errors are shown per credential, never thrown here).
  Future<ParentSyncResult?> syncNow() async {
    final schoolId = _schoolId;
    if (schoolId == null || syncing.value) return null;
    syncing.value = true;
    try {
      return await _service.syncPending(schoolId, updatedBy: _uid);
    } catch (_) {
      return null;
    } finally {
      syncing.value = false;
    }
  }
}
