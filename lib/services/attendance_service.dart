import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

import '../app/firestore_paths.dart';
import '../app/server_config.dart';
import '../models/attendance_model.dart';
import '../models/school_stats_model.dart';
import '../models/student_summary_model.dart';
import '../utils/firestore_utils.dart';
import 'auth_service.dart';
import 'push_sender_client.dart';

/// What happened when a class sheet was submitted.
class AttendanceSubmitResult {
  final AttendanceModel doc;
  final bool synced; // false = saved on this device only (offline)
  final int notifyCount; // students the absent alert was meant for
  final bool pushSent;
  final bool pushPending; // will be retried when the internet is back
  final String? pushErrorKey;

  const AttendanceSubmitResult({
    required this.doc,
    required this.synced,
    this.notifyCount = 0,
    this.pushSent = false,
    this.pushPending = false,
    this.pushErrorKey,
  });
}

/// Attendance: ONE document per class per day, /attendance/{YYYY-MM-DD}_{classId}.
/// Submitting is ONE WriteBatch (works offline) that also updates the class
/// working-day counter, only the students whose status changed, and today's
/// school counters. Absent alerts go out through the Vercel push sender.
class AttendanceService {
  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _ref(
          String schoolId, String classId, DateTime date) =>
      FirestorePaths.attendance(schoolId)
          .doc(AttendanceModel.buildId(AttendanceModel.dateKeyOf(date), classId));

  static Future<bool> _isOnline() async {
    final r = await Connectivity().checkConnectivity();
    return !r.contains(ConnectivityResult.none);
  }

  static bool _counted(String? status) =>
      status == AttendanceStatus.absent || status == AttendanceStatus.leave;

  // ---------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------

