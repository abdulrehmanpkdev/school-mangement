import '../app/academic_year.dart';
import '../models/school_model.dart';

/// Thin helpers on top of AcademicYear used by the fee history screen.
class AcademicYearUtils {
  AcademicYearUtils._();

  static String currentLabel(SchoolModel school) => AcademicYear.current(school);

  static List<String> monthKeys(String label, int startMonth) =>
      AcademicYear.monthKeys(label, startMonth);

  /// The academic year before [label].
  static String previousLabel(String label, int startMonth) {
    final start = AcademicYear.start(label, startMonth);
    return AcademicYear.label(start.subtract(const Duration(days: 1)), startMonth);
  }
}
