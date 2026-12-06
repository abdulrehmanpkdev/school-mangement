import '../models/school_model.dart';

/// Academic year helpers. An institution starts its year in January (1)
/// or April (4).
///
/// Labels: April start -> "2026-27"; January start -> "2026".
class AcademicYear {
  AcademicYear._();

  /// Label of the academic year that contains [date].
  static String label(DateTime date, int startMonth) {
    if (startMonth == 1) return '${date.year}';
    final startYear = date.month >= startMonth ? date.year : date.year - 1;
    final endShort = ((startYear + 1) % 100).toString().padLeft(2, '0');
    return '$startYear-$endShort';
  }

  static String current(SchoolModel school, [DateTime? now]) =>
      label(now ?? DateTime.now(), school.academicYearStartMonth);

  /// First day of the year described by [label].
  static DateTime start(String label, int startMonth) {
    final year = int.parse(label.substring(0, 4));
    return DateTime(year, startMonth == 1 ? 1 : startMonth, 1);
  }

  /// Last day of the year described by [label].
  static DateTime end(String label, int startMonth) {
    final s = start(label, startMonth);
    return DateTime(s.year + 1, s.month, 1).subtract(const Duration(days: 1));
  }

  /// The 12 month keys "YYYY-MM" of the year, in order.
  static List<String> monthKeys(String label, int startMonth) {
    final s = start(label, startMonth);
    return List.generate(12, (i) {
      final d = DateTime(s.year, s.month + i, 1);
      return '${d.year}-${d.month.toString().padLeft(2, '0')}';
    });
  }

  /// The next year's label (used by the rollover wizard).
  static String next(String label, int startMonth) {
    final s = start(label, startMonth);
    return AcademicYear.label(DateTime(s.year + 1, s.month, 1), startMonth);
  }
}
