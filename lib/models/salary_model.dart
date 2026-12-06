import 'package:cloud_firestore/cloud_firestore.dart';

class SalaryStatus {
  static const String pending = 'pending';
  static const String paid = 'paid';
}

/// /schools/{schoolId}/salaries/{staffId}_{YYYY-MM}
///
/// The id is deterministic, so generating a month twice never duplicates.
class SalaryModel {
  final String id;
  final String staffId;
  final String staffName;
  final String month; // YYYY-MM
  final double basic;
  final double allowances;
  final double deductions;
  final double net;
  final String status; // pending | paid
  final DateTime? paidAt;
  final String? method;
  final String notes;
  final String? slipNumber;

  const SalaryModel({
    required this.id,
    required this.staffId,
    required this.staffName,
    required this.month,
    required this.basic,
    this.allowances = 0,
    this.deductions = 0,
    required this.net,
    this.status = SalaryStatus.pending,
    this.paidAt,
    this.method,
    this.notes = '',
    this.slipNumber,
  });

  bool get isPaid => status == SalaryStatus.paid;

  static String docId(String staffId, String month) => '${staffId}_$month';

  factory SalaryModel.fromJson(Map<String, dynamic> json) {
    final basic = (json['basic'] as num?)?.toDouble() ?? 0;
    final allowances = (json['allowances'] as num?)?.toDouble() ?? 0;
    final deductions = (json['deductions'] as num?)?.toDouble() ?? 0;
    return SalaryModel(
      id: json['id'] as String,
      staffId: json['staffId'] as String? ?? '',
      staffName: json['staffName'] as String? ?? '',
      month: json['month'] as String? ?? '',
      basic: basic,
      allowances: allowances,
      deductions: deductions,
      net: (json['net'] as num?)?.toDouble() ?? (basic + allowances - deductions),
      status: json['status'] as String? ?? SalaryStatus.pending,
      paidAt: json['paidAt'] is Timestamp
          ? (json['paidAt'] as Timestamp).toDate()
          : null,
      method: json['method'] as String?,
      notes: json['notes'] as String? ?? '',
      slipNumber: json['slipNumber'] as String?,
    );
  }

  factory SalaryModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    data['id'] = doc.id;
    return SalaryModel.fromJson(data);
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'staffId': staffId,
      'staffName': staffName,
      'month': month,
      'basic': basic,
      'allowances': allowances,
      'deductions': deductions,
      'net': net,
      'status': status,
      'paidAt': paidAt == null ? null : Timestamp.fromDate(paidAt!),
      'method': method,
      'notes': notes,
      'slipNumber': slipNumber,
    };
  }

  Map<String, dynamic> toFirestore() => toJson();

  SalaryModel copyWith({
    String? staffName,
    double? basic,
    double? allowances,
    double? deductions,
    double? net,
    String? status,
    DateTime? paidAt,
    String? method,
    String? notes,
    String? slipNumber,
  }) {
    return SalaryModel(
      id: id,
      staffId: staffId,
      staffName: staffName ?? this.staffName,
      month: month,
      basic: basic ?? this.basic,
      allowances: allowances ?? this.allowances,
      deductions: deductions ?? this.deductions,
      net: net ?? this.net,
      status: status ?? this.status,
      paidAt: paidAt ?? this.paidAt,
      method: method ?? this.method,
      notes: notes ?? this.notes,
      slipNumber: slipNumber ?? this.slipNumber,
    );
  }
}
