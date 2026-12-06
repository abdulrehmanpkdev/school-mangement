import 'dart:math';

import '../models/fee_model.dart';

/// Payment methods stored on a payment (brand names are not translated).
class FeeMethods {
  FeeMethods._();
  static const String cash = 'Cash';
  static const String jazzCash = 'JazzCash';
  static const String easypaisa = 'Easypaisa';
  static const String bank = 'Bank Transfer';
  static const List<String> all = [cash, jazzCash, easypaisa, bank];

  /// Translation key for the UI label.
  static String labelKey(String method) {
    switch (method) {
      case jazzCash:
        return 'method_jazzcash';
      case easypaisa:
        return 'method_easypaisa';
      case bank:
        return 'method_bank';
      default:
        return 'method_cash';
    }
  }
}

class FeeUtils {
  FeeUtils._();

  static String _two(int n) => n.toString().padLeft(2, '0');

  /// "2026-10"
  static String monthKeyOf(DateTime d) => '${d.year}-${_two(d.month)}';

  static DateTime monthStart(String key) {
    final parts = key.split('-');
    return DateTime(int.parse(parts[0]), int.parse(parts[1]), 1);
  }

  /// Moves a month key forward / backward: shiftMonth("2026-01", -1) = "2025-12".
  static String shiftMonth(String key, int delta) {
    final d = monthStart(key);
    return monthKeyOf(DateTime(d.year, d.month + delta, 1));
  }

  /// Last moment fees of [monthKey] can be paid without being overdue.
  static DateTime dueDateFor(String monthKey, int dueDay) {
    final start = monthStart(monthKey);
    final daysInMonth = DateTime(start.year, start.month + 1, 0).day;
    return DateTime(start.year, start.month, min(max(dueDay, 1), daysInMonth), 23, 59, 59);
  }

  /// Overdue is computed on screen and never stored (no bulk writes).
  static bool isOverdue(FeeModel fee, int dueDay, [DateTime? now]) {
    if (fee.balance <= 0.001) return false;
    return (now ?? DateTime.now()).isAfter(dueDateFor(fee.month, dueDay));
  }

  /// {YYMMDD}-{4 random base36 characters}: works offline, needs no counter.
  static String newReceiptNumber(DateTime date) {
    const chars = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    final r = Random.secure();
    final suffix = List.generate(4, (_) => chars[r.nextInt(chars.length)]).join();
    final yy = _two(date.year % 100);
    return '$yy${_two(date.month)}${_two(date.day)}-$suffix';
  }
}
