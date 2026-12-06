/// Pakistani phone helpers. Numbers are always STORED as +92XXXXXXXXXX so
/// wa.me links work; wa.me URLs use the digits without the "+".
class PhoneUtils {
  PhoneUtils._();

  static const String hint = '+92 3XX XXXXXXX';

  static String _digits(String input) => input.replaceAll(RegExp(r'[^0-9]'), '');

  /// Accepts 03XX-XXXXXXX, +92 3XX XXXXXXX, 923XXXXXXXXX, 3XXXXXXXXX.
  /// Returns "+923XXXXXXXXX" or null when it is not a valid mobile number.
  static String? normalizeMobile(String? input) {
    if (input == null) return null;
    var d = _digits(input);
    if (d.startsWith('0092')) {
      d = d.substring(4);
    } else if (d.startsWith('92') && d.length == 12) {
      d = d.substring(2);
    } else if (d.startsWith('0') && d.length == 11) {
      d = d.substring(1);
    }
    if (d.length == 10 && d.startsWith('3')) return '+92$d';
    return null;
  }

  /// Mobile OR landline (institution phone numbers). Returns +92... or null.
  static String? normalizeAny(String? input) {
    final mobile = normalizeMobile(input);
    if (mobile != null) return mobile;
    if (input == null) return null;
    var d = _digits(input);
    if (d.startsWith('0092')) d = d.substring(4);
    if (d.startsWith('92') && d.length >= 11) d = d.substring(2);
    if (d.startsWith('0')) d = d.substring(1);
    if (d.length >= 9 && d.length <= 10) return '+92$d';
    return null;
  }

  static bool isValidMobile(String? input) => normalizeMobile(input) != null;

  /// Digits only (no "+") for https://wa.me/<digits>.
  static String waDigits(String normalized) => normalized.replaceFirst('+', '');
}
