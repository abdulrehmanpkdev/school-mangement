import 'package:flutter/material.dart';
import '../models/school_model.dart';

/// Loading/creating a school profile is implemented in Module 2.
/// This provider caches the current institution's profile app-wide so
/// screens don't each re-fetch it.
class SchoolProvider extends ChangeNotifier {
  SchoolModel? _school;
  bool _isLoading = false;

  SchoolModel? get school => _school;
  bool get isLoading => _isLoading;
  bool get hasSchool => _school != null;

  void setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  void setSchool(SchoolModel? school) {
    _school = school;
    notifyListeners();
  }

  void clear() {
    _school = null;
    notifyListeners();
  }
}
