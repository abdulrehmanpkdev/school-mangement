import 'package:intl/intl.dart';

/// Pakistani display formats: "PKR 12,500" and DD/MM/YYYY.
/// Locales are fixed to 'en' so Urdu mode never needs extra locale data.
class Fmt {
  Fmt._();

  static final NumberFormat _number = NumberFormat('#,##0', 'en_US');
  static final DateFormat _date = DateFormat('dd/MM/yyyy', 'en');
  static final DateFormat _month = DateFormat('MMM yyyy', 'en');

  static String pkr(num amount) => 'PKR ${_number.format(amount)}';

  static String pkrCompact(num amount) {
    if (amount >= 1000000) {
      return '${(amount / 1000000).toStringAsFixed(1)}M';
    }
    if (amount >= 1000) {
      return '${(amount / 1000).toStringAsFixed(0)}k';
    }
    return amount.toStringAsFixed(0);
  }

  static String date(DateTime? d) => d == null ? '-' : _date.format(d);

  /// "2026-09-14" -> "14/09/2026"
  static String isoDate(String iso) {
    final d = DateTime.tryParse(iso);
    return d == null ? iso : _date.format(d);
  }

  static DateTime? parseDate(String iso) => DateTime.tryParse(iso);

  static String time(DateTime d) => DateFormat.jm().format(d);

  /// "2026-09" -> "Sep 2026"
  static String monthLabel(String monthKey) {
    final d = DateTime.tryParse('$monthKey-01');
    return d == null ? monthKey : _month.format(d);
  }

  /// Legacy alias for monthLabel
  static String monthName(String monthKey) => monthLabel(monthKey);
}

// Backward-compatibility shim - existing code that still refers to FormatUtils
// will continue to work. All static members simply forward to the new Fmt
// implementation.
class FormatUtils {
  FormatUtils._();
  static String pkr(num amount) => Fmt.pkr(amount);
  static String pkrCompact(num amount) => Fmt.pkrCompact(amount);
  static String date(DateTime? d) => Fmt.date(d);
  static String isoDate(String iso) => Fmt.isoDate(iso);
  static DateTime? parseDate(String iso) => Fmt.parseDate(iso);
  static String time(DateTime d) => Fmt.time(d);
  static String monthLabel(String monthKey) => Fmt.monthLabel(monthKey);
  static String monthName(String monthKey) => Fmt.monthName(monthKey);
}
