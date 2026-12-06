import '../models/class_model.dart';
import '../models/fee_model.dart';
import '../models/student_summary_model.dart';
import '../models/stats_monthly_model.dart';
import '../utils/format_utils.dart';

/// One-shot aggregation helpers for the Module 8 owner dashboards and reports.
///
/// Everything derives from the small stats / summaries / fee documents
/// already gathered by [DashboardService], never scanning hundreds of rows.
class ReportService {
  const ReportService._();

  /// Trend of expected vs collected across any ordered list of monthly stats.
  /// Returns [monthKey, shortLabel, expected, collected].
  static List<({String monthKey, String label, double expected, double collected})>
      monthlyTrend(List<StatsMonthlyModel> months) {
    final out = <({String monthKey, String label, double expected, double collected})>[];
    for (final m in months) {
      out.add((
        monthKey: m.monthKey,
        label: Fmt.monthLabel(m.monthKey),
        expected: m.expected,
        collected: m.collected,
      ));
    }
    return out;
  }

  /// Per-payment-method totals across the given months. Keys map to the UI
  /// labels used in charts (see [StatsMonthlyModel.methodKey]).
  static Map<String, double> paymentMethodBreakdown(
      List<StatsMonthlyModel> months) {
    final sum = <String, double>{};
    for (final m in months) {
      for (final entry in m.byMethod.entries) {
        sum[entry.key] = (sum[entry.key] ?? 0) + entry.value;
      }
    }
    // Normalize to percentages so the pie chart is meaningful even if the
    // data does not cover all four methods every month.
    final total = sum.values.fold<double>(0, (a, b) => a + b);
    if (total > 0) {
      for (final k in sum.keys) {
        sum[k] = (sum[k]! / total) * 100;
      }
    }
    return sum;
  }

  /// Outstanding-fee aging (days since the fee document's month started) in
  /// buckets [0,30), [30,60), [60+]. Counts and PKR totals.
  static ({String label, double pkr, int count}) agingBucket(
    double daysElapsed,
  ) {
    final d = daysElapsed.floor();
    if (d < 30) return (label: '0-30 days', pkr: 0.0, count: d);
    if (d < 60) return (label: '30-60 days', pkr: 0.0, count: d);
    return (label: '60+ days', pkr: 0.0, count: d);
  }

  /// Builds three aging buckets keyed by stable label.
  static Map<String, ({double pkr, int count})> agingBuckets(
    List<FeeModel> unpaid,
  ) {
    final buckets = <String, ({double pkr, int count})>{
      '0-30 days': (pkr: 0.0, count: 0),
      '30-60 days': (pkr: 0.0, count: 0),
      '60+ days': (pkr: 0.0, count: 0),
    };

    final now = DateTime.now();
    for (final f in unpaid) {
      final d = DateTime.tryParse('${f.month}-01');
      final elapsed = d == null ? 0.0 : now.difference(d).inDays.toDouble();
      final b = _agingBucketEntry(elapsed);
      final cur = buckets[b.label]!;
      buckets[b.label] = (
        pkr: cur.pkr + f.balance,
        count: cur.count + 1,
      );
    }
    return buckets;
  }

  /// Average attendance percentage per class (on demand: summaries + class
  /// workingDays counter must both be loaded by the caller).
  static Map<String, double> classAttendanceAverage({
    required List<StudentSummaryModel> summaries,
    required List<ClassModel> classes,
  }) {
    final working = <String, int>{};
    for (final c in classes) {
      if (c.workingDays > 0) {
        working[c.id] = c.workingDays;
      }
    }
    final sums = <String, double>{};
    final cnts = <String, int>{};
    for (final s in summaries) {
      final wd = working[s.classId];
      if (wd == null || wd <= 0) continue;
      final pct = s.attendancePercent(wd);
      sums[s.classId] = (sums[s.classId] ?? 0) + pct;
      cnts[s.classId] = (cnts[s.classId] ?? 0) + 1;
    }
    final result = <String, double>{};
    for (final entry in sums.entries) {
      final count = cnts[entry.key] ?? 0;
      result[entry.key] = count > 0 ? (entry.value / count) : 0.0;
    }
    return result;
  }

  /// Below-threshold warning: class id -> list of (studentName, rollNumber).
  static List<MapEntry<String, StudentSummaryModel>> belowThreshold({
    required double threshold,
    required List<StudentSummaryModel> summaries,
    required List<ClassModel> classes,
  }) {
    final working = <String, int>{};
    for (final c in classes) {
      if (c.workingDays > 0) working[c.id] = c.workingDays;
    }
    final out = <MapEntry<String, StudentSummaryModel>>[];
    for (final s in summaries) {
      final wd = working[s.classId];
      if (wd == null || wd <= 0) continue;
      if (s.attendancePercent(wd) < threshold) {
        out.add(MapEntry(s.classId, s));
      }
    }
    return out;
  }

  /// Class-wise counts of active students (summaries grouped by classId).
  static Map<String, int> classStudentCounts({
    required List<StudentSummaryModel> summaries,
  }) {
    final out = <String, int>{};
    for (final s in summaries) {
      out[s.classId] = (out[s.classId] ?? 0) + 1;
    }
    return out;
  }

  static ({String label, double daysElapsed}) _agingBucketEntry(double days) {
    final d = days.floor().clamp(0, 9999).toDouble();
    if (d < 30) return (label: '0-30 days', daysElapsed: d);
    if (d < 60) return (label: '30-60 days', daysElapsed: d);
    return (label: '60+ days', daysElapsed: d);
  }

  static String agingBucketLabel(double days) {
    final d = days.floor();
    if (d < 30) return '0-30 days';
    if (d < 60) return '30-60 days';
    return '60+ days';
  }
}
