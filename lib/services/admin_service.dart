import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/dashboard_date_range.dart';

class AdminDashboardData {
  const AdminDashboardData({
    required this.companies,
    required this.employees,
    required this.routes,
    required this.users,
    required this.tripsToday,
  });

  final List<Map<String, dynamic>> companies;
  final List<Map<String, dynamic>> employees;
  final List<Map<String, dynamic>> routes;
  final List<Map<String, dynamic>> users;
  final int tripsToday;
}

class AdminService {
  const AdminService(this._client);

  final SupabaseClient _client;

  Future<AdminDashboardData> loadDashboardData() async {
    final companiesFuture = _client
        .from('companies')
        .select('id, name, request_cutoff_time, is_active, archived_at')
        .isFilter('archived_at', null)
        .order('name');
    final routesFuture = _client
        .from('routes')
        .select('id, name, origin, destination, is_active')
        .order('name');
    final employeesFuture = _client
        .from('employees')
        .select(
          'id, company_id, employee_number, identification_number, phone, '
          'email, invitation_status, invitation_sent_at, full_name, '
          'is_active, qr_token, archived_at',
        )
        .isFilter('archived_at', null)
        .order('full_name');
    final dayRange = dashboardDayRange(DateTime.now());
    final tripsTodayFuture = _client
        .from('trips')
        .select('id')
        .gte('occurred_at', dayRange.start.toUtc().toIso8601String())
        .lt('occurred_at', dayRange.endExclusive.toUtc().toIso8601String())
        .limit(1)
        .count(CountOption.exact);
    final usersResponseFuture = _client.functions.invoke(
      'admin-users',
      body: {'action': 'list'},
    );

    final companies = await companiesFuture;
    final routes = await routesFuture;
    final employees = await employeesFuture;
    final tripsToday = await tripsTodayFuture;
    final usersResponse = await usersResponseFuture;

    if (usersResponse.data is! Map ||
        (usersResponse.data as Map)['users'] is! List) {
      throw const FormatException('La respuesta de usuarios no es válida.');
    }
    final usersData = Map<String, dynamic>.from(usersResponse.data as Map);
    final users = List<Map<String, dynamic>>.from(
      (usersData['users'] as List).map(
        (user) => Map<String, dynamic>.from(user as Map),
      ),
    );

    return AdminDashboardData(
      companies: List<Map<String, dynamic>>.from(companies),
      employees: List<Map<String, dynamic>>.from(employees),
      routes: List<Map<String, dynamic>>.from(routes),
      users: users,
      tripsToday: tripsToday.count,
    );
  }
}
