import 'package:cloud_firestore/cloud_firestore.dart';

/// ONE document per month: /schools/{schoolId}/stats_monthly/{YYYY-MM}
///
/// Feeds the Module 8 charts with 12 small reads instead of thousands.
/// Update with set(..., SetOptions(merge: true)) using the helpers below,
/// inside the SAME WriteBatch as the fee / student / salary change.
class StatsMonthlyModel {
  final String monthKey; // YYYY-MM (document id)
  final double expected;
  final double collected;
  final Map<String, double> byMethod; // cash, jazzcash, easypaisa, bank
  final Map<String, Map<String, double>> byClass; // classId -> {expected, collected}
  final int newStudents;
  final int leftStudents;
  final double salariesPaid;
  final DateTime? updatedAt;

  const StatsMonthlyModel({
    required this.monthKey,
    this.expected = 0,
    this.collected = 0,
    this.byMethod = const {},
    this.byClass = const {},
    this.newStudents = 0,
    this.leftStudents = 0,
    this.salariesPaid = 0,
    this.updatedAt,
  });

  static const String methodCash = 'cash';
  static const String methodJazzCash = 'jazzcash';
  static const String methodEasypaisa = 'easypaisa';
  static const String methodBank = 'bank';

  /// Maps a UI label such as "Bank Transfer" to a stable key.
  static String methodKey(String label) {
    final l = label.toLowerCase();
    if (l.contains('jazz')) return methodJazzCash;
    if (l.contains('easy')) return methodEasypaisa;
    if (l.contains('bank')) return methodBank;
    return methodCash;
  }

  // ---------- Increment helpers (use with set(..., merge: true)) ----------
  static Map<String, dynamic> expectedChange(String classId, double amount) => {
        'expected': FieldValue.increment(amount),
        'byClass': {
          classId: {'expected': FieldValue.increment(amount)},
        },
        'updatedAt': FieldValue.serverTimestamp(),
      };

  /// Pass a negative [amount] to reverse a payment.
  static Map<String, dynamic> paymentChange(
          String classId, String methodLabel, double amount) =>
      {
        'collected': FieldValue.increment(amount),
        'byMethod': {methodKey(methodLabel): FieldValue.increment(amount)},
        'byClass': {
          classId: {'collected': FieldValue.increment(amount)},
        },
        'updatedAt': FieldValue.serverTimestamp(),
      };

  static Map<String, dynamic> studentChange({int joined = 0, int left = 0}) => {
        if (joined != 0) 'newStudents': FieldValue.increment(joined),
        if (left != 0) 'leftStudents': FieldValue.increment(left),
        'updatedAt': FieldValue.serverTimestamp(),
      };

  static Map<String, dynamic> salaryPaid(double amount) => {
        'salariesPaid': FieldValue.increment(amount),
        'updatedAt': FieldValue.serverTimestamp(),
      };

  // ---------- Serialization ----------
  static double _d(dynamic v) => (v as num?)?.toDouble() ?? 0;

  factory StatsMonthlyModel.fromJson(Map<String, dynamic> json) {
    final methods = <String, double>{};
    (json['byMethod'] as Map?)?.forEach((k, v) => methods[k.toString()] = _d(v));
    final classes = <String, Map<String, double>>{};
    (json['byClass'] as Map?)?.forEach((k, v) {
      final m = <String, double>{};
      (v as Map?)?.forEach((kk, vv) => m[kk.toString()] = _d(vv));
      classes[k.toString()] = m;
    });
    return StatsMonthlyModel(
      monthKey: json['monthKey'] as String? ?? '',
      expected: _d(json['expected']),
      collected: _d(json['collected']),
      byMethod: methods,
      byClass: classes,
      newStudents: (json['newStudents'] as num?)?.toInt() ?? 0,
      leftStudents: (json['leftStudents'] as num?)?.toInt() ?? 0,
      salariesPaid: _d(json['salariesPaid']),
      updatedAt: json['updatedAt'] is Timestamp
          ? (json['updatedAt'] as Timestamp).toDate()
          : null,
    );
  }

  factory StatsMonthlyModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    data['monthKey'] = doc.id;
    return StatsMonthlyModel.fromJson(data);
  }

  Map<String, dynamic> toJson() => {
        'monthKey': monthKey,
        'expected': expected,
        'collected': collected,
        'byMethod': byMethod,
        'byClass': byClass,
        'newStudents': newStudents,
        'leftStudents': leftStudents,
        'salariesPaid': salariesPaid,
        'updatedAt': updatedAt != null ? Timestamp.fromDate(updatedAt!) : null,
      };

  /// Counters are normally created lazily by the merge helpers above.
  Map<String, dynamic> toFirestore() => toJson();
}
