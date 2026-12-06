import 'package:cloud_firestore/cloud_firestore.dart';

class FeeStatus {
  static const String paid = 'paid';
  static const String partial = 'partial';
  static const String unpaid = 'unpaid';
  static const String overdue = 'overdue'; // shown on screen only, never stored
}

/// One payment inside a fee document (a month can be paid in parts).
class FeePayment {
  final double amount;
  final String method; // Cash | JazzCash | Easypaisa | Bank Transfer
  final DateTime date;
  final String receiptNumber; // {YYMMDD}-{4 random base36 chars}
  final String by; // uid of the person who recorded it
  final String notes;

  const FeePayment({
    required this.amount,
    required this.method,
    required this.date,
    required this.receiptNumber,
    required this.by,
    this.notes = '',
  });

  Map<String, dynamic> toMap() => {
        'amount': amount,
        'method': method,
        'date': Timestamp.fromDate(date),
        'receiptNumber': receiptNumber,
        'by': by,
        'notes': notes,
      };

  factory FeePayment.fromMap(Map<dynamic, dynamic> map) {
    final d = map['date'];
    return FeePayment(
      amount: (map['amount'] as num?)?.toDouble() ?? 0,
      method: map['method'] as String? ?? 'Cash',
      date: d is Timestamp ? d.toDate() : DateTime.now(),
      receiptNumber: map['receiptNumber'] as String? ?? '',
      by: map['by'] as String? ?? '',
      notes: map['notes'] as String? ?? '',
    );
  }
}

/// /schools/{schoolId}/fees/{studentId}_{YYYY-MM}
/// studentId must be on every fee document (parent security rules).
class FeeModel {
  final String id;
  final String studentId;
  final String studentName;
  final String classId;
  final String month; // e.g. "2026-09"
  final double amountDue;
  final double amountPaid;
  final double balance;
  final String status; // paid | partial | unpaid (overdue is computed)
  final DateTime? paidAt;
  final String? paidBy;
  final String? paymentMethod;
  final String? receiptNumber; // latest receipt
  final DateTime? reminderSentAt;

  // Copied from the student when the fee is generated, so reminders and
  // receipts need no extra reads.
  final String rollNumber;
  final String fatherName;
  final String fatherPhone;

  final List<FeePayment> payments;

  const FeeModel({
    required this.id,
    required this.studentId,
    required this.studentName,
    required this.classId,
    required this.month,
    required this.amountDue,
    this.amountPaid = 0,
    required this.balance,
    this.status = FeeStatus.unpaid,
    this.paidAt,
    this.paidBy,
    this.paymentMethod,
    this.receiptNumber,
    this.reminderSentAt,
    this.rollNumber = '',
    this.fatherName = '',
    this.fatherPhone = '',
    this.payments = const [],
  });

  bool get isFullyPaid => balance <= 0.001;
  bool get hasPayments => payments.isNotEmpty;

  FeeModel copyWith({
    double? amountPaid,
    double? balance,
    String? status,
    DateTime? paidAt,
    String? paidBy,
    String? paymentMethod,
    String? receiptNumber,
    DateTime? reminderSentAt,
    List<FeePayment>? payments,
    bool clearPaymentInfo = false,
  }) {
    return FeeModel(
      id: id,
      studentId: studentId,
      studentName: studentName,
      classId: classId,
      month: month,
      amountDue: amountDue,
      amountPaid: amountPaid ?? this.amountPaid,
      balance: balance ?? this.balance,
      status: status ?? this.status,
      paidAt: clearPaymentInfo ? null : (paidAt ?? this.paidAt),
      paidBy: clearPaymentInfo ? null : (paidBy ?? this.paidBy),
      paymentMethod: clearPaymentInfo ? null : (paymentMethod ?? this.paymentMethod),
      receiptNumber: clearPaymentInfo ? null : (receiptNumber ?? this.receiptNumber),
      reminderSentAt: reminderSentAt ?? this.reminderSentAt,
      rollNumber: rollNumber,
      fatherName: fatherName,
      fatherPhone: fatherPhone,
      payments: payments ?? this.payments,
    );
  }

  static DateTime? _date(dynamic v) => v is Timestamp ? v.toDate() : null;

  factory FeeModel.fromJson(Map<String, dynamic> json) {
    final rawPayments = json['payments'] as List<dynamic>? ?? const [];
    return FeeModel(
      id: json['id'] as String,
      studentId: json['studentId'] as String? ?? '',
      studentName: json['studentName'] as String? ?? '',
      classId: json['classId'] as String? ?? '',
      month: json['month'] as String? ?? '',
      amountDue: (json['amountDue'] as num?)?.toDouble() ?? 0,
      amountPaid: (json['amountPaid'] as num?)?.toDouble() ?? 0,
      balance: (json['balance'] as num?)?.toDouble() ?? 0,
      status: json['status'] as String? ?? FeeStatus.unpaid,
      paidAt: _date(json['paidAt']),
      paidBy: json['paidBy'] as String?,
      paymentMethod: json['paymentMethod'] as String?,
      receiptNumber: json['receiptNumber'] as String?,
      reminderSentAt: _date(json['reminderSentAt']),
      rollNumber: json['rollNumber'] as String? ?? '',
      fatherName: json['fatherName'] as String? ?? '',
      fatherPhone: json['fatherPhone'] as String? ?? '',
      payments: rawPayments
          .whereType<Map>()
          .map((m) => FeePayment.fromMap(m))
          .toList(),
    );
  }

  factory FeeModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    data['id'] = doc.id;
    return FeeModel.fromJson(data);
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'studentId': studentId,
      'studentName': studentName,
      'classId': classId,
      'month': month,
      'amountDue': amountDue,
      'amountPaid': amountPaid,
      'balance': balance,
      'status': status,
      'paidAt': paidAt != null ? Timestamp.fromDate(paidAt!) : null,
      'paidBy': paidBy,
      'paymentMethod': paymentMethod,
      'receiptNumber': receiptNumber,
      'reminderSentAt':
          reminderSentAt != null ? Timestamp.fromDate(reminderSentAt!) : null,
      'rollNumber': rollNumber,
      'fatherName': fatherName,
      'fatherPhone': fatherPhone,
      'payments': payments.map((p) => p.toMap()).toList(),
    };
  }

  Map<String, dynamic> toFirestore() => toJson();
}
