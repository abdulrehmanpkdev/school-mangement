import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../models/attendance_model.dart';

/// Colors and labels for the four attendance statuses.
class AttendanceStyle {
  AttendanceStyle._();

  static Color color(String? status) {
    switch (status) {
      case AttendanceStatus.present:
        return AppColors.success;
      case AttendanceStatus.absent:
        return AppColors.error;
      case AttendanceStatus.leave:
        return AppColors.warning;
      case AttendanceStatus.holiday:
        return const Color(0xFF1565C0);
      default:
        return AppColors.textSecondary;
    }
  }

  static String label(String? status) {
    switch (status) {
      case AttendanceStatus.present:
        return 'att_present'.tr();
      case AttendanceStatus.absent:
        return 'att_absent'.tr();
      case AttendanceStatus.leave:
        return 'att_leave'.tr();
      case AttendanceStatus.holiday:
        return 'att_holiday'.tr();
      default:
        return '-';
    }
  }

  /// One-letter code used in small calendar cells.
  static String letter(String? status) {
    switch (status) {
      case AttendanceStatus.present:
        return 'P';
      case AttendanceStatus.absent:
        return 'A';
      case AttendanceStatus.leave:
        return 'L';
      case AttendanceStatus.holiday:
        return 'H';
      default:
        return '';
    }
  }

  /// Heatmap color for a class sheet by its present percentage.
  static Color heat(AttendanceModel? sheet) {
    if (sheet == null) return AppColors.divider;
    if (sheet.isHoliday) return const Color(0xFF90CAF9);
    final p = sheet.presentPercent;
    if (p >= 90) return AppColors.success;
    if (p >= 75) return AppColors.warning;
    return AppColors.error;
  }
}
