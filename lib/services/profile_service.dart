import 'package:supabase_flutter/supabase_flutter.dart';

class ProfileService {
  const ProfileService(this._client);

  final SupabaseClient _client;

  Future<Map<String, dynamic>?> fetchProfile(String userId) {
    return _client
        .from('profiles')
        .select('id, full_name, company_id, employee_id, role, is_active')
        .eq('id', userId)
        .maybeSingle();
  }

  Future<String?> fetchActiveRole(String userId) async {
    final profile = await _client
        .from('profiles')
        .select('role, is_active')
        .eq('id', userId)
        .maybeSingle();
    if (profile?['is_active'] != true) return null;
    return profile?['role'] as String?;
  }

  Future<Map<String, dynamic>?> fetchPassengerIdentity(String userId) async {
    final profile = await _client
        .from('profiles')
        .select('employee_id')
        .eq('id', userId)
        .maybeSingle();
    final employeeId = profile?['employee_id'] as String?;
    if (employeeId == null) return null;
    return _client
        .from('employees')
        .select('id, employee_number, identification_number, full_name')
        .eq('id', employeeId)
        .maybeSingle();
  }
}
