import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../app/firestore_paths.dart';
import '../models/class_model.dart';
import '../models/user_model.dart';
import 'auth_service.dart';

/// Owner-only helpers for the Team screen (list, activate/deactivate,
/// class assignment, password-reset email). Creating the login itself is
/// AuthService.createTeamMember.
class TeamService {
  /// Live list of this institution's teachers and staff (owner reads
  /// /users where schoolId == own; needs the (schoolId, role) index).
  Stream<List<UserModel>> watchMembers(String schoolId) {
    return FirestorePaths.users
        .where('schoolId', isEqualTo: schoolId)
        .where('role', whereIn: [UserRole.teacher, UserRole.staff])
        .snapshots()
        .map((snap) {
      final list = snap.docs.map(UserModel.fromFirestore).toList();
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

  Future<void> setActive(String uid, bool active) async {
    try {
      await FirestorePaths.user(uid).update({'isActive': active});
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  Future<void> sendPasswordReset(String email) async {
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email.trim());
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }

  /// Sets the classes a teacher may mark/enter marks for. In ONE batch it
  /// updates the teacher's assignedClassIds (what the security rules read)
  /// and each affected class's teacherId; a class moved from another
  /// teacher is also removed from that teacher's list.
  Future<void> setAssignedClasses({
    required String schoolId,
    required UserModel member,
    required Set<String> newIds,
    required List<ClassModel> classes,
  }) async {
    try {
      final batch = FirebaseFirestore.instance.batch();
      batch.update(
          FirestorePaths.user(member.uid), {'assignedClassIds': newIds.toList()});

      for (final c in classes) {
        final classRef = FirestorePaths.classes(schoolId).doc(c.id);
        if (newIds.contains(c.id) && c.teacherId != member.uid) {
          batch.update(classRef, {'teacherId': member.uid});
          final previous = c.teacherId;
          if (previous != null && previous.isNotEmpty && previous != member.uid) {
            batch.update(FirestorePaths.user(previous), {
              'assignedClassIds': FieldValue.arrayRemove([c.id]),
            });
          }
        } else if (!newIds.contains(c.id) && c.teacherId == member.uid) {
          batch.update(classRef, {'teacherId': null});
        }
      }
      await batch.commit();
    } catch (e) {
      throw AuthService.mapError(e);
    }
  }
}
