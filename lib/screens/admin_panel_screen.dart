import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme/app_theme.dart';
import '../utils/dashboard_date_range.dart';
import '../utils/employee_directory_filter.dart';
import '../widgets/app_components.dart';
import 'qr_check_in_screen.dart';
import 'trip_history_screen.dart';

class AdminPanelScreen extends StatefulWidget {
  const AdminPanelScreen({
    super.key,
    required this.client,
    this.isGlobalAdmin = true,
  });

  final SupabaseClient client;
  final bool isGlobalAdmin;

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen> {
  List<Map<String, dynamic>> _companies = [];
  List<Map<String, dynamic>> _employees = [];
  List<Map<String, dynamic>> _routes = [];
  List<Map<String, dynamic>> _users = [];
  final _employeeSearchController = TextEditingController();
  String? _employeeCompanyFilter;
  String? _employeeStatusFilter;
  String _selectedSection = 'dashboard';
  int _tripsToday = 0;
  Map<String, dynamic>? _latestTrip;
  bool _isLoading = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    unawaited(_loadData());
  }

  @override
  void dispose() {
    _employeeSearchController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      final companies = await widget.client
          .from('companies')
          .select('id, name, request_cutoff_time, is_active')
          .order('name');
      final routes = await widget.client
          .from('routes')
          .select('id, name, origin, destination, is_active')
          .order('name');
      final employees = await widget.client
          .from('employees')
          .select(
            'id, company_id, employee_number, full_name, is_active, qr_token',
          )
          .order('full_name');
      final dayRange = dashboardDayRange(DateTime.now());
      final tripsToday = await widget.client
          .from('trips')
          .select('id')
          .gte('occurred_at', dayRange.start.toUtc().toIso8601String())
          .lt('occurred_at', dayRange.endExclusive.toUtc().toIso8601String())
          .limit(1)
          .count(CountOption.exact);
      final latestTrips = await widget.client
          .from('trips')
          .select('employee_id, route_id, occurred_at, trip_type')
          .order('occurred_at', ascending: false)
          .limit(1);
      final usersResponse = await widget.client.functions.invoke(
        'admin-users',
        body: {'action': 'list'},
      );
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

      if (!mounted) return;
      setState(() {
        _companies = List<Map<String, dynamic>>.from(companies);
        _employees = List<Map<String, dynamic>>.from(employees);
        _routes = List<Map<String, dynamic>>.from(routes);
        _users = users;
        _tripsToday = tripsToday.count;
        _latestTrip = latestTrips.isEmpty
            ? null
            : Map<String, dynamic>.from(latestTrips.first);
        _isLoading = false;
      });
    } on PostgrestException catch (error) {
      _setLoadError(error.message);
    } on FunctionException catch (error) {
      _setLoadError(error.toString());
    } on FormatException catch (error) {
      _setLoadError(error.message);
    }
  }

  void _setLoadError(String message) {
    if (!mounted) return;
    setState(() {
      _loadError = message;
      _isLoading = false;
    });
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _saveCompany(
    Map<String, dynamic>? company,
    String name,
    String cutoff,
    bool isActive,
  ) async {
    final values = {
      'name': name,
      'request_cutoff_time': cutoff,
      'is_active': isActive,
    };
    if (company == null) {
      await widget.client.from('companies').insert(values);
    } else {
      await widget.client
          .from('companies')
          .update(values)
          .eq('id', company['id'] as String);
    }
    await _loadData();
  }

  Future<void> _saveRoute(
    Map<String, dynamic>? route,
    String name,
    String origin,
    String destination,
    bool isActive,
  ) async {
    final values = {
      'name': name,
      'origin': origin,
      'destination': destination,
      'is_active': isActive,
    };
    if (route == null) {
      await widget.client.from('routes').insert(values);
    } else {
      await widget.client
          .from('routes')
          .update(values)
          .eq('id', route['id'] as String);
    }
    await _loadData();
  }

  Future<void> _saveEmployee(
    Map<String, dynamic>? employee,
    String companyId,
    String employeeNumber,
    String fullName,
    bool isActive,
  ) async {
    final values = {
      'company_id': companyId,
      'employee_number': employeeNumber,
      'full_name': fullName,
      'is_active': isActive,
    };
    if (employee == null) {
      await widget.client.from('employees').insert(values);
    } else {
      await widget.client
          .from('employees')
          .update(values)
          .eq('id', employee['id'] as String);
    }
    await _loadData();
  }

  bool _employeeHasLogin(String employeeId) {
    return _users.any((user) {
      final profile = user['profile'];
      return profile is Map && profile['employee_id'] == employeeId;
    });
  }

  Future<void> _showEmployeeDialog([Map<String, dynamic>? employee]) async {
    await showDialog<void>(
      context: context,
      builder: (context) => _EmployeeDialog(
        employee: employee,
        companies: _companies,
        canChangeCompany:
            employee == null || !_employeeHasLogin(employee['id'] as String),
        onSave: (companyId, number, name, isActive) =>
            _saveEmployee(employee, companyId, number, name, isActive),
      ),
    );
  }

  Future<void> _showEmployeeQr(Map<String, dynamic> employee) async {
    final token = employee['qr_token'] as String?;
    if (token == null || token.isEmpty) {
      _showError('Este empleado todavía no tiene un QR asignado.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('QR del empleado'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              employee['full_name'] as String,
              textAlign: TextAlign.center,
              style: Theme.of(dialogContext).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Código ${employee['employee_number']}',
              style: Theme.of(dialogContext).textTheme.bodyMedium
                  ?.copyWith(color: AppColors.mutedText),
            ),
            const SizedBox(height: AppSpacing.lg),
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppRadius.card),
                border: Border.all(color: AppColors.border),
              ),
              child: QrImageView(
                data: 'transporter-employee:$token',
                size: 220,
                backgroundColor: Colors.white,
                errorCorrectionLevel: QrErrorCorrectLevel.M,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            const Text(
              'Este código solo contiene un identificador aleatorio. '
              'No lo compartas públicamente.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.mutedText),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  Future<void> _setEmployeeActive(
    Map<String, dynamic> employee,
    bool isActive,
  ) async {
    try {
      await widget.client
          .from('employees')
          .update({'is_active': isActive})
          .eq('id', employee['id'] as String);
      await _loadData();
    } on PostgrestException catch (error) {
      final message = error.code == '23505'
          ? 'No se puede activar: ya existe un empleado activo con ese código en la empresa.'
          : error.message;
      _showError('No se pudo actualizar el empleado: $message');
    }
  }

  List<Map<String, dynamic>> get _filteredEmployees {
    return filterEmployees(
      employees: _employees,
      companies: _companies,
      searchTerm: _employeeSearchController.text,
      companyId: _employeeCompanyFilter,
      status: _employeeStatusFilter,
    );
  }

  Future<void> _saveUser(
    Map<String, dynamic>? user,
    String email,
    String fullName,
    String companyId,
    String role,
    String? employeeId,
    bool isActive,
  ) async {
    final userId = user?['id'] as String?;
    await widget.client.functions.invoke(
      'admin-users',
      body: userId == null
          ? {
              'action': 'invite',
              'email': email,
              'full_name': fullName,
              'company_id': companyId,
              'role': role,
              'employee_id': employeeId,
            }
          : {
              'action': 'save-profile',
              'user_id': userId,
              'full_name': fullName,
              'company_id': companyId,
              'role': role,
              'employee_id': employeeId,
              'is_active': isActive,
            },
    );
    await _loadData();
  }

  Future<void> _setCompanyActive(
    Map<String, dynamic> company,
    bool isActive,
  ) async {
    try {
      await widget.client
          .from('companies')
          .update({'is_active': isActive})
          .eq('id', company['id'] as String);
      await _loadData();
    } on PostgrestException catch (error) {
      _showError('No se pudo actualizar la empresa: ${error.message}');
    }
  }

  Future<void> _setRouteActive(
    Map<String, dynamic> route,
    bool isActive,
  ) async {
    try {
      await widget.client
          .from('routes')
          .update({'is_active': isActive})
          .eq('id', route['id'] as String);
      await _loadData();
    } on PostgrestException catch (error) {
      _showError('No se pudo actualizar la ruta: ${error.message}');
    }
  }

  Future<void> _showCompanyDialog([Map<String, dynamic>? company]) async {
    await showDialog<void>(
      context: context,
      builder: (context) => _CompanyDialog(
        company: company,
        onSave: (name, cutoff, isActive) =>
            _saveCompany(company, name, cutoff, isActive),
      ),
    );
  }

  Future<void> _showRouteDialog([Map<String, dynamic>? route]) async {
    await showDialog<void>(
      context: context,
      builder: (context) => _RouteDialog(
        route: route,
        onSave: (name, origin, destination, isActive) =>
            _saveRoute(route, name, origin, destination, isActive),
      ),
    );
  }

  Future<void> _showUserDialog([Map<String, dynamic>? user]) async {
    final activeCompanies = _companies
        .where((company) => company['is_active'] == true)
        .toList();
    await showDialog<void>(
      context: context,
      builder: (context) => _UserDialog(
        user: user,
        companies: activeCompanies,
        employees: _employees,
        onSave: (email, fullName, companyId, role, employeeId, isActive) =>
            _saveUser(
              user,
              email,
              fullName,
              companyId,
              role,
              employeeId,
              isActive,
            ),
      ),
    );
  }

  Future<void> _signOut() async {
    try {
      await widget.client.auth.signOut();
    } on AuthException catch (error) {
      _showError('No se pudo cerrar sesión: ${error.message}');
    }
  }

  Widget _companiesTab() {
    return Scaffold(
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: AppSectionHeader(
              title: 'Empresas',
              description: 'Administra las empresas cliente y sus horarios.',
            ),
          ),
          Expanded(
            child: _companies.isEmpty
                ? const AppStatePanel(
                    title: 'Aún no hay empresas',
                    message: 'Agrega una empresa para comenzar a organizar el servicio.',
                    icon: Icons.business_outlined,
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.sm,
                      AppSpacing.lg,
                      96,
                    ),
                    itemCount: _companies.length,
                    itemBuilder: (context, index) {
                      final company = _companies[index];
                      final active = company['is_active'] == true;
                      return Card(
                        child: ListTile(
                          leading: const CircleAvatar(
                            child: Icon(Icons.business_outlined),
                          ),
                          title: Text(company['name'] as String),
                          subtitle: Text(
                            'Cierre de solicitudes: '
                            '${(company['request_cutoff_time'] as String).substring(0, 5)}'
                            '${active ? '' : ' · Inactiva'}',
                          ),
                          trailing: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              IconButton(
                                tooltip: 'Editar empresa',
                                onPressed: () => _showCompanyDialog(company),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                              Switch(
                                value: active,
                                onChanged: (value) =>
                                    _setCompanyActive(company, value),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showCompanyDialog(),
        icon: const Icon(Icons.add_business_outlined),
        label: const Text('Nueva empresa'),
      ),
    );
  }

  Widget _employeesTab() {
    final employees = _filteredEmployees;
    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppSectionHeader(
                  title: 'Directorio de empleados',
                  description: 'Busca y administra empleados de las empresas.',
                ),
                const SizedBox(height: AppSpacing.lg),
                TextField(
                  controller: _employeeSearchController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Buscar por código, nombre o empresa',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _employeeSearchController.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Limpiar búsqueda',
                            onPressed: () {
                              _employeeSearchController.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.close),
                          ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    if (widget.isGlobalAdmin)
                      SizedBox(
                        width: 220,
                        child: DropdownButtonFormField<String>(
                          initialValue: _employeeCompanyFilter ?? '',
                          decoration: const InputDecoration(
                            labelText: 'Empresa',
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: '',
                              child: Text('Todas las empresas'),
                            ),
                            for (final company in _companies)
                              DropdownMenuItem(
                                value: company['id'] as String,
                                child: Text(
                                  company['name'] as String,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (value) => setState(
                            () => _employeeCompanyFilter = value == ''
                                ? null
                                : value,
                          ),
                        ),
                      ),
                    SizedBox(
                      width: 180,
                      child: DropdownButtonFormField<String>(
                        initialValue: _employeeStatusFilter ?? '',
                        decoration: const InputDecoration(labelText: 'Estado'),
                        items: const [
                          DropdownMenuItem(value: '', child: Text('Todos')),
                          DropdownMenuItem(
                            value: 'active',
                            child: Text('Activos'),
                          ),
                          DropdownMenuItem(
                            value: 'inactive',
                            child: Text('Inactivos'),
                          ),
                        ],
                        onChanged: (value) => setState(
                          () => _employeeStatusFilter = value == ''
                              ? null
                              : value,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: employees.isEmpty
                ? Center(
                    child: Text(
                      _employees.isEmpty
                          ? 'Todavía no hay empleados.'
                          : 'No hay empleados que coincidan con los filtros.',
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                    itemCount: employees.length,
                    itemBuilder: (context, index) {
                      final employee = employees[index];
                      final company = _companies.where(
                        (item) => item['id'] == employee['company_id'],
                      );
                      final companyName = company.isEmpty
                          ? 'Empresa no disponible'
                          : company.first['name'] as String;
                      final active = employee['is_active'] == true;
                      return Card(
                        child: ListTile(
                          leading: const Icon(Icons.badge_outlined),
                          title: Text(employee['full_name'] as String),
                          subtitle: Text(
                            'Código: ${employee['employee_number']} · '
                            '$companyName · ${active ? 'Activo' : 'Inactivo'}',
                          ),
                          trailing: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              IconButton(
                                tooltip: active
                                    ? 'Mostrar QR del empleado'
                                    : 'Reactiva el empleado para usar su QR',
                                onPressed: active
                                    ? () => _showEmployeeQr(employee)
                                    : null,
                                icon: const Icon(Icons.qr_code_2_rounded),
                              ),
                              IconButton(
                                tooltip: 'Editar empleado',
                                onPressed: () => _showEmployeeDialog(employee),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                              Switch(
                                value: active,
                                onChanged: (value) =>
                                    _setEmployeeActive(employee, value),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _companies.any((company) => company['is_active'] == true)
            ? () => _showEmployeeDialog()
            : null,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Agregar empleado'),
      ),
    );
  }

  Widget _dashboardTab() {
    final activeCompanies = _companies
        .where((company) => company['is_active'] == true)
        .length;
    final activeEmployees = _employees
        .where((employee) => employee['is_active'] == true)
        .length;
    final employee = _employees.where(
      (item) => item['id'] == _latestTrip?['employee_id'],
    );
    final route = _routes.where(
      (item) => item['id'] == _latestTrip?['route_id'],
    );
    final localTime = _latestTrip == null
        ? null
        : DateTime.parse(_latestTrip!['occurred_at'] as String).toLocal();
    final employeeName = employee.isEmpty
        ? 'Empleado no disponible'
        : employee.first['full_name'] as String;
    final routeName = route.isEmpty
        ? 'Ruta no disponible'
        : route.first['name'] as String;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const AppSectionHeader(
          title: 'Resumen de la operación',
          description:
              'Traslados de hoy según la hora local de este dispositivo.',
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final metricWidth = constraints.maxWidth < 520
                ? constraints.maxWidth
                : (constraints.maxWidth - 12) / 2;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: metricWidth,
                  child: _dashboardMetric(
                    'Traslados registrados hoy',
                    _tripsToday,
                    Icons.route_outlined,
                  ),
                ),
                SizedBox(
                  width: metricWidth,
                  child: _dashboardMetric(
                    widget.isGlobalAdmin
                        ? 'Empresas activas'
                        : 'Empleados activos',
                    widget.isGlobalAdmin ? activeCompanies : activeEmployees,
                    widget.isGlobalAdmin
                        ? Icons.business_outlined
                        : Icons.people_outline,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.schedule_outlined),
            title: const Text('Último turno registrado'),
            subtitle: Text(
              _latestTrip == null
                  ? 'Todavía no hay traslados registrados.'
                  : '$employeeName · $routeName\n'
                        '${_latestTrip!['trip_type']} · '
                        '${_formatDashboardDateTime(localTime!)}',
            ),
            isThreeLine: _latestTrip != null,
          ),
        ),
      ],
    );
  }

  Widget _dashboardMetric(String label, int value, IconData icon) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(icon, color: AppColors.navy),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$value',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  Text(label),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDashboardDateTime(DateTime value) {
    final date =
        '${value.day.toString().padLeft(2, '0')}/'
        '${value.month.toString().padLeft(2, '0')}/${value.year}';
    final time =
        '${value.hour.toString().padLeft(2, '0')}:'
        '${value.minute.toString().padLeft(2, '0')}';
    return '$date $time';
  }

  Widget _usersTab() {
    final currentUserId = widget.client.auth.currentUser?.id;
    return Scaffold(
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: AppSectionHeader(
              title: 'Usuarios y permisos',
              description: 'Invita y administra el acceso al sistema.',
            ),
          ),
          Expanded(
            child: _users.isEmpty
                ? const AppStatePanel(
                    title: 'Aún no hay usuarios',
                    message:
                        'Invita a una persona para darle acceso al sistema.',
                    icon: Icons.people_outline_rounded,
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    itemCount: _users.length,
                    itemBuilder: (context, index) {
                      final user = _users[index];
                      final profile = user['profile'] == null
                          ? null
                          : Map<String, dynamic>.from(user['profile'] as Map);
                      final role = profile?['role'] as String?;
                      final globalAdmin = role == 'global_admin';
                      final isCurrentUser = user['id'] == currentUserId;
                      final canEdit = !globalAdmin && !isCurrentUser;
                      final company = _companies.where(
                        (item) => item['id'] == profile?['company_id'],
                      );
                      final companyName = company.isEmpty
                          ? 'Sin empresa'
                          : company.first['name'] as String;
                      final email = user['email'] as String? ?? 'Sin correo';
                      final fullName = profile?['full_name'] as String?;
                      final active = profile?['is_active'] == true;
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            child: Icon(
                              globalAdmin
                                  ? Icons.admin_panel_settings_outlined
                                  : Icons.person_outline,
                            ),
                          ),
                          title: Text(
                            fullName?.isNotEmpty == true ? fullName! : email,
                          ),
                          subtitle: Text(
                            '$email\n${role ?? 'Sin perfil'} · $companyName'
                            '${profile == null
                                ? ''
                                : active
                                ? ''
                                : ' · Inactivo'}',
                          ),
                          isThreeLine: true,
                          trailing: IconButton(
                            tooltip: globalAdmin
                                ? 'Perfil de administrador global protegido'
                                : 'Editar perfil',
                            onPressed: canEdit
                                ? () => _showUserDialog(user)
                                : null,
                            icon: const Icon(Icons.edit_outlined),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _companies.any((company) => company['is_active'] == true)
            ? () => _showUserDialog()
            : null,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Invitar usuario'),
      ),
    );
  }

  Widget _routesTab() {
    return Scaffold(
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: AppSectionHeader(
              title: 'Rutas',
              description: 'Mantén actualizados los recorridos disponibles.',
            ),
          ),
          Expanded(
            child: _routes.isEmpty
                ? const AppStatePanel(
                    title: 'Aún no hay rutas',
                    message: 'Crea una ruta para habilitarla en los traslados.',
                    icon: Icons.alt_route_rounded,
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    itemCount: _routes.length,
                    itemBuilder: (context, index) {
                      final route = _routes[index];
                      final active = route['is_active'] == true;
                      return Card(
                        child: ListTile(
                          leading: const CircleAvatar(
                            child: Icon(Icons.alt_route_rounded),
                          ),
                          title: Text(route['name'] as String),
                          subtitle: Text(
                            '${route['origin']} → ${route['destination']}'
                            '${active ? '' : ' · Inactiva'}',
                          ),
                          trailing: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              IconButton(
                                tooltip: 'Editar ruta',
                                onPressed: () => _showRouteDialog(route),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                              Switch(
                                value: active,
                                onChanged: (value) =>
                                    _setRouteActive(route, value),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showRouteDialog(),
        icon: const Icon(Icons.add_road),
        label: const Text('Nueva ruta'),
      ),
    );
  }

  List<_AdminDestination> get _destinations => [
    const _AdminDestination(
      id: 'dashboard',
      label: 'Dashboard',
      icon: Icons.dashboard_outlined,
    ),
    const _AdminDestination(
      id: 'trips',
      label: 'Traslados',
      icon: Icons.route_outlined,
    ),
    const _AdminDestination(
      id: 'scan',
      label: 'Escanear QR',
      icon: Icons.qr_code_scanner_rounded,
    ),
    if (widget.isGlobalAdmin)
      const _AdminDestination(
        id: 'companies',
        label: 'Empresas',
        icon: Icons.business_outlined,
      ),
    const _AdminDestination(
      id: 'employees',
      label: 'Empleados',
      icon: Icons.badge_outlined,
    ),
    const _AdminDestination(
      id: 'routes',
      label: 'Rutas',
      icon: Icons.alt_route_rounded,
    ),
    const _AdminDestination(
      id: 'users',
      label: 'Usuarios',
      icon: Icons.people_outline,
    ),
    const _AdminDestination(
      id: 'reports',
      label: 'Reportes',
      icon: Icons.bar_chart_outlined,
    ),
  ];

  void _selectSection(_AdminDestination destination, {required bool close}) {
    setState(() => _selectedSection = destination.id);
    if (close) Navigator.of(context).pop();
  }

  Widget _navigationPanel({required bool drawer}) {
    final selected = _selectedSection;
    return Container(
      width: 252,
      color: AppColors.surface,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.navy,
                      borderRadius: BorderRadius.circular(AppRadius.control),
                    ),
                    child: const Icon(
                      Icons.directions_bus_rounded,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'TransporteRD',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          widget.isGlobalAdmin
                              ? 'Administración global'
                              : 'Administración de empresa',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: AppColors.mutedText),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                children: [
                  for (final destination in _destinations)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: ListTile(
                        selected: selected == destination.id,
                        selectedTileColor: AppColors.blue.withValues(
                          alpha: 0.1,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppRadius.control,
                          ),
                        ),
                        leading: Icon(
                          destination.icon,
                          color: selected == destination.id
                              ? AppColors.blue
                              : AppColors.mutedText,
                        ),
                        title: Text(destination.label),
                        onTap: () => _selectSection(destination, close: drawer),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionBody() {
    return switch (_selectedSection) {
      'trips' when !widget.isGlobalAdmin => TripHistoryScreen(
        client: widget.client,
        showAppBar: false,
      ),
      'trips' => const Scaffold(
        body: AppStatePanel(
          title: 'Historial global no disponible',
          message:
              'El historial actual está limitado a cada empresa. '
              'No se ha añadido una vista global de traslados.',
          icon: Icons.route_outlined,
        ),
      ),
      'scan' => QrCheckInScreen(
        client: widget.client,
        showAppBar: false,
        onTripRegistered: () => unawaited(_loadData()),
      ),
      'companies' when widget.isGlobalAdmin => _companiesTab(),
      'employees' => _employeesTab(),
      'routes' => _routesTab(),
      'users' => _usersTab(),
      'reports' => const Scaffold(
        body: AppStatePanel(
          title: 'Reportes independientes no disponibles',
          message:
              'Puedes filtrar los traslados y exportarlos a CSV desde la '
              'sección Traslados.',
          icon: Icons.bar_chart_outlined,
        ),
      ),
      _ => _dashboardTab(),
    };
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: AppStatePanel(
          title: 'Cargando administración',
          message: 'Estamos preparando los datos de tu empresa.',
          icon: Icons.dashboard_outlined,
          isLoading: true,
        ),
      );
    }
    if (_loadError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Administración global')),
        body: AppStatePanel(
          title: 'No se pudo cargar la administración',
          message: _loadError!,
          icon: Icons.error_outline_rounded,
          actionLabel: 'Reintentar',
          onAction: () => unawaited(_loadData()),
        ),
      );
    }

    final isWideLayout = MediaQuery.sizeOf(context).width >= 1000;
    final selectedDestination = _destinations.firstWhere(
      (destination) => destination.id == _selectedSection,
      orElse: () => _destinations.first,
    );
    return Scaffold(
      drawer: isWideLayout
          ? null
          : Drawer(child: _navigationPanel(drawer: true)),
      appBar: AppBar(
        title: Text(selectedDestination.label),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: () => unawaited(_loadData()),
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: _signOut,
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: Row(
        children: [
          if (isWideLayout) _navigationPanel(drawer: false),
          Expanded(child: _sectionBody()),
        ],
      ),
    );
  }
}

class _AdminDestination {
  const _AdminDestination({
    required this.id,
    required this.label,
    required this.icon,
  });

  final String id;
  final String label;
  final IconData icon;
}

class _CompanyDialog extends StatefulWidget {
  const _CompanyDialog({required this.company, required this.onSave});

  final Map<String, dynamic>? company;
  final Future<void> Function(String name, String cutoff, bool isActive) onSave;

  @override
  State<_CompanyDialog> createState() => _CompanyDialogState();
}

class _CompanyDialogState extends State<_CompanyDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _cutoffController;
  late bool _isActive;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.company?['name'] as String? ?? '',
    );
    final cutoff = widget.company?['request_cutoff_time'] as String?;
    _cutoffController = TextEditingController(
      text: cutoff == null ? '18:00' : cutoff.substring(0, 5),
    );
    _isActive = widget.company?['is_active'] as bool? ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _cutoffController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await widget.onSave(
        _nameController.text.trim(),
        _cutoffController.text.trim(),
        _isActive,
      );
      if (mounted) Navigator.pop(context);
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.company == null ? 'Nueva empresa' : 'Editar empresa'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _nameController,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Nombre'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Campo requerido'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _cutoffController,
              keyboardType: TextInputType.datetime,
              decoration: const InputDecoration(
                labelText: 'Hora límite',
                hintText: '18:00',
              ),
              validator: (value) =>
                  value != null &&
                      RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(value)
                  ? null
                  : 'Usa el formato HH:MM',
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Empresa activa'),
              value: _isActive,
              onChanged: (value) => setState(() => _isActive = value),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _save,
          child: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Guardar'),
        ),
      ],
    );
  }
}

class _RouteDialog extends StatefulWidget {
  const _RouteDialog({required this.route, required this.onSave});

  final Map<String, dynamic>? route;
  final Future<void> Function(
    String name,
    String origin,
    String destination,
    bool isActive,
  )
  onSave;

  @override
  State<_RouteDialog> createState() => _RouteDialogState();
}

class _RouteDialogState extends State<_RouteDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _originController;
  late final TextEditingController _destinationController;
  late bool _isActive;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.route?['name'] as String? ?? '',
    );
    _originController = TextEditingController(
      text: widget.route?['origin'] as String? ?? '',
    );
    _destinationController = TextEditingController(
      text: widget.route?['destination'] as String? ?? '',
    );
    _isActive = widget.route?['is_active'] as bool? ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _originController.dispose();
    _destinationController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await widget.onSave(
        _nameController.text.trim(),
        _originController.text.trim(),
        _destinationController.text.trim(),
        _isActive,
      );
      if (mounted) Navigator.pop(context);
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.route == null ? 'Nueva ruta' : 'Editar ruta'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _requiredField(_nameController, 'Nombre'),
              const SizedBox(height: 12),
              _requiredField(_originController, 'Origen'),
              const SizedBox(height: 12),
              _requiredField(_destinationController, 'Destino'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Ruta activa'),
                value: _isActive,
                onChanged: (value) => setState(() => _isActive = value),
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _save,
          child: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Guardar'),
        ),
      ],
    );
  }

  Widget _requiredField(TextEditingController controller, String label) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(labelText: label),
      validator: (value) =>
          value == null || value.trim().isEmpty ? 'Campo requerido' : null,
    );
  }
}

class _UserDialog extends StatefulWidget {
  const _UserDialog({
    required this.user,
    required this.companies,
    required this.employees,
    required this.onSave,
  });

  final Map<String, dynamic>? user;
  final List<Map<String, dynamic>> companies;
  final List<Map<String, dynamic>> employees;
  final Future<void> Function(
    String email,
    String fullName,
    String companyId,
    String role,
    String? employeeId,
    bool isActive,
  )
  onSave;

  @override
  State<_UserDialog> createState() => _UserDialogState();
}

class _UserDialogState extends State<_UserDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;
  late final TextEditingController _nameController;
  String? _companyId;
  String? _employeeId;
  String _role = 'operator';
  bool _isActive = true;
  bool _isSaving = false;
  String? _error;

  Map<String, dynamic>? get _profile {
    final value = widget.user?['profile'];
    return value == null ? null : Map<String, dynamic>.from(value as Map);
  }

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(
      text: widget.user?['email'] as String? ?? '',
    );
    _nameController = TextEditingController(
      text: _profile?['full_name'] as String? ?? '',
    );
    final profileCompanyId = _profile?['company_id'] as String?;
    if (profileCompanyId != null) {
      _companyId =
          widget.companies.any((company) => company['id'] == profileCompanyId)
          ? profileCompanyId
          : null;
    } else {
      _companyId = widget.companies.isEmpty
          ? null
          : widget.companies.first['id'] as String;
    }
    final role = _profile?['role'] as String?;
    if (role == 'operator' || role == 'admin' || role == 'employee') {
      _role = role!;
    }
    _employeeId = _profile?['employee_id'] as String?;
    _isActive = _profile?['is_active'] as bool? ?? true;
  }

  @override
  void dispose() {
    _emailController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() ||
        _companyId == null ||
        widget.companies.isEmpty ||
        (_role == 'employee' && _employeeId == null)) {
      return;
    }
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await widget.onSave(
        _emailController.text.trim(),
        _nameController.text.trim(),
        _companyId!,
        _role,
        _role == 'employee' ? _employeeId : null,
        _isActive,
      );
      if (mounted) Navigator.pop(context);
    } on FunctionException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isInvite = widget.user == null;
    final currentCompanyId = _profile?['company_id'] as String?;
    final currentCompanyUnavailable =
        currentCompanyId != null &&
        !widget.companies.any((company) => company['id'] == currentCompanyId);
    final availableEmployees = widget.employees
        .where(
          (employee) =>
              employee['company_id'] == _companyId &&
              employee['is_active'] == true,
        )
        .toList();
    return AlertDialog(
      title: Text(isInvite ? 'Invitar usuario' : 'Perfil de usuario'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isInvite)
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Correo'),
                  validator: (value) =>
                      value != null &&
                          RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                              .hasMatch(value.trim())
                      ? null
                      : 'Escribe un correo válido',
                )
              else
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(_emailController.text),
                ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(labelText: 'Nombre completo'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Campo requerido'
                    : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _companyId,
                decoration: const InputDecoration(labelText: 'Empresa'),
                items: widget.companies
                    .map(
                      (company) => DropdownMenuItem(
                        value: company['id'] as String,
                        child: Text(company['name'] as String),
                      ),
                    )
                    .toList(),
                onChanged: widget.companies.isEmpty
                    ? null
                    : (value) => setState(() {
                        _companyId = value;
                        if (!_isEmployeeAvailable(value, _employeeId)) {
                          _employeeId = null;
                        }
                      }),
                validator: (value) =>
                    value == null ? 'Selecciona una empresa activa' : null,
              ),
              if (currentCompanyUnavailable)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'La empresa actual no está activa. Selecciona una empresa activa.',
                  ),
                ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _role,
                decoration: const InputDecoration(labelText: 'Rol'),
                items: const [
                  DropdownMenuItem(value: 'operator', child: Text('Operador')),
                  DropdownMenuItem(
                    value: 'admin',
                    child: Text('Administrador'),
                  ),
                  DropdownMenuItem(value: 'employee', child: Text('Empleado')),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() {
                      _role = value;
                      if (value != 'employee') _employeeId = null;
                    });
                  }
                },
              ),
              if (_role == 'employee') ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue:
                      availableEmployees.any(
                        (employee) => employee['id'] == _employeeId,
                      )
                      ? _employeeId
                      : null,
                  decoration: const InputDecoration(labelText: 'Empleado'),
                  items: availableEmployees
                      .map(
                        (employee) => DropdownMenuItem(
                          value: employee['id'] as String,
                          child: Text(
                            '${employee['full_name']} · '
                            '${employee['employee_number']}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: availableEmployees.isEmpty
                      ? null
                      : (value) => setState(() => _employeeId = value),
                  validator: (value) =>
                      value == null ? 'Selecciona un empleado activo' : null,
                ),
                if (availableEmployees.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('No hay empleados activos en esta empresa.'),
                  ),
              ],
              if (!isInvite)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Perfil activo'),
                  value: _isActive,
                  onChanged: (value) => setState(() => _isActive = value),
                ),
              if (widget.companies.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'Crea una empresa activa antes de invitar usuarios.',
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: _isSaving || widget.companies.isEmpty ? null : _save,
          child: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(isInvite ? 'Enviar invitación' : 'Guardar'),
        ),
      ],
    );
  }

  bool _isEmployeeAvailable(String? companyId, String? employeeId) {
    if (companyId == null || employeeId == null) return false;
    return widget.employees.any(
      (employee) =>
          employee['id'] == employeeId &&
          employee['company_id'] == companyId &&
          employee['is_active'] == true,
    );
  }
}

