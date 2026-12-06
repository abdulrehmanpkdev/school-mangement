import 'package:cloud_firestore/cloud_firestore.dart';

/// Roles supported across the app.
class UserRole {
  static const String owner = 'owner';
  static const String teacher = 'teacher';
  static const String staff = 'staff';
  static const String parent = 'parent';
}

class UserModel {
  final String uid;
  final String? email;
  final String? phone;
  final String name;
  final String role; // owner | teacher | staff | parent
  final String? schoolId; // institution this user belongs to
  final String? fcmToken;
  final bool pushEnabled;
  final List<String> linkedStudentIds; // used only when role == parent
  final List<String> assignedClassIds; // used when role == teacher
  final bool isActive;
  final String? loginId; // parent login ID (parents only)
  final DateTime createdAt;

  UserModel({
    required this.uid,
    this.email,
    this.phone,
    required this.name,
    required this.role,
    this.schoolId,
    this.fcmToken,
    this.pushEnabled = true,
    this.linkedStudentIds = const [],
    this.assignedClassIds = const [],
    this.isActive = true,
    this.loginId,
    required this.createdAt,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      uid: json['uid'] as String,
      email: json['email'] as String?,
      phone: json['phone'] as String?,
      name: json['name'] as String? ?? '',
      role: json['role'] as String? ?? UserRole.staff,
      schoolId: json['schoolId'] as String?,
      fcmToken: json['fcmToken'] as String?,
      pushEnabled: json['pushEnabled'] as bool? ?? true,
      linkedStudentIds: (json['linkedStudentIds'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      assignedClassIds: (json['assignedClassIds'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      isActive: json['isActive'] as bool? ?? true,
      loginId: json['loginId'] as String?,
      createdAt: json['createdAt'] is Timestamp
          ? (json['createdAt'] as Timestamp).toDate()
          : DateTime.now(),
    );
  }

  factory UserModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    data['uid'] = doc.id;
    return UserModel.fromJson(data);
  }

  Map<String, dynamic> toJson() {
    return {
      'uid': uid,
      'email': email,
      'phone': phone,
      'name': name,
      'role': role,
      'schoolId': schoolId,
      'fcmToken': fcmToken,
      'pushEnabled': pushEnabled,
      'linkedStudentIds': linkedStudentIds,
      'assignedClassIds': assignedClassIds,
      'isActive': isActive,
      'loginId': loginId,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }

  Map<String, dynamic> toFirestore() => toJson();

  UserModel copyWith({
    String? email,
    String? phone,
    String? name,
    String? role,
    String? schoolId,
    String? fcmToken,
    bool? pushEnabled,
    List<String>? linkedStudentIds,
    List<String>? assignedClassIds,
    bool? isActive,
    String? loginId,
  }) {
    return UserModel(
      uid: uid,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      name: name ?? this.name,
      role: role ?? this.role,
      schoolId: schoolId ?? this.schoolId,
      fcmToken: fcmToken ?? this.fcmToken,
      pushEnabled: pushEnabled ?? this.pushEnabled,
      linkedStudentIds: linkedStudentIds ?? this.linkedStudentIds,
      assignedClassIds: assignedClassIds ?? this.assignedClassIds,
      isActive: isActive ?? this.isActive,
      loginId: loginId ?? this.loginId,
      createdAt: createdAt,
    );
  }
}
