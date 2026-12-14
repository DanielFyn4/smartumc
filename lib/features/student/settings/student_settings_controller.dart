import 'dart:async';

import 'package:flutter/material.dart';

import 'settings_persistence.dart';

enum StudentThemePreference { light, dark, system }

class TechnicalIssueDraft {
  const TechnicalIssueDraft({
    required this.category,
    required this.description,
    required this.submittedAt,
  });

  final String category;
  final String description;
  final DateTime submittedAt;
}

/// Persisted settings state shared across SmartUMC and student Settings pages.
class StudentSettingsController extends ChangeNotifier {
  bool _academicAnnouncements = true;
  bool _classScheduleChanges = true;
  bool _universityBulletins = true;
  bool _clubBulletins = true;
  StudentThemePreference _themePreference = StudentThemePreference.light;
  final List<TechnicalIssueDraft> _submittedIssues = [];

  bool get academicAnnouncements => _academicAnnouncements;
  bool get classScheduleChanges => _classScheduleChanges;
  bool get universityBulletins => _universityBulletins;
  bool get clubBulletins => _clubBulletins;
  StudentThemePreference get themePreference => _themePreference;
  ThemeMode get themeMode => switch (_themePreference) {
    StudentThemePreference.light => ThemeMode.light,
    StudentThemePreference.dark => ThemeMode.dark,
    StudentThemePreference.system => ThemeMode.system,
  };
  List<TechnicalIssueDraft> get submittedIssues =>
      List.unmodifiable(_submittedIssues);

  Future<void> loadPreferences() async {
    final saved = await loadSettingsMap();
    if (saved == null) return;
    final themeName = saved['theme'];
    if (themeName is String) {
      for (final option in StudentThemePreference.values) {
        if (option.name == themeName) {
          _themePreference = option;
          break;
        }
      }
    }
    if (saved['academicAnnouncements'] is bool) {
      _academicAnnouncements = saved['academicAnnouncements'] as bool;
    }
    if (saved['classScheduleChanges'] is bool) {
      _classScheduleChanges = saved['classScheduleChanges'] as bool;
    }
    if (saved['universityBulletins'] is bool) {
      _universityBulletins = saved['universityBulletins'] as bool;
    }
    if (saved['clubBulletins'] is bool) {
      _clubBulletins = saved['clubBulletins'] as bool;
    }
    notifyListeners();
  }

  void _persist() {
    unawaited(
      saveSettingsMap({
        'theme': _themePreference.name,
        'academicAnnouncements': _academicAnnouncements,
        'classScheduleChanges': _classScheduleChanges,
        'universityBulletins': _universityBulletins,
        'clubBulletins': _clubBulletins,
      }),
    );
  }

  void setAcademicAnnouncements(bool value) {
    if (_academicAnnouncements == value) return;
    _academicAnnouncements = value;
    notifyListeners();
    _persist();
  }

  void setClassScheduleChanges(bool value) {
    if (_classScheduleChanges == value) return;
    _classScheduleChanges = value;
    notifyListeners();
    _persist();
  }

  void setUniversityBulletins(bool value) {
    if (_universityBulletins == value) return;
    _universityBulletins = value;
    notifyListeners();
    _persist();
  }

  void setClubBulletins(bool value) {
    if (_clubBulletins == value) return;
    _clubBulletins = value;
    notifyListeners();
    _persist();
  }

  void setThemePreference(StudentThemePreference value) {
    if (_themePreference == value) return;
    _themePreference = value;
    notifyListeners();
    _persist();
  }

  void recordIssueReport({
    required String category,
    required String description,
    DateTime? now,
  }) {
    _submittedIssues.add(
      TechnicalIssueDraft(
        category: category,
        description: description.trim(),
        submittedAt: now ?? DateTime.now(),
      ),
    );
    notifyListeners();
  }
}
