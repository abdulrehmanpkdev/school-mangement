import 'package:cloud_firestore/cloud_firestore.dart';

/// Cosmetic label only — does not change data shape.
class InstitutionType {
  static const String school = 'School';
  static const String college = 'College';
  static const String academy = 'Tuition Academy';

  static const List<String> all = [school, college, academy];
}

class SchoolModel {
  final String id; // == owner's Firebase Auth UID
  final String name;
  final String institutionType;
  final String address;
  final String city;
  final String phone;
  final String ownerName;
  /// 3 uppercase letters, unique per institution. Prefix of every Parent ID
  /// (e.g. ALF48213). Created once during school setup (Module 2).
  final String? parentIdPrefix;

  /// 1 = January start (Jan-Dec), 4 = April start (Apr-Mar).
  final int academicYearStartMonth;

  /// 'trial' | 'active' | 'expired' (changed by the developer in the console).
  final String subscriptionStatus;
  final DateTime? activeUntil;

  /// 'matric' | 'olevel' | 'custom'.
  final String gradingSystem;

  /// For 'custom': list of {minPercent, grade, remark}.
  final List<Map<String, dynamic>> customGradeScale;

  /// Day of the month fees are due.
  final int feeDueDay;
  final DateTime createdAt;

  SchoolModel({
    required this.id,
    required this.name,
    required this.institutionType,
    required this.address,
    required this.city,
    required this.phone,
    required this.ownerName,
    this.parentIdPrefix,
    this.academicYearStartMonth = 4,
    this.subscriptionStatus = 'trial',
    this.activeUntil,
    this.gradingSystem = 'matric',
    this.customGradeScale = const [],
    this.feeDueDay = 10,
    required this.createdAt,
  });

  factory SchoolModel.fromJson(Map<String, dynamic> json) {
    return SchoolModel(
      id: json['id'] as String,
      name: json['name'] as String? ?? '',
      institutionType: json['institutionType'] as String? ?? InstitutionType.school,
      address: json['address'] as String? ?? '',
      city: json['city'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      ownerName: json['ownerName'] as String? ?? '',
      parentIdPrefix: json['parentIdPrefix'] as String?,
      academicYearStartMonth:
          (json['academicYearStartMonth'] as num?)?.toInt() ?? 4,
      subscriptionStatus: json['subscriptionStatus'] as String? ?? 'trial',
      activeUntil: json['activeUntil'] is Timestamp
          ? (json['activeUntil'] as Timestamp).toDate()
          : null,
      gradingSystem: json['gradingSystem'] as String? ?? 'matric',
      customGradeScale: (json['customGradeScale'] as List<dynamic>?)
              ?.map((e) => Map<String, dynamic>.from(e as Map))
              .toList() ??
          const [],
      feeDueDay: (json['feeDueDay'] as num?)?.toInt() ?? 10,
      createdAt: json['createdAt'] is Timestamp
          ? (json['createdAt'] as Timestamp).toDate()
          : DateTime.now(),
    );
  }

  factory SchoolModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    data['id'] = doc.id;
    return SchoolModel.fromJson(data);
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'institutionType': institutionType,
      'address': address,
      'city': city,
      'phone': phone,
      'ownerName': ownerName,
      'parentIdPrefix': parentIdPrefix,
      'academicYearStartMonth': academicYearStartMonth,
      'subscriptionStatus': subscriptionStatus,
      'activeUntil':
          activeUntil != null ? Timestamp.fromDate(activeUntil!) : null,
      'gradingSystem': gradingSystem,
      'customGradeScale': customGradeScale,
      'feeDueDay': feeDueDay,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }

  Map<String, dynamic> toFirestore() => toJson();

  /// Client-side check (soft control; the developer edits the status in the
  /// Firebase console).
  bool get isExpired =>
      subscriptionStatus == 'expired' ||
      (activeUntil != null && activeUntil!.isBefore(DateTime.now()));
}
