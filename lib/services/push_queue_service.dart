import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

import '../app/firestore_paths.dart';
import '../app/server_config.dart';
import '../models/attendance_model.dart';
import '../models/exam_model.dart';
import 'push_sender_client.dart';

class PushFlushResult {
  final int sent; // sheets whose pending alerts were delivered to the server
  final int failed;
  const PushFlushResult({this.sent = 0, this.failed = 0});
}

/// Retries absent-alert pushes that could not be sent while offline.
/// Runs when the app opens for owner/teacher and whenever the internet
/// returns. Module 7 reuses it for exam-result pushes.
class PushQueueService {
  PushQueueService._();
  static final PushQueueService instance = PushQueueService._();

  StreamSubscription<List<ConnectivityResult>>? _sub;
  String? _schoolId;
  Set<String>? _classIds; // null = every class (owner)
  bool _running = false;

  void start({
    required String schoolId,
    required bool isOwner,
    required List<String> assignedClassIds,
  }) {
    final ids = isOwner ? null : assignedClassIds.toSet();
    if (_sub != null && _schoolId == schoolId && _sameSet(_classIds, ids)) return;
    stop();
    _schoolId = schoolId;
    _classIds = ids;
    _sub = Connectivity().onConnectivityChanged.listen((r) {
      if (!r.contains(ConnectivityResult.none)) flushPending();
    });
    flushPending();
  }

  static bool _sameSet(Set<String>? a, Set<String>? b) {
    if (a == null || b == null) return a == b;
    return a.length == b.length && a.containsAll(b);
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _schoolId = null;
  }

  /// Queries sheets with hasPendingPush == true, sends their alerts and
  /// clears the flags. Errors are swallowed (it simply retries next time).
  Future<PushFlushResult> flushPending() async {
    final schoolId = _schoolId;
    if (schoolId == null || _running || !isPushServerConfigured) {
      return const PushFlushResult();
    }
    final online = await Connectivity().checkConnectivity();
    if (online.contains(ConnectivityResult.none)) return const PushFlushResult();

    _running = true;
    var sent = 0;
    var failed = 0;
    try {
      final snap = await FirestorePaths.attendance(schoolId)
          .where('hasPendingPush', isEqualTo: true)
          .limit(30)
          .get();
      for (final d in snap.docs) {
        final doc = AttendanceModel.fromFirestore(d);
        // A teacher can only clear sheets of their own classes.
        if (_classIds != null && !_classIds!.contains(doc.classId)) continue;
        if (doc.pendingPushIds.isEmpty) {
          await d.reference.update({'hasPendingPush': false}).catchError((_) {});
          continue;
        }
        try {
          await PushSenderClient().sendPush(
            schoolId: schoolId,
            type: 'absent_alert',
            studentIds: doc.pendingPushIds,
          );
          await d.reference
              .update({'hasPendingPush': false, 'pendingPushIds': <String>[]});
          sent++;
        } catch (_) {
          failed++;
        }
      }
    } catch (_) {
      // Offline / no permission: try again at the next opportunity.
    }

    // Result alerts of exams published while offline (Module 6).
    try {
      final exams = await FirestorePaths.exams(schoolId)
          .where('hasPendingPush', isEqualTo: true)
          .limit(20)
          .get();
      for (final d in exams.docs) {
        final exam = ExamModel.fromFirestore(d);
        if (_classIds != null && !_classIds!.contains(exam.classId)) continue;
        if (!exam.published) {
          await d.reference.update({'hasPendingPush': false}).catchError((_) {});
          continue;
        }
        try {
          final results = await FirestorePaths.results(schoolId)
              .where('examId', isEqualTo: exam.id)
              .get();
          final ids = results.docs
              .map((r) => r.data()['studentId'] as String?)
              .whereType<String>()
              .toList();
          if (ids.isNotEmpty) {
            await PushSenderClient().sendPush(
              schoolId: schoolId,
              type: 'result_published',
              studentIds: ids,
            );
          }
          await d.reference.update({'hasPendingPush': false});
          sent++;
        } catch (_) {
          failed++;
        }
      }
    } catch (_) {
      // Retry next time.
    } finally {
      _running = false;
    }
    return PushFlushResult(sent: sent, failed: failed);
  }
}
