import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/models/pm_company.dart';

class PmCompaniesNotifier extends StateNotifier<List<PmCompany>> {
  static const String _customCompaniesKey = 'pm_custom_companies_v1';

  PmCompaniesNotifier() : super(PmCompany.defaultCompanies) {
    _loadSavedCompanies();
  }

  static bool isDefaultCompany(String id) {
    return PmCompany.defaultCompanies.any((c) => c.id == id);
  }

  Future<void> _loadSavedCompanies() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_customCompaniesKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw) as List<dynamic>;
      final custom = decoded
          .whereType<Map>()
          .map((e) => PmCompany.fromJson(Map<String, dynamic>.from(e)))
          .where((c) => c.id.isNotEmpty && !isDefaultCompany(c.id))
          .toList();
      if (custom.isNotEmpty) {
        state = [...PmCompany.defaultCompanies, ...custom];
      }
    } catch (_) {}
  }

  Future<void> _saveCustomCompanies() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final custom = state
          .where((c) => !isDefaultCompany(c.id))
          .map((c) => c.toJson())
          .toList();
      await prefs.setString(_customCompaniesKey, jsonEncode(custom));
    } catch (_) {}
  }

  void addCompany(PmCompany company) {
    if (state.any((c) => c.id == company.id)) return;
    state = [...state, company];
    _saveCustomCompanies();
  }

  void removeCompany(String id) {
    if (state.length <= 1 || isDefaultCompany(id)) return;
    state = state.where((c) => c.id != id).toList();
    _saveCustomCompanies();
  }
}

final pmCompaniesListProvider = StateNotifierProvider<PmCompaniesNotifier, List<PmCompany>>((ref) {
  return PmCompaniesNotifier();
});

class PmActiveCompanyNotifier extends StateNotifier<PmCompany> {
  PmActiveCompanyNotifier() : super(PmCompany.defaultCompanies.first);

  void setCompany(PmCompany company) {
    state = company;
  }
}

final pmActiveCompanyProvider = StateNotifierProvider<PmActiveCompanyNotifier, PmCompany>((ref) {
  return PmActiveCompanyNotifier();
});
