import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme/app_theme.dart';
import '../utils/dashboard_date_range.dart';
import '../utils/employee_directory_filter.dart';
import '../utils/passenger_spreadsheet.dart';
import '../widgets/app_components.dart';
import 'passenger_import_dialog.dart';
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
  String _selectedSection = 'dashboard';
  int _tripsToday = 0;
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
          .select('id, name, request_cutoff_time, is_active, archived_at')
          .isFilter('archived_at', null)
          .order('name');
      final routes = await widget.client
          .from('routes')
          .select('id, name, origin, destination, is_active')
          .order('name');
      final employees = await widget.client
          .from('employees')
          .select(
            'id, company_id, employee_number, identification_number, phone, '
            'email, invitation_status, invitation_sent_at, full_name, '
            'is_active, qr_token, archived_at',
          )
          .isFilter('archived_at', null)
          .order('full_name');
      final dayRange = dashboardDayRange(DateTime.now());
      final tripsToday = await widget.client
          .from('trips')
          .select('id')
          .gte('occurred_at', dayRange.start.toUtc().toIso8601String())
          .lt('occurred_at', dayRange.endExclusive.toUtc().toIso8601String())
          .limit(1)
          .count(CountOption.exact);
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.errorText),
    );
  }

  void _showNotice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.green),
    );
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
    String identificationNumber,
    String phone,
    String email,
    String fullName,
    bool isActive,
  ) async {
    final values = {
      'company_id': companyId,
      'employee_number': employeeNumber,
      'identification_number': identificationNumber.isEmpty
          ? null
          : identificationNumber,
      'phone': phone.isEmpty ? null : phone,
      'email': email.isEmpty ? null : email.toLowerCase(),
      'full_name': fullName,
      'is_active': isActive,
    };
    late final String employeeId;
    if (employee == null) {
      final created = await widget.client
          .from('employees')
          .insert(values)
          .select('id')
          .single();
      employeeId = created['id'] as String;
    } else {
      employeeId = employee['id'] as String;
      await widget.client
          .from('employees')
          .update({...values, 'invitation_status': 'not_invited'})
          .eq('id', employeeId);
    }
    if (email.trim().isNotEmpty && !_employeeHasLogin(employeeId)) {
      final sent = await _sendPassengerInvitation(
        employeeId: employeeId,
        companyId: companyId,
        email: email.trim().toLowerCase(),
        fullName: fullName.trim(),
      );
      if (!sent) {
        _showError(
          'El pasajero quedó guardado, pero no se pudo enviar la invitación. Puedes reenviarla desde su ficha.',
        );
      }
    }
    await _loadData();
  }

  Future<bool> _sendPassengerInvitation({
    required String employeeId,
    required String companyId,
    required String email,
    required String fullName,
  }) async {
    try {
      final response = await widget.client.functions.invoke(
        'admin-users',
        body: {
          'action': 'invite',
          'email': email,
          'full_name': fullName,
          'company_id': companyId,
          'role': 'employee',
          'employee_id': employeeId,
        },
      );
      if (response.data is Map && (response.data as Map)['error'] != null) {
        throw FormatException('${(response.data as Map)['error']}');
      }
      return true;
    } on FunctionException catch (error) {
      await widget.client
          .from('employees')
          .update({'invitation_status': 'failed'})
          .eq('id', employeeId);
      _showError('Invitación no enviada: ${error.toString()}');
      return false;
    } on FormatException catch (error) {
      await widget.client
          .from('employees')
          .update({'invitation_status': 'failed'})
          .eq('id', employeeId);
      _showError('Invitación no enviada: ${error.message}');
      return false;
    }
  }

  Future<void> _inviteExistingPassenger(Map<String, dynamic> passenger) async {
    final id = passenger['id'] as String;
    final email = passenger['email'] as String?;
    if (_employeeHasLogin(id)) {
      _showError('Este pasajero ya tiene una cuenta vinculada.');
      return;
    }
    if (email == null || email.trim().isEmpty) {
      _showError(
        'Agrega un correo electrónico al pasajero antes de invitarlo.',
      );
      return;
    }
    final sent = await _sendPassengerInvitation(
      employeeId: id,
      companyId: passenger['company_id'] as String,
      email: email,
      fullName: passenger['full_name'] as String,
    );
    if (sent) {
      _showError('Invitación enviada a $email.');
      await _loadData();
    }
  }

  Future<String> _importPassengers(
    String companyId,
    List<PassengerImportEntry> rows,
  ) async {
    var created = 0;
    var invited = 0;
    var failedInvitations = 0;
    final errors = <String>[];
    for (var start = 0; start < rows.length; start += 8) {
      final batch = rows.skip(start).take(8);
      await Future.wait(
        batch.map((row) async {
          try {
            final values = row.toInsert(companyId);
            final passenger = await widget.client
                .from('employees')
                .insert(values)
                .select('id')
                .single();
            created++;
            if (row.email != null) {
              final sent = await _sendPassengerInvitation(
                employeeId: passenger['id'] as String,
                companyId: companyId,
                email: row.email!,
                fullName: row.fullName,
              );
              if (sent) {
                invited++;
              } else {
                failedInvitations++;
              }
            }
          } on PostgrestException catch (error) {
            errors.add('Fila ${row.rowNumber}: ${error.message}');
          } catch (error) {
            errors.add('Fila ${row.rowNumber}: $error');
          }
        }),
      );
    }
    await _loadData();
    final summary = StringBuffer(
      '$created pasajeros creados; $invited invitaciones enviadas; '
      '$failedInvitations invitaciones fallidas.',
    );
    if (errors.isNotEmpty) {
      summary.write(' ${errors.length} filas no se pudieron guardar.');
      for (final error in errors.take(3)) {
        summary.write('\n$error');
      }
      if (errors.length > 3) summary.write('\nY ${errors.length - 3} más.');
    }
    return summary.toString();
  }

  Future<void> _showPassengerImport() async {
    await showDialog<void>(
      context: context,
      builder: (context) => PassengerImportDialog(
        companies: _companies,
        passengers: _employees,
        onImport: _importPassengers,
      ),
    );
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
        canChangeEmail:
            employee == null || !_employeeHasLogin(employee['id'] as String),
        onSave:
            (companyId, number, identification, phone, email, name, isActive) =>
                _saveEmployee(
                  employee,
                  companyId,
                  number,
                  identification,
                  phone,
                  email,
                  name,
                  isActive,
                ),
      ),
    );
  }

  Future<void> _showEmployeeQr(Map<String, dynamic> employee) async {
    final token = employee['qr_token'] as String?;
    if (token == null || token.isEmpty) {
      _showError('Este pasajero todavía no tiene un QR asignado.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('QR del pasajero'),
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
                data: 'transporter-passenger:$token',
                size: 220,
                backgroundColor: Colors.white,
                errorCorrectionLevel: QrErrorCorrectLevel.M,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            const Text(
              'El QR identifica al pasajero y su empresa sin exponer sus datos personales. '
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
          ? 'No se puede activar: ya existe un pasajero con ese código en la empresa.'
          : error.message;
      _showError('No se pudo actualizar el pasajero: $message');
    }
  }

  List<Map<String, dynamic>> get _filteredEmployees {
    return filterEmployees(
      employees: _employees,
      companies: _companies,
      searchTerm: _employeeSearchController.text,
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

  int get _activeOperatorCount => _users.where((user) {
    final profile = user['profile'];
    return profile is Map &&
        profile['role'] == 'operator' &&
        profile['is_active'] == true;
  }).length;

  Future<bool> _archiveEntity({
    required String kind,
    required String id,
    required String name,
  }) async {
    final label = switch (kind) {
      'company' => 'empresa',
      'passenger' => 'pasajero',
      _ => 'usuario',
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Eliminar $label'),
        content: Text(
          'Se desactivará “$name” y dejará de estar disponible. '
          'Se conservará el historial de traslados.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return false;
    try {
      final response = await widget.client.functions.invoke(
        'admin-users',
        body: {'action': 'archive', 'kind': kind, 'id': id},
      );
      if (response.data is Map && (response.data as Map)['error'] != null) {
        throw FormatException('${(response.data as Map)['error']}');
      }
      if (mounted) {
        final notice = switch (kind) {
          'company' => 'Empresa eliminada. El historial se conservó.',
          'passenger' => 'Pasajero eliminado. El historial se conservó.',
          _ => 'Usuario eliminado. El historial se conservó.',
        };
        _showNotice(notice);
      }
      return true;
    } on FunctionException catch (error) {
      _showError('No se pudo eliminar: ${error.toString()}');
      return false;
    } on FormatException catch (error) {
      _showError('No se pudo eliminar: ${error.message}');
      return false;
    }
  }

  Widget _swipeToArchive({
    required String kind,
    required String id,
    required String name,
    required Widget child,
  }) => Dismissible(
    key: ValueKey('$kind-$id'),
    direction: DismissDirection.startToEnd,
    confirmDismiss: (_) async {
      return _archiveEntity(kind: kind, id: id, name: name);
    },
    onDismissed: (_) {
      setState(() {
        if (kind == 'company') {
          _companies.removeWhere((company) => company['id'] == id);
          final passengerIds = _employees
              .where((employee) => employee['company_id'] == id)
              .map((employee) => employee['id'])
              .toSet();
          _employees.removeWhere((employee) => employee['company_id'] == id);
          _users.removeWhere((user) {
            final profile = user['profile'];
            return profile is Map &&
                (profile['company_id'] == id ||
                    passengerIds.contains(profile['employee_id']));
          });
        } else if (kind == 'passenger') {
          _employees.removeWhere((employee) => employee['id'] == id);
          _users.removeWhere((user) {
            final profile = user['profile'];
            return profile is Map && profile['employee_id'] == id;
          });
        } else {
          final user = _users.cast<Map<String, dynamic>?>().firstWhere(
            (user) => user?['id'] == id,
            orElse: () => null,
          );
          final profile = user?['profile'];
          final employeeId = profile is Map ? profile['employee_id'] : null;
          _users.removeWhere((user) {
            final linked = user['profile'];
            return user['id'] == id ||
                (employeeId is String &&
                    linked is Map &&
                    linked['employee_id'] == employeeId);
          });
          if (employeeId is String) {
            _employees.removeWhere((employee) => employee['id'] == employeeId);
          }
        }
      });
    },
    background: Container(
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: 20),
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      decoration: BoxDecoration(
        color: const Color(0xFFC0392B),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: const Icon(Icons.delete_outline, color: Colors.white),
    ),
    child: child,
  );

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
                      final row = Card(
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
                      if (!active) return row;
                      return _swipeToArchive(
                        kind: 'company',
                        id: company['id'] as String,
                        name: company['name'] as String,
                        child: row,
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
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _employeeSearchController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Buscar pasajero por nombre, código o empresa',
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
              ],
            ),
          ),
          Expanded(
            child: employees.isEmpty
                ? Center(
                    child: Text(
                      _employees.isEmpty
                          ? 'Todavía no hay pasajeros.'
                          : 'No hay pasajeros que coincidan con los filtros.',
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
                      final invitationStatus =
                          employee['invitation_status'] as String? ??
                          'not_invited';
                      final email = employee['email'] as String?;
                      final invitationLabel = invitationStatus == 'sent'
                          ? 'Invitación enviada a $email'
                          : _employeeHasLogin(employee['id'] as String)
                          ? 'Cuenta activada'
                          : invitationStatus == 'failed'
                          ? 'Invitación fallida · revisar correo'
                          : email == null || email.isEmpty
                          ? 'Sin correo de invitación'
                          : 'Listo para invitar';
                      final identification =
                          employee['identification_number'] as String?;
                      final passengerId = identification?.isNotEmpty == true
                          ? identification!
                          : employee['employee_number'] as String? ?? '—';
                      final passengerCard = Card(
                        child: ExpansionTile(
                          leading: CircleAvatar(
                            backgroundColor: AppColors.raisedSurface,
                            child: const Icon(Icons.person_outline_rounded),
                          ),
                          tilePadding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.lg,
                            vertical: AppSpacing.xs,
                          ),
                          childrenPadding: const EdgeInsets.fromLTRB(
                            AppSpacing.lg,
                            0,
                            AppSpacing.lg,
                            AppSpacing.md,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.card),
                          ),
                          collapsedShape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.card),
                          ),
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  employee['full_name'] as String,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.sm,
                                  vertical: AppSpacing.xs,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.raisedSurface,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  'ID $passengerId',
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(color: AppColors.mutedGold),
                                ),
                              ),
                            ],
                          ),
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: _passengerStatusBadge(active),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            _passengerMeta(
                              Icons.business_outlined,
                              companyName,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            _passengerMeta(
                              Icons.badge_outlined,
                              'N.º empleado: ${employee['employee_number'] ?? '—'}',
                            ),
                            if ((employee['phone'] as String? ?? '')
                                .isNotEmpty) ...[
                              const SizedBox(height: AppSpacing.xs),
                              _passengerMeta(
                                Icons.phone_outlined,
                                employee['phone'] as String,
                              ),
                            ],
                            if ((email ?? '').isNotEmpty) ...[
                              const SizedBox(height: AppSpacing.xs),
                              _passengerMeta(
                                Icons.mail_outline_rounded,
                                email!,
                              ),
                            ],
                            const SizedBox(height: AppSpacing.sm),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                invitationLabel,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: invitationStatus == 'failed'
                                          ? AppColors.errorText
                                          : AppColors.mutedText,
                                    ),
                              ),
                            ),
                            const Divider(height: AppSpacing.xl),
                            Wrap(
                              alignment: WrapAlignment.end,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: AppSpacing.xs,
                              children: [
                                IconButton(
                                  tooltip: active
                                      ? 'Mostrar QR del pasajero'
                                      : 'Reactiva el pasajero para usar su QR',
                                  onPressed: active
                                      ? () => _showEmployeeQr(employee)
                                      : null,
                                  icon: const Icon(Icons.qr_code_2_rounded),
                                ),
                                if (invitationStatus != 'sent' &&
                                    !_employeeHasLogin(
                                      employee['id'] as String,
                                    ))
                                  IconButton(
                                    tooltip: 'Enviar o reintentar invitación',
                                    onPressed:
                                        !active ||
                                            email == null ||
                                            email.isEmpty
                                        ? null
                                        : () => _inviteExistingPassenger(
                                            employee,
                                          ),
                                    icon: const Icon(
                                      Icons.mark_email_unread_outlined,
                                    ),
                                  ),
                                IconButton(
                                  tooltip: 'Editar pasajero',
                                  onPressed: () =>
                                      _showEmployeeDialog(employee),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                Switch(
                                  value: active,
                                  onChanged: (value) =>
                                      _setEmployeeActive(employee, value),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                      if (!active) return passengerCard;
                      return _swipeToArchive(
                        kind: 'passenger',
                        id: employee['id'] as String,
                        name: employee['full_name'] as String,
                        child: passengerCard,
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
        label: const Text('Nuevo pasajero'),
      ),
    );
  }

  Widget _dashboardTab() {
    final activeCompanies = _companies
        .where((company) => company['is_active'] == true)
        .length;
    final activePassengers = _employees
        .where((employee) => employee['is_active'] == true)
        .length;
    final activeRoutes = _routes
        .where((route) => route['is_active'] == true)
        .length;
    final inactiveCompanies = _companies.length - activeCompanies;
    final inactiveRoutes = _routes.length - activeRoutes;
    final failedInvitations = _employees
        .where((employee) => employee['invitation_status'] == 'failed')
        .length;
    final metrics = <(String, int, IconData)>[
      if (widget.isGlobalAdmin)
        ('Empresas activas', activeCompanies, Icons.business_outlined),
      ('Pasajeros activos', activePassengers, Icons.people_outline_rounded),
      (
        'Operadores activos',
        _activeOperatorCount,
        Icons.support_agent_outlined,
      ),
      if (!widget.isGlobalAdmin)
        ('Rutas activas', activeRoutes, Icons.alt_route_rounded),
      ('Traslados de hoy', _tripsToday, Icons.route_outlined),
    ];
    final pending =
        <({String title, int count, IconData icon, String section})>[
          if (failedInvitations > 0)
            (
              title: 'Invitaciones fallidas',
              count: failedInvitations,
              icon: Icons.mark_email_unread_outlined,
              section: 'employees',
            ),
          if (inactiveRoutes > 0)
            (
              title: 'Rutas inactivas',
              count: inactiveRoutes,
              icon: Icons.alt_route_rounded,
              section: 'routes',
            ),
          if (widget.isGlobalAdmin && inactiveCompanies > 0)
            (
              title: 'Empresas inactivas',
              count: inactiveCompanies,
              icon: Icons.business_outlined,
              section: 'companies',
            ),
        ];
    final now = DateTime.now();
    final dateLabel = MaterialLocalizations.of(context).formatMediumDate(now);
    final greeting = switch (now.hour) {
      < 12 => 'Buenos días',
      < 19 => 'Buenas tardes',
      _ => 'Buenas noches',
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        Text(greeting, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: AppSpacing.xs),
        Text(
          dateLabel,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: AppColors.mutedText),
        ),
        const SizedBox(height: AppSpacing.xl),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 620 ? 3 : 2;
            final gap = AppSpacing.md;
            final width =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final metric in metrics)
                  SizedBox(
                    width: width,
                    child: _overviewMetricCard(metric.$1, metric.$2, metric.$3),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.xxl),
        Text(
          'Pendiente de atención',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: AppSpacing.sm),
        Card(
          child: pending.isEmpty
              ? const ListTile(
                  leading: Icon(
                    Icons.check_circle_outline_rounded,
                    color: AppColors.green,
                  ),
                  title: Text('Todo está al día'),
                )
              : Column(
                  children: [
                    for (var index = 0; index < pending.length; index++) ...[
                      if (index > 0) const Divider(height: 1),
                      ListTile(
                        leading: Icon(
                          pending[index].icon,
                          color: AppColors.mutedGold,
                        ),
                        title: Text(pending[index].title),
                        trailing: Badge(label: Text('${pending[index].count}')),
                        onTap: () => setState(
                          () => _selectedSection = pending[index].section,
                        ),
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _overviewMetricCard(String label, int value, IconData icon) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.navy),
            const SizedBox(height: AppSpacing.md),
            Text(
              '$value',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700, fontFamily: 'Roboto'),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.mutedText),
            ),
          ],
        ),
      ),
    );
  }

  Widget _passengerMeta(IconData icon, String value) {
    return Row(
      children: [
        Icon(icon, size: 17, color: AppColors.mutedGold),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(value, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    );
  }

  Widget _passengerStatusBadge(bool active) {
    final color = active ? AppColors.green : AppColors.warning;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: active ? AppColors.successSurface : AppColors.warningSurface,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        active ? 'Activo' : 'Inactivo',
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _usersTab() {
    final currentUserId = widget.client.auth.currentUser?.id;
    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Chip(
                avatar: const Icon(Icons.support_agent_outlined, size: 18),
                label: Text('Operadores activos: $_activeOperatorCount'),
              ),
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
                      final roleLabel = switch (role) {
                        'operator' => 'Operador',
                        'admin' => 'Administrador',
                        'global_admin' => 'Administrador global',
                        'employee' => 'Pasajero',
                        _ => 'Sin perfil',
                      };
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
                      final canArchive =
                          profile != null &&
                          !globalAdmin &&
                          !isCurrentUser &&
                          (role != 'admin' || widget.isGlobalAdmin) &&
                          active;
                      final row = Card(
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
                            '$email\n$roleLabel · $companyName'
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
                      return canArchive
                          ? _swipeToArchive(
                              kind: 'user',
                              id: user['id'] as String,
                              name: fullName?.isNotEmpty == true
                                  ? fullName!
                                  : email,
                              child: row,
                            )
                          : row;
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
      label: 'Inicio',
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
      label: 'Pasajeros',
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
                  Image.asset(
                    'assets/images/goed_valet_logo.png',
                    width: 76,
                    height: 48,
                    fit: BoxFit.contain,
                    semanticLabel: 'Logo de GOED VALET',
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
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
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.xs,
                AppSpacing.md,
                AppSpacing.md,
              ),
              child: ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                ),
                leading: const Icon(Icons.door_front_door_outlined),
                title: const Text('Cerrar sesión'),
                onTap: () {
                  if (drawer) Navigator.of(context).pop();
                  unawaited(_signOut());
                },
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
        actions: _selectedSection == 'employees'
            ? [
                IconButton(
                  tooltip: 'Importar pasajeros desde Excel',
                  onPressed: _showPassengerImport,
                  icon: const Icon(Icons.upload_file_outlined),
                ),
              ]
            : null,
      ),
      body: Row(
        children: [
          if (isWideLayout) _navigationPanel(drawer: false),
          Expanded(child: _sectionBody()),
        ],
      ),
      bottomNavigationBar: isWideLayout
          ? null
          : NavigationBar(
              selectedIndex: switch (_selectedSection) {
                'trips' => 1,
                'scan' => 2,
                'employees' => 3,
                _ => 0,
              },
              onDestinationSelected: (index) => setState(() {
                _selectedSection = switch (index) {
                  1 => 'trips',
                  2 => 'scan',
                  3 => 'employees',
                  _ => 'dashboard',
                };
              }),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.dashboard_outlined),
                  selectedIcon: Icon(Icons.dashboard_rounded),
                  label: 'Inicio',
                ),
                NavigationDestination(
                  icon: Icon(Icons.route_outlined),
                  selectedIcon: Icon(Icons.route_rounded),
                  label: 'Traslados',
                ),
                NavigationDestination(
                  icon: Icon(Icons.qr_code_scanner_outlined),
                  selectedIcon: Icon(Icons.qr_code_scanner_rounded),
                  label: 'Escanear',
                ),
                NavigationDestination(
                  icon: Icon(Icons.people_outline_rounded),
                  selectedIcon: Icon(Icons.people_rounded),
                  label: 'Pasajeros',
                ),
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
                  DropdownMenuItem(value: 'employee', child: Text('Pasajero')),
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
                  decoration: const InputDecoration(labelText: 'Pasajero'),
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
                      value == null ? 'Selecciona un pasajero activo' : null,
                ),
                if (availableEmployees.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('No hay pasajeros activos en esta empresa.'),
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
    required this.canChangeEmail,
    required this.onSave,
  });

  final Map<String, dynamic>? employee;
  final List<Map<String, dynamic>> companies;
  final bool canChangeCompany;
  final bool canChangeEmail;
  final Future<void> Function(
    String companyId,
    String employeeNumber,
    String identificationNumber,
    String phone,
    String email,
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
  late final TextEditingController _identificationController;
  late final TextEditingController _phoneController;
  late final TextEditingController _emailController;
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
    _identificationController = TextEditingController(
      text: widget.employee?['identification_number'] as String? ?? '',
    );
    _phoneController = TextEditingController(
      text: widget.employee?['phone'] as String? ?? '',
    );
    _emailController = TextEditingController(
      text: widget.employee?['email'] as String? ?? '',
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
    _identificationController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _companyId == null) return;
    final number = _numberController.text.trim();
    final identification = _identificationController.text.trim();
    if (number.isEmpty && identification.isEmpty) {
      setState(
        () => _error = 'Escribe el número de empleado o la identificación.',
      );
      return;
    }
    final email = _emailController.text.trim();
    if (email.isNotEmpty &&
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      setState(() => _error = 'Escribe un correo electrónico válido.');
      return;
    }
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await widget.onSave(
        _companyId!,
        number.isEmpty ? identification : number,
        identification,
        _phoneController.text.trim(),
        email,
        _nameController.text.trim(),
        _isActive,
      );
      if (mounted) Navigator.pop(context);
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.code == '23505'
              ? 'Ya existe un pasajero activo con ese código en esta empresa.'
              : error.code == '23503'
              ? 'No se puede cambiar la empresa de un pasajero con cuenta vinculada.'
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
        widget.employee == null ? 'Nuevo pasajero' : 'Editar pasajero',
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
                    'La empresa no se puede cambiar mientras el pasajero tenga una cuenta vinculada.',
                  ),
                ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _numberController,
                decoration: const InputDecoration(
                  labelText: 'Número de empleado o código',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _identificationController,
                decoration: const InputDecoration(
                  labelText: 'Número de identificación',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Teléfono'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _emailController,
                readOnly: !widget.canChangeEmail,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Correo electrónico para la invitación',
                  helperText:
                      'Si agregas un correo, enviaremos una invitación.',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(labelText: 'Nombre completo'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Escribe el nombre del pasajero.'
                    : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Pasajero activo'),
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
