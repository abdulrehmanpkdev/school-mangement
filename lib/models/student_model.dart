import 'package:cloud_firestore/cloud_firestore.dart';

class StudentModel {
  final String id;
  final String name;
  final String fatherName;
  final String classId;
  final String rollNumber;
  final DateTime? dob;
  final String fatherPhone; // normalized as +92XXXXXXXXXX
  final String? motherPhone;
  final String address;
  final double monthlyFee;
  final DateTime admissionDate;
  final bool active;
  final String? linkedParentUserId; // set once a parent account matches this student

  StudentModel({
    required this.id,
    required this.name,
    required this.fatherName,
    required this.classId,
    required this.rollNumber,
    this.dob,
    required this.fatherPhone,
    this.motherPhone,
    required this.address,
    required this.monthlyFee,
    required this.admissionDate,
    this.active = true,
    this.linkedParentUserId,
  });

  /// Initials shown in a CircleAvatar (no photo upload = no Cloud Storage).
  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  factory StudentModel.fromJson(Map<String, dynamic> json) {
    return StudentModel(
      id: json['id'] as String,
      name: json['name'] as String? ?? '',
      fatherName: json['fatherName'] as String? ?? '',
      classId: json['classId'] as String? ?? '',
      rollNumber: json['rollNumber'] as String? ?? '',
      dob: json['dob'] is Timestamp ? (json['dob'] as Timestamp).toDate() : null,
      fatherPhone: json['fatherPhone'] as String? ?? '',
      motherPhone: json['motherPhone'] as String?,
      address: json['address'] as String? ?? '',
      monthlyFee: (json['monthlyFee'] as num?)?.toDouble() ?? 0,
      admissionDate: json['admissionDate'] is Timestamp
          ? (json['admissionDate'] as Timestamp).toDate()
          : DateTime.now(),
      active: json['active'] as bool? ?? true,
      linkedParentUserId: json['linkedParentUserId'] as String?,
    );
  }

  factory StudentModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    data['id'] = doc.id;
    return StudentModel.fromJson(data);
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'fatherName': fatherName,
      'classId': classId,
      'rollNumber': rollNumber,
      'dob': dob != null ? Timestamp.fromDate(dob!) : null,
      'fatherPhone': fatherPhone,
      'motherPhone': motherPhone,
      'address': address,
      'monthlyFee': monthlyFee,
      'admissionDate': Timestamp.fromDate(admissionDate),
      'active': active,
      'linkedParentUserId': linkedParentUserId,
    };
  }

  Map<String, dynamic> toFirestore() => toJson();

  StudentModel copyWith({
    String? name,
    String? fatherName,
    String? classId,
    String? rollNumber,
    DateTime? dob,
    String? fatherPhone,
    String? motherPhone,
    String? address,
    double? monthlyFee,
    DateTime? admissionDate,
    bool? active,
    String? linkedParentUserId,
  }) {
    return StudentModel(
      id: id,
      name: name ?? this.name,
      fatherName: fatherName ?? this.fatherName,
      classId: classId ?? this.classId,
      rollNumber: rollNumber ?? this.rollNumber,
      dob: dob ?? this.dob,
      fatherPhone: fatherPhone ?? this.fatherPhone,
      motherPhone: motherPhone ?? this.motherPhone,
      address: address ?? this.address,
      monthlyFee: monthlyFee ?? this.monthlyFee,
      admissionDate: admissionDate ?? this.admissionDate,
      active: active ?? this.active,
      linkedParentUserId: linkedParentUserId ?? this.linkedParentUserId,
    );
  }
}