class _EmployeeDialog extends StatefulWidget {
  const _EmployeeDialog({
    required this.employee,
    required this.companies,
    required this.canChangeCompany,
    required this.onSave,
  });

  final Map<String, dynamic>? employee;
  final List<Map<String, dynamic>> companies;
  final bool canChangeCompany;
  final Future<void> Function(
    String companyId,
    String employeeNumber,
    String fullName,
    bool isActive,
  )
  onSave;

  @override
  State<_EmployeeDialog> createState() => _EmployeeDialogState();
}

class _EmployeeDialogState extends State<_EmployeeDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _numberController;
  late final TextEditingController _nameController;
  String? _companyId;
  late bool _isActive;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _numberController = TextEditingController(
      text: widget.employee?['employee_number'] as String? ?? '',
    );
    _nameController = TextEditingController(
      text: widget.employee?['full_name'] as String? ?? '',
    );
    final existingCompanyId = widget.employee?['company_id'] as String?;
    if (existingCompanyId != null &&
        widget.companies.any((company) => company['id'] == existingCompanyId)) {
      _companyId = existingCompanyId;
    } else {
      final activeCompanies = widget.companies.where(
        (company) => company['is_active'] == true,
      );
      _companyId = activeCompanies.isEmpty
          ? null
          : activeCompanies.first['id'] as String;
    }
    _isActive = widget.employee?['is_active'] as bool? ?? true;
  }

  @override
  void dispose() {
    _numberController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _companyId == null) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await widget.onSave(
        _companyId!,
        _numberController.text.trim(),
        _nameController.text.trim(),
        _isActive,
      );
      if (mounted) Navigator.pop(context);
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.code == '23505'
              ? 'Ya existe un empleado activo con ese código en esta empresa.'
              : error.code == '23503'
              ? 'No se puede cambiar la empresa de un empleado con cuenta vinculada.'
              : error.message;
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentCompanyId = widget.employee?['company_id'] as String?;
    final availableCompanies = widget.companies.where(
      (company) =>
          company['is_active'] == true || company['id'] == currentCompanyId,
    );
    return AlertDialog(
      title: Text(
        widget.employee == null ? 'Nuevo empleado' : 'Editar empleado',
      ),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _companyId,
                decoration: const InputDecoration(labelText: 'Empresa'),
                items: availableCompanies
                    .map(
                      (company) => DropdownMenuItem(
                        value: company['id'] as String,
                        child: Text(company['name'] as String),
                      ),
                    )
                    .toList(),
                onChanged: widget.canChangeCompany
                    ? (value) => setState(() => _companyId = value)
                    : null,
                validator: (value) =>
                    value == null ? 'Selecciona una empresa activa.' : null,
              ),
              if (!widget.canChangeCompany)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'La empresa no se puede cambiar mientras el empleado tenga una cuenta vinculada.',
                  ),
                ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _numberController,
                decoration: const InputDecoration(labelText: 'Número o código'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Escribe el número o código del empleado.'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(labelText: 'Nombre completo'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Escribe el nombre del empleado.'
                    : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Empleado activo'),
                value: _isActive,
                onChanged: (value) => setState(() => _isActive = value),
              ),
              const Text(
                'Al desactivar, se conserva el historial de traslados.',
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: _isSaving || widget.companies.isEmpty ? null : _save,
          child: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Guardar'),
        ),
      ],
    );
  }
}
