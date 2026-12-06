import 'package:cloud_firestore/cloud_firestore.dart';

/// Roles stored on a staff record (display labels, not login roles).
class StaffRole {
  static const String teacher = 'Teacher';
  static const String admin = 'Admin';
  static const String support = 'Support';

  static const List<String> all = [teacher, admin, support];

  /// Older documents used "Support Staff".
  static String normalize(String? raw) {
    if (raw == null || raw.trim().isEmpty) return teacher;
    final lower = raw.trim().toLowerCase();
    if (lower.startsWith('admin')) return admin;
    if (lower.startsWith('support')) return support;
    return teacher;
  }

  static String labelKey(String role) {
    switch (normalize(role)) {
      case admin:
        return 'staff_role_admin';
      case support:
        return 'staff_role_support';
      default:
        return 'staff_role_teacher';
    }
  }
}

/// /schools/{schoolId}/staff/{staffId}
///
/// CNIC and salary fields are owner-only (enforced by the security rules).
class StaffModel {
  final String id;
  final String fullName;
  final String role; // Teacher | Admin | Support
  final String cnic; // XXXXX-XXXXXXX-X
  final String phone; // +92...
  final String address;
  final List<String> subjects;
  final double monthlySalary;
  final double allowances;
  final DateTime joinDate;

  /// Bank account, JazzCash or Easypaisa number the salary is sent to.
  final String payoutAccount;
  final bool isActive;

  /// Optional link to the login created on the Team screen (Module 2).
  final String? userId;

  StaffModel({
    required this.id,
    required this.fullName,
    required this.role,
    required this.cnic,
    required this.phone,
    this.address = '',
    this.subjects = const [],
    required this.monthlySalary,
    this.allowances = 0,
    required this.joinDate,
    this.payoutAccount = '',
    this.isActive = true,
    this.userId,
  });

  /// What a salary slip calls this person.
  String get designation => role;

  factory StaffModel.fromJson(Map<String, dynamic> json) {
    return StaffModel(
      id: json['id'] as String,
      fullName: json['fullName'] as String? ?? json['name'] as String? ?? '',
      role: StaffRole.normalize(json['role'] as String?),
      cnic: json['cnic'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      address: json['address'] as String? ?? '',
      subjects:
          (json['subjects'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
              const [],
      monthlySalary: (json['monthlySalary'] as num?)?.toDouble() ?? 0,
      allowances: (json['allowances'] as num?)?.toDouble() ?? 0,
      joinDate: json['joinDate'] is Timestamp
          ? (json['joinDate'] as Timestamp).toDate()
          : DateTime.now(),
      payoutAccount: json['payoutAccount'] as String? ??
          json['bankAccount'] as String? ??
          '',
      isActive: json['isActive'] as bool? ?? json['active'] as bool? ?? true,
      userId: json['userId'] as String?,
    );
  }

  factory StaffModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    data['id'] = doc.id;
    return StaffModel.fromJson(data);
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'fullName': fullName,
      'role': role,
      'cnic': cnic,
      'phone': phone,
      'address': address,
      'subjects': subjects,
      'monthlySalary': monthlySalary,
      'allowances': allowances,
      'joinDate': Timestamp.fromDate(joinDate),
      'payoutAccount': payoutAccount,
      'isActive': isActive,
      'userId': userId,
    };
  }

  Map<String, dynamic> toFirestore() => toJson();

  StaffModel copyWith({
    String? fullName,
    String? role,
    String? cnic,
    String? phone,
    String? address,
    List<String>? subjects,
    double? monthlySalary,
    double? allowances,
    DateTime? joinDate,
    String? payoutAccount,
    bool? isActive,
    String? userId,
    bool clearUserId = false,
  }) {
    return StaffModel(
      id: id,
      fullName: fullName ?? this.fullName,
      role: role ?? this.role,
      cnic: cnic ?? this.cnic,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      subjects: subjects ?? this.subjects,
      monthlySalary: monthlySalary ?? this.monthlySalary,
      allowances: allowances ?? this.allowances,
      joinDate: joinDate ?? this.joinDate,
      payoutAccount: payoutAccount ?? this.payoutAccount,
      isActive: isActive ?? this.isActive,
      userId: clearUserId ? null : (userId ?? this.userId),
    );
  }
}
