import 'package:cloud_firestore/cloud_firestore.dart';

import '../app/firestore_paths.dart';
import '../models/class_model.dart';
import '../models/user_model.dart';
import '../utils/firestore_utils.dart';
import 'auth_service.dart';

/// Classes (Grade 1, 9th A, Matric B, Batch 2026 ...). Owner only.
class ClassService {
  Stream<List<ClassModel>> watchClasses(String schoolId) {
    return FirestorePaths.classes(schoolId).snapshots().map((snap) {
      final list = snap.docs.map(ClassModel.fromFirestore).toList();
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return list;
    });
  }

  Future<List<ClassModel>> loadClasses(String schoolId) async {
    try {
      final snap = await FirestorePaths.classes(schoolId).get();
      final list = snap.docs.map(ClassModel.fromFirestore).toList();
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return list;
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  Stream<ClassModel?> watchClass(String schoolId, String classId) {
    return FirestorePaths.classes(schoolId)
        .doc(classId)
        .snapshots()
        .map((s) => s.exists ? ClassModel.fromFirestore(s) : null);
  }

  /// Teachers of this institution (owner only: reads /users).
  Future<List<UserModel>> loadTeachers(String schoolId) async {
    try {
      final snap = await FirestorePaths.users
          .where('schoolId', isEqualTo: schoolId)
          .where('role', isEqualTo: UserRole.teacher)
          .get();
      final list = snap.docs
          .map(UserModel.fromFirestore)
          .where((u) => u.isActive)
          .toList();
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return list;
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Creates or edits a class in ONE batch. Changing the teacher also moves
  /// the classId between the two teachers' assignedClassIds (the field the
  /// security rules read). Editing never overwrites workingDays.
  Future<bool> saveClass({
    required String schoolId,
    ClassModel? existing,
    required String name,
    String? teacherId,
    required double monthlyFee,
  }) async {
    try {
      final ref = existing != null
          ? FirestorePaths.classes(schoolId).doc(existing.id)
          : FirestorePaths.classes(schoolId).doc();
      final classId = ref.id;
      final newTeacher = (teacherId == null || teacherId.isEmpty) ? null : teacherId;
      final oldRaw = existing?.teacherId;
      final oldTeacher = (oldRaw == null || oldRaw.isEmpty) ? null : oldRaw;

      final batch = FirebaseFirestore.instance.batch();
      if (existing == null) {
        batch.set(
          ref,
          ClassModel(
            id: classId,
            schoolId: schoolId,
            name: name.trim(),
            teacherId: newTeacher,
            monthlyFee: monthlyFee,
          ).toFirestore(),
        );
      } else {
        batch.update(
          ref,
          ClassModel(
            id: classId,
            schoolId: schoolId,
            name: name.trim(),
            teacherId: newTeacher,
            monthlyFee: monthlyFee,
            workingDays: existing.workingDays,
          ).toEditableFields(),
        );
      }

      if (oldTeacher != newTeacher) {
        if (oldTeacher != null) {
          batch.update(FirestorePaths.user(oldTeacher), {
            'assignedClassIds': FieldValue.arrayRemove([classId]),
          });
        }
        if (newTeacher != null) {
          batch.update(FirestorePaths.user(newTeacher), {
            'assignedClassIds': FieldValue.arrayUnion([classId]),
          });
        }
      }
      return await FirestoreUtils.commit(batch);
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Deletes a class only if it has no ACTIVE students.
  Future<bool> deleteClass(String schoolId, ClassModel cls) async {
    try {
      final students = await FirestorePaths.studentSummaries(schoolId)
          .where('classId', isEqualTo: cls.id)
          .where('isActive', isEqualTo: true)
          .limit(1)
          .get();
      if (students.docs.isNotEmpty) {
        throw const AppAuthException('err_class_has_students');
      }
      final batch = FirebaseFirestore.instance.batch();
      batch.delete(FirestorePaths.classes(schoolId).doc(cls.id));
      final teacher = cls.teacherId;
      if (teacher != null && teacher.isNotEmpty) {
        batch.update(FirestorePaths.user(teacher), {
          'assignedClassIds': FieldValue.arrayRemove([cls.id]),
        });
      }
      return await FirestoreUtils.commit(batch);
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }
}
