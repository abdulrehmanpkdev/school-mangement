import 'package:intl/intl.dart';

/// Cached report data to avoid re-fetching during the session.
class ReportDataCache {
  final DateTime lastUpdated;
  final dynamic data;

  ReportDataCache({required this.lastUpdated, required this.data});

  bool get isValid =>
      DateTime.now().difference(lastUpdated).inMinutes < 30; // 30min cache
}

/// Monthly fee report data (expected vs collected for 12 months).
class MonthlyFeeReportData {
  final List<MonthlyFeeData> months;
  final Map<String, ClassFeeData> byClass;

  MonthlyFeeReportData({required this.months, required this.byClass});

  double get totalExpected => months.fold(0, (sum, m) => sum + m.expected);
  double get totalCollected => months.fold(0, (sum, m) => sum + m.collected);
  double get collectionRate =>
      totalExpected > 0 ? (totalCollected / totalExpected) * 100 : 0;
}

class MonthlyFeeData {
  final String monthKey; // YYYY-MM
  final double expected;
  final double collected;

  MonthlyFeeData({
    required this.monthKey,
    required this.expected,
    required this.collected,
  });

  String get monthLabel {
    final parts = monthKey.split('-');
    if (parts.length != 2) return monthKey;
    final year = int.tryParse(parts[0]) ?? 0;
    final month = int.tryParse(parts[1]) ?? 1;
    return DateFormat('MMM yy').format(DateTime(year, month));
  }

  double get collectionRate =>
      expected > 0 ? (collected / expected) * 100 : 0;
}

class ClassFeeData {
  final String classId;
  final String className;
  final double expected;
  final double collected;

  ClassFeeData({
    required this.classId,
    required this.className,
    required this.expected,
    required this.collected,
  });

  double get collectionRate =>
      expected > 0 ? (collected / expected) * 100 : 0;
}

/// Attendance report data (class-wise percentages and warnings).
class AttendanceReportData {
  final List<ClassAttendanceData> classes;
  final List<StudentAttendanceWarning> warnings;

  AttendanceReportData({required this.classes, required this.warnings});

  double get averageAttendance {
    if (classes.isEmpty) return 0;
    return classes.fold(0.0, (sum, c) => sum + c.percentage) / classes.length;
  }
}

class ClassAttendanceData {
  final String classId;
  final String className;
  final double percentage;
  final int studentCount;
  final int workingDays;

  ClassAttendanceData({
    required this.classId,
    required this.className,
    required this.percentage,
    required this.studentCount,
    required this.workingDays,
  });
}

class StudentAttendanceWarning {
  final String studentId;
  final String studentName;
  final String rollNumber;
  final String className;
  final double percentage;
  final int absentDays;
  final int leaveDays;

  StudentAttendanceWarning({
    required this.studentId,
    required this.studentName,
    required this.rollNumber,
    required this.className,
    required this.percentage,
    required this.absentDays,
    required this.leaveDays,
  });
}

/// Student report data (enrollment trends and class distribution).
class StudentReportData {
  final int totalStudents;
  final int activeStudents;
  final List<StudentTrendData> trends;
  final Map<String, int> classDistribution;

  StudentReportData({
    required this.totalStudents,
    required this.activeStudents,
    required this.trends,
    required this.classDistribution,
  });
}

class StudentTrendData {
  final String monthKey;
  final int joined;
  final int left;

  StudentTrendData({
    required this.monthKey,
    required this.joined,
    required this.left,
  });

  String get monthLabel {
    final parts = monthKey.split('-');
    if (parts.length != 2) return monthKey;
    final year = int.tryParse(parts[0]) ?? 0;
    final month = int.tryParse(parts[1]) ?? 1;
    return DateFormat('MMM yy').format(DateTime(year, month));
  }

  int get netChange => joined - left;
}

/// Income summary report data (trends, payment methods, aging, expenses).
class IncomeSummaryData {
  final List<MonthlyIncomeData> trends;
  final Map<String, double> byMethod;
  final AgingData aging;
  final List<MonthlyExpenseData> expenses;

  IncomeSummaryData({
    required this.trends,
    required this.byMethod,
    required this.aging,
    required this.expenses,
  });

  double get totalIncome => trends.fold(0, (sum, t) => sum + t.collected);
  double get totalExpenses => expenses.fold(0, (sum, e) => sum + e.salaries);
}

class MonthlyIncomeData {
  final String monthKey;
  final double collected;

  MonthlyIncomeData({required this.monthKey, required this.collected});

  String get monthLabel {
    final parts = monthKey.split('-');
    if (parts.length != 2) return monthKey;
    final year = int.tryParse(parts[0]) ?? 0;
    final month = int.tryParse(parts[1]) ?? 1;
    return DateFormat('MMM yy').format(DateTime(year, month));
  }
}

class MonthlyExpenseData {
  final String monthKey;
  final double salaries;

  MonthlyExpenseData({required this.monthKey, required this.salaries});

  String get monthLabel {
    final parts = monthKey.split('-');
    if (parts.length != 2) return monthKey;
    final year = int.tryParse(parts[0]) ?? 0;
    final month = int.tryParse(parts[1]) ?? 1;
    return DateFormat('MMM yy').format(DateTime(year, month));
  }
}

class AgingData {
  final double current; // 0-30 days
  final double days30to60;
  final double days60plus;

  AgingData({
    required this.current,
    required this.days30to60,
    required this.days60plus,
  });

  double get total => current + days30to60 + days60plus;

  Map<String, double> toMap() => {
        '0-30 days': current,
        '30-60 days': days30to60,
        '60+ days': days60plus,
      };
}
