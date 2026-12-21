import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class TransportRequestScreen extends StatefulWidget {
  const TransportRequestScreen({super.key, required this.client});

  final SupabaseClient client;

  @override
  State<TransportRequestScreen> createState() => _TransportRequestScreenState();
}

class _TransportRequestScreenState extends State<TransportRequestScreen> {
  final _formKey = GlobalKey<FormState>();
  final _shiftController = TextEditingController();
  List<Map<String, dynamic>> _routes = [];
  List<Map<String, dynamic>> _employees = [];
  String? _profileId;
  String? _companyId;
  String? _selectedRouteId;
  String? _selectedEmployeeId;
  String _tripType = 'Entrada';
  late DateTime _tripAt;
  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _loadError;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    _tripAt = _defaultTripAt();
    _loadFormData();
  }

  @override
  void dispose() {
    _shiftController.dispose();
    super.dispose();
  }

  DateTime _defaultTripAt() {
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    return DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 8);
  }

  Future<void> _loadFormData() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    final user = widget.client.auth.currentUser;
    if (user == null) {
      setState(() {
        _isLoading = false;
        _loadError = 'Inicia sesión para registrar una solicitud.';
      });
      return;
    }

    try {
      final profile = await widget.client
          .from('profiles')
          .select('id, company_id, role, is_active')
          .eq('id', user.id)
          .maybeSingle();

      if (profile == null) {
        _setLoadError(
          'Tu cuenta todavía no tiene un perfil de transporte. '
          'Solicita al administrador que complete tu invitación.',
        );
        return;
      }

      final role = profile['role'] as String?;
      final companyId = profile['company_id'] as String?;
      if (profile['is_active'] != true ||
          companyId == null ||
          (role != 'operator' && role != 'admin')) {
        _setLoadError(
          'Tu perfil no está activo o no tiene permiso para solicitar traslados.',
        );
        return;
      }

      final assignments = await widget.client
          .from('company_routes')
          .select('route_id')
          .eq('company_id', companyId)
          .eq('is_active', true);
      final routeIds =
          assignments.map((row) => row['route_id'] as String).toList();

      List<Map<String, dynamic>> routes = [];
      if (routeIds.isNotEmpty) {
        final routeRows = await widget.client
            .from('routes')
            .select('id, name, origin, destination')
            .eq('is_active', true)
            .inFilter('id', routeIds)
            .order('name');
        routes = List<Map<String, dynamic>>.from(routeRows);
      }

      final employeeRows = await widget.client
          .from('employees')
          .select('id, employee_number, full_name')
          .eq('company_id', companyId)
          .eq('is_active', true)
          .order('full_name');

      if (!mounted) return;
      setState(() {
        _profileId = user.id;
        _companyId = companyId;
        _routes = routes;
        _employees = List<Map<String, dynamic>>.from(employeeRows);
        _selectedRouteId = routes.isEmpty ? null : routes.first['id'] as String;
        _isLoading = false;
      });
    } on PostgrestException catch (error) {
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

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _tripAt,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 2, now.month, now.day),
    );
    if (picked == null || !mounted) return;

    setState(() {
      _tripAt = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _tripAt.hour,
        _tripAt.minute,
      );
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_tripAt),
    );
    if (picked == null || !mounted) return;

    setState(() {
      _tripAt = DateTime(
        _tripAt.year,
        _tripAt.month,
        _tripAt.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  Future<void> _submitRequest() async {
    if (!_formKey.currentState!.validate() ||
        _profileId == null ||
        _companyId == null ||
        _selectedRouteId == null) {
      return;
    }

    setState(() {
      _isSubmitting = true;
      _submitError = null;
    });

    try {
      await widget.client.from('transport_requests').insert({
        'company_id': _companyId,
        'employee_id': _selectedEmployeeId,
        'profile_id': _profileId,
        'route_id': _selectedRouteId,
        'trip_at': _tripAt.toUtc().toIso8601String(),
        'trip_type': _tripType,
        'shift': _shiftController.text.trim(),
      });

      if (!mounted) return;
      _shiftController.clear();
      setState(() {
        _selectedEmployeeId = null;
        _tripAt = _defaultTripAt();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Solicitud de traslado registrada.')),
      );
    } on PostgrestException catch (error) {
      if (mounted) setState(() => _submitError = error.message);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _signOut() async {
    try {
      await widget.client.auth.signOut();
    } on AuthException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo cerrar sesión: ${error.message}')),
      );
    }
  }

  String _formattedTripAt() {
    final date =
        '${_tripAt.day.toString().padLeft(2, '0')}/'
        '${_tripAt.month.toString().padLeft(2, '0')}/${_tripAt.year}';
    final time =
        '${_tripAt.hour.toString().padLeft(2, '0')}:'
        '${_tripAt.minute.toString().padLeft(2, '0')}';
    return '$date · $time';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Solicitar traslado'),
        actions: [
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: _signOut,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_loadError!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _loadFormData,
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    if (_routes.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Tu empresa todavía no tiene rutas activas asignadas.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _loadFormData,
                icon: const Icon(Icons.refresh),
                label: const Text('Actualizar'),
              ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _selectedRouteId,
                  decoration: const InputDecoration(
                    labelText: 'Ruta',
                    border: OutlineInputBorder(),
                  ),
                  items: _routes
                      .map(
                        (route) => DropdownMenuItem<String>(
                          value: route['id'] as String,
                          child: Text(
                            '${route['name']} · ${route['origin']} → '
                            '${route['destination']}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => _selectedRouteId = value),
                  validator: (value) =>
                      value == null ? 'Selecciona una ruta.' : null,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _tripType,
                  decoration: const InputDecoration(
                    labelText: 'Tipo de traslado',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'Entrada', child: Text('Entrada')),
                    DropdownMenuItem(value: 'Salida', child: Text('Salida')),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _tripType = value);
                  },
                ),
                const SizedBox(height: 16),
                InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Fecha y hora del traslado',
                    border: OutlineInputBorder(),
                  ),
                  child: Row(
                    children: [
                      Expanded(child: Text(_formattedTripAt())),
                      IconButton(
                        tooltip: 'Elegir fecha',
                        onPressed: _pickDate,
                        icon: const Icon(Icons.calendar_month),
                      ),
                      IconButton(
                        tooltip: 'Elegir hora',
                        onPressed: _pickTime,
                        icon: const Icon(Icons.access_time),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _shiftController,
                  decoration: const InputDecoration(
                    labelText: 'Turno',
                    hintText: 'Ejemplo: Mañana',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Escribe el turno.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String?>(
                  initialValue: _selectedEmployeeId,
                  decoration: const InputDecoration(
                    labelText: 'Empleado (opcional)',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Sin empleado asociado'),
                    ),
                    ..._employees.map(
                      (employee) => DropdownMenuItem<String?>(
                        value: employee['id'] as String,
                        child: Text(
                          '${employee['full_name']} · '
                          '${employee['employee_number']}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: (value) =>
                      setState(() => _selectedEmployeeId = value),
                ),
                if (_submitError != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _submitError!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ],
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: _isSubmitting ? null : _submitRequest,
                  child: _isSubmitting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Registrar solicitud'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
