import 'package:cloud_firestore/cloud_firestore.dart';

class ParentCredentialStatus {
  static const String pending = 'pending';
  static const String active = 'active';
  static const String error = 'error';
}

/// /schools/{schoolId}/parent_credentials/{studentId}
///
/// Parent ID + password for one student. The password is stored as plain
/// text ON PURPOSE so owner/teachers can copy it (see Module 4A). It must
/// never be printed, logged, or copied into any other document.
/// Module 3 only creates these with status 'pending'; Module 4A adds syncing
/// (creating the Firebase Auth account), editing and the screens.
class ParentCredentialModel {
  final String studentId; // also the document id
  final String studentName;
  final String classId;
  final String rollNumber;
  final String parentLoginId; // e.g. ALF482139
  final String password;
  final String status; // pending | active | error
  final String? errorMessage;
  final String? linkedUid;
  final String? shareWithStudentId;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? updatedBy;

  const ParentCredentialModel({
    required this.studentId,
    required this.studentName,
    required this.classId,
    required this.rollNumber,
    required this.parentLoginId,
    required this.password,
    this.status = ParentCredentialStatus.pending,
    this.errorMessage,
    this.linkedUid,
    this.shareWithStudentId,
    this.createdAt,
    this.updatedAt,
    this.updatedBy,
  });

  static DateTime? _date(dynamic v) => v is Timestamp ? v.toDate() : null;

  ParentCredentialModel copyWith({
    String? parentLoginId,
    String? password,
    String? status,
    String? linkedUid,
  }) {
    return ParentCredentialModel(
      studentId: studentId,
      studentName: studentName,
      classId: classId,
      rollNumber: rollNumber,
      parentLoginId: parentLoginId ?? this.parentLoginId,
      password: password ?? this.password,
      status: status ?? this.status,
      errorMessage: errorMessage,
      linkedUid: linkedUid ?? this.linkedUid,
      shareWithStudentId: shareWithStudentId,
      createdAt: createdAt,
      updatedAt: updatedAt,
      updatedBy: updatedBy,
    );
  }

  factory ParentCredentialModel.fromJson(Map<String, dynamic> json) {
    return ParentCredentialModel(
      studentId: json['studentId'] as String? ?? '',
      studentName: json['studentName'] as String? ?? '',
      classId: json['classId'] as String? ?? '',
      rollNumber: json['rollNumber'] as String? ?? '',
      parentLoginId: json['parentLoginId'] as String? ?? '',
      password: json['password'] as String? ?? '',
      status: json['status'] as String? ?? ParentCredentialStatus.pending,
      errorMessage: json['errorMessage'] as String?,
      linkedUid: json['linkedUid'] as String?,
      shareWithStudentId: json['shareWithStudentId'] as String?,
      createdAt: _date(json['createdAt']),
      updatedAt: _date(json['updatedAt']),
      updatedBy: json['updatedBy'] as String?,
    );
  }

  factory ParentCredentialModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    data['studentId'] = doc.id;
    return ParentCredentialModel.fromJson(data);
  }

  Map<String, dynamic> toJson() => {
        'studentId': studentId,
        'studentName': studentName,
        'classId': classId,
        'rollNumber': rollNumber,
        'parentLoginId': parentLoginId,
        'password': password,
        'status': status,
        'errorMessage': errorMessage,
        'linkedUid': linkedUid,
        'shareWithStudentId': shareWithStudentId,
        'createdAt': createdAt != null ? Timestamp.fromDate(createdAt!) : null,
        'updatedAt': updatedAt != null ? Timestamp.fromDate(updatedAt!) : null,
        'updatedBy': updatedBy,
      };

  /// For creating the document (server timestamps).
  Map<String, dynamic> toFirestore() => {
        ...toJson(),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      };
}
