import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

class FirestoreUtils {
  FirestoreUtils._();

  /// Commits a batch without freezing the UI while offline.
  ///
  /// A normal `await batch.commit()` never completes without internet (the
  /// write waits in the local queue). Firestore has already applied the write
  /// to the local cache, so we only wait a few seconds for the server:
  ///  - returns true  -> the server confirmed the write
  ///  - returns false -> saved on this device, it will sync automatically
  /// Real errors (e.g. permission denied while online) are still thrown.
  static Future<bool> commit(
    WriteBatch batch, {
    Duration wait = const Duration(seconds: 4),
  }) async {
    final future = batch.commit();
    try {
      await future.timeout(wait);
      return true;
    } on TimeoutException {
      // Keep listening so a late error never becomes an unhandled exception.
      future.then((_) {}, onError: (_) {});
      return false;
    }
  }
}