  /// The sheet of one class on one day, or null when it was not marked.
  /// Offline with nothing cached also returns null.
  Future<AttendanceModel?> getAttendanceByDate(
      String schoolId, String classId, DateTime date) async {
    try {
      final snap = await _ref(schoolId, classId, date).get();
      return snap.exists ? AttendanceModel.fromFirestore(snap) : null;
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable') return null;
      throw AuthService.mapError(e);
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  Future<bool> isMarked(String schoolId, String classId, DateTime date) async {
    final doc = await getAttendanceByDate(schoolId, classId, date);
    return doc != null;
  }

  /// Every sheet of one class in a month ("YYYY-MM"), at most ~31 reads.
  /// Needs the (classId, date) index.
  Future<List<AttendanceModel>> getClassMonth(
      String schoolId, String classId, String month) async {
    try {
      final snap = await FirestorePaths.attendance(schoolId)
          .where('classId', isEqualTo: classId)
          .where('date', isGreaterThanOrEqualTo: '$month-01')
          .where('date', isLessThanOrEqualTo: '$month-31')
          .orderBy('date')
          .get();
      return snap.docs.map(AttendanceModel.fromFirestore).toList();
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Every sheet of ALL classes in a month (one query; about one read per
  /// class per school day). Used by the heatmap, on demand only.
  Future<List<AttendanceModel>> getAllClassesMonth(
      String schoolId, String month) async {
    try {
      final snap = await FirestorePaths.attendance(schoolId)
          .where('date', isGreaterThanOrEqualTo: '$month-01')
          .where('date', isLessThanOrEqualTo: '$month-31')
          .orderBy('date')
          .limit(1500)
          .get();
      return snap.docs.map(AttendanceModel.fromFirestore).toList();
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Active students of a class with their counters (for percentages).
  Future<List<StudentSummaryModel>> getClassSummary(
      String schoolId, String classId) async {
    try {
      final snap = await FirestorePaths.studentSummaries(schoolId)
          .where('classId', isEqualTo: classId)
          .where('isActive', isEqualTo: true)
          .limit(200)
          .get();
      return snap.docs.map(StudentSummaryModel.fromFirestore).toList();
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  // ---------------------------------------------------------------------
  // Submit
  // ---------------------------------------------------------------------
  Future<AttendanceSubmitResult> markAttendance({
    required String schoolId,
    required String classId,
    required DateTime date,
    required Map<String, String> records,
    required String markedBy,
  }) async {
    try {
      final day = DateTime(date.year, date.month, date.day);
      final dateKey = AttendanceModel.dateKeyOf(day);
      final previous = await getAttendanceByDate(schoolId, classId, day);

      // Students absent now that were not absent before (+ alerts that were
      // still waiting from an earlier offline submit).
      final carry = (previous?.pendingPushIds ?? const <String>[])
          .where((id) => records[id] == AttendanceStatus.absent);
      final draft = AttendanceModel.create(
        schoolId: schoolId,
        classId: classId,
        date: day,
        records: records,
        markedBy: markedBy,
        isLocked: true,
      );
      final changes = draft.changesFrom(previous);
      final newlyAbsent = changes
          .where((c) => c.to == AttendanceStatus.absent && c.from != AttendanceStatus.absent)
          .map((c) => c.studentId);
      final toNotify = {...carry, ...newlyAbsent}.toList();

      final doc = AttendanceModel(
        id: draft.id,
        date: dateKey,
        classId: classId,
        schoolId: schoolId,
        records: records,
        markedBy: markedBy,
        markedAt: DateTime.now(),
        isLocked: true,
        pendingPushIds: toNotify,
        hasPendingPush: toNotify.isNotEmpty,
      );

      final batch = _db.batch();
      batch.set(_ref(schoolId, classId, day), doc.toFirestore());

      // Working days: +1 for a new normal day, -1 when a day becomes a holiday...
      final workingDelta =
          (doc.isHoliday ? 0 : 1) - (previous == null ? 0 : (previous.isHoliday ? 0 : 1));
      if (workingDelta != 0) {
        batch.update(FirestorePaths.classes(schoolId).doc(classId),
            {'workingDays': FieldValue.increment(workingDelta)});
      }

      // Only students whose absent/leave state actually changed.
      for (final c in changes) {
        if (!_counted(c.from) && !_counted(c.to)) continue;
        batch.set(
          FirestorePaths.studentSummary(schoolId, c.studentId),
          StudentSummaryModel.attendanceDelta(from: c.from, to: c.to, date: dateKey),
          SetOptions(merge: true),
        );
      }

      // Today's school counters (only when the sheet is for today).
      final todayKey = SchoolStatsModel.todayKey();
      if (dateKey == todayKey) {
        final stale = await _statsDayIsStale(schoolId, todayKey);
        batch.set(
          FirestorePaths.stats(schoolId),
          stale
              ? SchoolStatsModel.resetToday(
                  dateKey: todayKey,
                  present: doc.presentCount,
                  absent: doc.absentCount)
              : SchoolStatsModel.attendanceIncrements(
                  dateKey: todayKey,
                  presentChange: doc.presentCount - (previous?.presentCount ?? 0),
                  absentChange: doc.absentCount - (previous?.absentCount ?? 0)),
          SetOptions(merge: true),
        );
      }

      final synced = await FirestoreUtils.commit(batch);

      // ---- Push (after the batch). Offline: the doc already says "pending". ----
      var pushSent = false;
      var pushPending = toNotify.isNotEmpty;
      String? pushError;
      if (toNotify.isNotEmpty && isPushServerConfigured && await _isOnline()) {
        try {
          await PushSenderClient().sendPush(
            schoolId: schoolId,
            type: 'absent_alert',
            studentIds: toNotify,
          );
          pushSent = true;
          pushPending = false;
          await _clearPending(schoolId, classId, day);
        } catch (e) {
          pushError = AuthService.mapError(e).messageKey;
        }
      }

      return AttendanceSubmitResult(
        doc: doc,
        synced: synced,
        notifyCount: toNotify.length,
        pushSent: pushSent,
        pushPending: pushPending,
        pushErrorKey: pushError,
      );
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  Future<bool> _statsDayIsStale(String schoolId, String todayKey) async {
    try {
      final snap = await FirestorePaths.stats(schoolId).get();
      if (!snap.exists) return true;
      return (snap.data()?['todayDateKey'] as String? ?? '') != todayKey;
    } catch (_) {
      return false; // offline with nothing cached: use increments
    }
  }

  Future<void> _clearPending(String schoolId, String classId, DateTime day) async {
    try {
      await _ref(schoolId, classId, day)
          .update({'hasPendingPush': false, 'pendingPushIds': <String>[]});
    } catch (_) {
      // Worst case the alert is retried later; PushQueueService is idempotent
      // enough for a rare duplicate.
    }
  }

  /// Owner only: re-opens a locked day so it can be corrected.
  Future<void> unlockDay(String schoolId, String classId, DateTime date) async {
    try {
      await _ref(schoolId, classId, date).update({'isLocked': false});
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }
}
