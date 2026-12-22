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
  String? _profileId;
  String? _companyId;
  String? _employeeId;
  String? _employeeName;
  String? _employeeNumber;
  String? _selectedRouteId;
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
          .select('id, company_id, employee_id, role, is_active')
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
      final employeeId = profile['employee_id'] as String?;
      if (profile['is_active'] != true ||
          companyId == null ||
          role != 'employee' ||
          employeeId == null) {
        _setLoadError(
          'Esta pantalla es para empleados activos. '
          'Contacta al administrador si necesitas acceso.',
        );
        return;
      }

      final employee = await widget.client
          .from('employees')
          .select('id, employee_number, full_name')
          .eq('id', employeeId)
          .eq('company_id', companyId)
          .eq('is_active', true)
          .maybeSingle();
      if (employee == null) {
        _setLoadError('El perfil no está vinculado a un empleado activo.');
        return;
      }

      final routeRows = await widget.client
          .from('routes')
          .select('id, name, origin, destination')
          .eq('is_active', true)
          .order('name');

      if (!mounted) return;
      setState(() {
        _profileId = user.id;
        _companyId = companyId;
        _employeeId = employeeId;
        _employeeName = employee['full_name'] as String?;
        _employeeNumber = employee['employee_number'] as String?;
        _routes = List<Map<String, dynamic>>.from(routeRows);
        _selectedRouteId = _routes.isEmpty
            ? null
            : _routes.first['id'] as String;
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
        _employeeId == null ||
        _selectedRouteId == null) {
      return;
    }

    setState(() {
      _isSubmitting = true;
      _submitError = null;
    });

    try {
      await widget.client.from('trips').insert({
        'company_id': _companyId,
        'employee_id': _employeeId,
        'created_by': _profileId,
        'route_id': _selectedRouteId,
        'occurred_at': _tripAt.toUtc().toIso8601String(),
        'trip_type': _tripType,
        'shift': _shiftController.text.trim(),
      });

      if (!mounted) return;
      _shiftController.clear();
      setState(() {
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
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.directions_bus_rounded,
                color: Colors.white,
                size: 21,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'TransporteRD',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
          ],
        ),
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
    final colors = Theme.of(context).colorScheme;

    if (_isLoading) {
      return const _StatusPanel(
        icon: Icons.route_outlined,
        title: 'Preparando tu espacio',
        message: 'Estamos cargando tus rutas y opciones de traslado.',
        isLoading: true,
      );
    }

    if (_loadError != null) {
      return _StatusPanel(
        icon: Icons.info_outline_rounded,
        title: 'No pudimos cargar tu cuenta',
        message: _loadError!,
        onRetry: _loadFormData,
      );
    }

    if (_routes.isEmpty) {
      return const _StatusPanel(
        icon: Icons.alt_route_rounded,
        title: 'Aún no hay rutas disponibles',
        message:
            'Tu empresa todavía no tiene rutas activas asignadas. '
            'Contacta al administrador para habilitarlas.',
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Hola, vamos a movernos',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: const Color(0xFF163447),
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Organiza tu próximo traslado en unos pocos pasos.',
                style: TextStyle(color: Color(0xFF647681), fontSize: 15),
              ),
              const SizedBox(height: 22),
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF17445B), Color(0xFF24727A)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: const Icon(
                        Icons.route_rounded,
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                    const SizedBox(width: 16),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Tu traslado, bajo control',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 5),
                          Text(
                            'Selecciona la ruta y los detalles del viaje.',
                            style: TextStyle(
                              color: Color(0xFFD7E8EA),
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Form(
                key: _formKey,
                child: Column(
                  children: [
                    _FormSection(
                      icon: Icons.alt_route_rounded,
                      title: 'Elige tu ruta',
                      subtitle: 'Solo aparecen rutas habilitadas para ti.',
                      child: DropdownButtonFormField<String>(
                        initialValue: _selectedRouteId,
                        decoration: const InputDecoration(
                          labelText: 'Ruta asignada',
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
                        onChanged: (value) =>
                            setState(() => _selectedRouteId = value),
                        validator: (value) =>
                            value == null ? 'Selecciona una ruta.' : null,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _FormSection(
                      icon: Icons.swap_horiz_rounded,
                      title: 'Tipo de traslado',
                      subtitle: 'Indica hacia dónde va tu viaje.',
                      child: Row(
                        children: [
                          Expanded(
                            child: _TripTypeOption(
                              icon: Icons.login_rounded,
                              label: 'Entrada',
                              caption: 'Llegada',
                              isSelected: _tripType == 'Entrada',
                              onTap: () =>
                                  setState(() => _tripType = 'Entrada'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _TripTypeOption(
                              icon: Icons.logout_rounded,
                              label: 'Salida',
                              caption: 'Regreso',
                              isSelected: _tripType == 'Salida',
                              onTap: () => setState(() => _tripType = 'Salida'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    _FormSection(
                      icon: Icons.schedule_rounded,
                      title: 'Fecha y hora',
                      subtitle: '¿Cuándo necesitas el traslado?',
                      child: Row(
                        children: [
                          Expanded(
                            child: _DateTimeTile(
                              icon: Icons.calendar_month_rounded,
                              label: 'Fecha',
                              value: _formattedTripAt().split(' · ').first,
                              onTap: _pickDate,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _DateTimeTile(
                              icon: Icons.access_time_rounded,
                              label: 'Hora',
                              value: _formattedTripAt().split(' · ').last,
                              onTap: _pickTime,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    _FormSection(
                      icon: Icons.badge_outlined,
                      title: 'Empleado y detalles',
                      subtitle: 'El traslado se registrará a tu nombre.',
                      child: Column(
                        children: [
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.person_outline_rounded),
                            title: Text(_employeeName ?? 'Empleado'),
                            subtitle: Text('Número ${_employeeNumber ?? ''}'),
                          ),
                          TextFormField(
                            controller: _shiftController,
                            decoration: const InputDecoration(
                              labelText: 'Turno',
                              hintText: 'Ejemplo: Mañana',
                              prefixIcon: Icon(Icons.work_outline_rounded),
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Escribe el turno.';
                              }
                              return null;
                            },
                          ),
                        ],
                      ),
                    ),
                    if (_submitError != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: colors.errorContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          _submitError!,
                          style: TextStyle(color: colors.onErrorContainer),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    ElevatedButton(
                      onPressed: _isSubmitting ? null : _submitRequest,
                      child: _isSubmitting
                          ? const SizedBox(
                              height: 22,
                              width: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.send_rounded, size: 19),
                                SizedBox(width: 9),
                                Text('Registrar solicitud'),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Tu solicitud será validada según las reglas de tu empresa.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF71828C), fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FormSection extends StatelessWidget {
  const _FormSection({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE7EDF1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF2F5),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: const Color(0xFF17445B), size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Color(0xFF163447),
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Color(0xFF71828C),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

class _TripTypeOption extends StatelessWidget {
  const _TripTypeOption({
    required this.icon,
    required this.label,
    required this.caption,
    required this.isSelected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String caption;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFEAF2F5) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? primary : const Color(0xFFDCE5EB),
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: primary, size: 22),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: Color(0xFF163447),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    caption,
                    style: const TextStyle(
                      color: Color(0xFF71828C),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              Icon(Icons.check_circle_rounded, color: primary, size: 19),
          ],
        ),
      ),
    );
  }
}

class _DateTimeTile extends StatelessWidget {
  const _DateTimeTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        constraints: const BoxConstraints(minHeight: 76),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFDCE5EB)),
        ),
        child: Row(
          children: [
            Icon(icon, color: const Color(0xFF17445B), size: 20),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: Color(0xFF71828C),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    value,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF163447),
                      fontWeight: FontWeight.w700,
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
}

class _StatusPanel extends StatelessWidget {
  const _StatusPanel({
    required this.icon,
    required this.title,
    required this.message,
    this.isLoading = false,
    this.onRetry,
  });

  final IconData icon;
  final String title;
  final String message;
  final bool isLoading;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFFE7EDF1)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAF2F5),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Icon(icon, color: const Color(0xFF17445B), size: 30),
                ),
                const SizedBox(height: 18),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFF163447),
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFF647681),
                    height: 1.45,
                  ),
                ),
                if (isLoading) ...[
                  const SizedBox(height: 22),
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                ],
                if (onRetry != null) ...[
                  const SizedBox(height: 22),
                  OutlinedButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Intentar de nuevo'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
