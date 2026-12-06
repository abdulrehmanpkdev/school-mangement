import 'dart:math';

class PasswordGenerator {
  PasswordGenerator._();

  // No look-alike characters (no O/0, I/l/1).
  static const String _alphabet =
      'ABCDEFGHJKMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789';

  static String generate([int length = 8]) {
    final r = Random.secure();
    return List.generate(length, (_) => _alphabet[r.nextInt(_alphabet.length)])
        .join();
  }

  /// [count] random uppercase letters (the institution's Parent ID prefix).
  static String randomLetters(int count) {
    const letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    final r = Random.secure();
    return List.generate(count, (_) => letters[r.nextInt(letters.length)]).join();
  }
}
