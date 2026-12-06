import '../models/school_model.dart';

/// One grade band: percentages from [minPercent] upwards get [grade].
class GradeBand {
  final double minPercent;
  final String grade;
  final String remark;
  const GradeBand(this.minPercent, this.grade, [this.remark = '']);

  Map<String, dynamic> toMap() =>
      {'minPercent': minPercent, 'grade': grade, 'remark': remark};

  factory GradeBand.fromMap(Map<dynamic, dynamic> m) => GradeBand(
        (m['minPercent'] as num?)?.toDouble() ?? 0,
        m['grade'] as String? ?? '',
        m['remark'] as String? ?? '',
      );
}

/// Grading scales. The built-in scales are only DEFAULTS: an institution can
/// start from one of them and edit it (stored as customGradeScale on the
/// institution document).
class GradingService {
  GradingService._();

  static const String matric = 'matric';
  static const String olevel = 'olevel';
  static const String custom = 'custom';

  /// Matric / board style. 33% is the pass mark.
  static List<GradeBand> matricDefault() => const [
        GradeBand(80, 'A1', 'Outstanding'),
        GradeBand(70, 'A', 'Excellent'),
        GradeBand(60, 'B', 'Good'),
        GradeBand(50, 'C', 'Satisfactory'),
        GradeBand(40, 'D', 'Acceptable'),
        GradeBand(33, 'E', 'Pass'),
        GradeBand(0, 'F', 'Fail'),
      ];

  /// O-Level style (percentage thresholds). 40% is the pass mark.
  static List<GradeBand> olevelDefault() => const [
        GradeBand(90, 'A*', 'Outstanding'),
        GradeBand(80, 'A', 'Excellent'),
        GradeBand(70, 'B', 'Very good'),
        GradeBand(60, 'C', 'Good'),
        GradeBand(50, 'D', 'Satisfactory'),
        GradeBand(40, 'E', 'Pass'),
        GradeBand(0, 'U', 'Ungraded'),
      ];

  static List<GradeBand> defaultScale(String system) =>
      system == olevel ? olevelDefault() : matricDefault();

  /// Highest threshold first.
  static List<GradeBand> normalize(List<GradeBand> bands) {
    final list = [...bands];
    list.sort((a, b) => b.minPercent.compareTo(a.minPercent));
    return list;
  }

  /// The scale to use for an exam: the exam's own system if set, otherwise
  /// the institution's.
  static List<GradeBand> scaleFor(SchoolModel? school, {String? examSystem}) {
    final system = examSystem ?? school?.gradingSystem ?? matric;
    if (system == custom) {
      final bands = (school?.customGradeScale ?? const [])
          .map(GradeBand.fromMap)
          .where((b) => b.grade.isNotEmpty)
          .toList();
      if (bands.length >= 2) return normalize(bands);
      return matricDefault();
    }
    return defaultScale(system);
  }

  static String calculateGrade(double percentage, List<GradeBand> scale) {
    final sorted = normalize(scale);
    for (final band in sorted) {
      if (percentage + 0.0001 >= band.minPercent) return band.grade;
    }
    return sorted.isEmpty ? '' : sorted.last.grade;
  }

  /// The lowest percentage that still passes (the threshold of the band just
  /// above the failing one).
  static double passPercent(List<GradeBand> scale) {
    final sorted = normalize(scale);
    return sorted.length >= 2 ? sorted[sorted.length - 2].minPercent : 0;
  }

  /// "A1 80+ | A 70+ | ..." for the report card footer.
  static String describe(List<GradeBand> scale) {
    final sorted = normalize(scale);
    return sorted
        .map((b) => b.minPercent <= 0
            ? '${b.grade} below ${_fmt(passPercent(scale))}'
            : '${b.grade} ${_fmt(b.minPercent)}+')
        .join('  |  ');
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}
