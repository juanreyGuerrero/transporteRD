import 'package:supabase_flutter/supabase_flutter.dart';

class TripsService {
  const TripsService(this._client);

  static const int pageSize = 500;
  static const String tripColumns =
      'id, employee_id, created_by, route_id, destination_label, occurred_at, '
      'trip_type, requested_at, voided_at, voided_by, void_reason';

  final SupabaseClient _client;

  Future<List<Map<String, dynamic>>> fetchAllTrips() async {
    final trips = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += pageSize) {
      final page = await _client
          .from('trips')
          .select(tripColumns)
          .order('occurred_at', ascending: false)
          .range(offset, offset + pageSize - 1);
      final rows = List<Map<String, dynamic>>.from(
        page.map((row) => Map<String, dynamic>.from(row as Map)),
      );
      trips.addAll(rows);
      if (rows.length < pageSize) break;
    }
    return trips;
  }

  Future<List<Map<String, dynamic>>> fetchCompanyEmployees(
    String companyId,
  ) async {
    final rows = await _client
        .from('employees')
        .select(
          'id, employee_number, identification_number, full_name, phone, '
          'email, is_active',
        )
        .eq('company_id', companyId)
        .order('full_name');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<String?> fetchCompanyName(String companyId) async {
    final company = await _client
        .from('companies')
        .select('name')
        .eq('id', companyId)
        .maybeSingle();
    return company?['name'] as String?;
  }

  Future<List<Map<String, dynamic>>> fetchRoutes() async {
    final rows = await _client
        .from('routes')
        .select('id, name, origin, destination, is_active')
        .order('name');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<List<Map<String, dynamic>>> fetchCompanyProfiles(
    String companyId,
  ) async {
    final rows = await _client
        .from('profiles')
        .select('id, full_name')
        .eq('company_id', companyId);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> voidTrip({
    required String tripId,
    required String reason,
  }) {
    return _client.rpc(
      'void_trip',
      params: {'p_trip_id': tripId, 'p_reason': reason},
    );
  }
}
