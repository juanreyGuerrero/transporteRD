import 'dart:async';
import 'dart:convert';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme/app_theme.dart';
import '../utils/csv_encoder.dart';
import '../widgets/app_components.dart';
import 'qr_check_in_screen.dart';

class TripHistoryScreen extends StatefulWidget {
  const TripHistoryScreen({
    super.key,
    required this.client,
    this.showAppBar = true,
    this.allowEmployeeHistory = false,
  });

  final SupabaseClient client;
  final bool showAppBar;
  final bool allowEmployeeHistory;

  @override
  State<TripHistoryScreen> createState() => _TripHistoryScreenState();
}

class _TripHistoryScreenState extends State<TripHistoryScreen> {
  static const _pageSize = 500;
  static const _tripColumns =
      'id, employee_id, created_by, route_id, occurred_at, trip_type, '
      'requested_at, voided_at, voided_by, void_reason';

  final _searchController = TextEditingController();
  List<Map<String, dynamic>> _trips = [];
  Map<String, Map<String, dynamic>> _employeesById = {};
  Map<String, Map<String, dynamic>> _routesById = {};
  Map<String, Map<String, dynamic>> _profilesById = {};
  String? _role;
  String? _employeeFilter;
  String? _tripTypeFilter;
  String? _statusFilter;
  DateTimeRange? _dateRange;
  bool _isLoading = true;
  bool _isExporting = false;
  bool _isVoiding = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    unawaited(_loadData());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    final user = widget.client.auth.currentUser;
    if (user == null) {
      _setLoadError('Inicia sesión para consultar los traslados.');
      return;
    }

    try {
      final profile = await widget.client
          .from('profiles')
          .select('company_id, role, is_active')
          .eq('id', user.id)
          .maybeSingle();
      final companyId = profile?['company_id'] as String?;
      final role = profile?['role'] as String?;
      if (profile == null ||
          profile['is_active'] != true ||
          companyId == null ||
          (role != 'operator' &&
              role != 'admin' &&
              !(widget.allowEmployeeHistory && role == 'employee'))) {
        _setLoadError('Esta pantalla no está disponible para este perfil.');
        return;
      }

      final trips = <Map<String, dynamic>>[];
      for (var offset = 0; ; offset += _pageSize) {
        final page = await widget.client
            .from('trips')
            .select(_tripColumns)
            .order('occurred_at', ascending: false)
            .range(offset, offset + _pageSize - 1);
        final rows = List<Map<String, dynamic>>.from(
          page.map((row) => Map<String, dynamic>.from(row as Map)),
        );
        trips.addAll(rows);
        if (rows.length < _pageSize) break;
      }

      final employeeRows = await widget.client
          .from('employees')
          .select('id, employee_number, full_name, is_active')
          .eq('company_id', companyId)
          .order('full_name');
      final routeRows = await widget.client
          .from('routes')
          .select('id, name, origin, destination, is_active')
          .order('name');
      final profileRows = await widget.client
          .from('profiles')
          .select('id, full_name')
          .eq('company_id', companyId);

      if (!mounted) return;
      setState(() {
        _role = role;
        _trips = trips;
        _employeesById = _indexById(employeeRows);
        _routesById = _indexById(routeRows);
        _profilesById = _indexById(profileRows);
        _isLoading = false;
      });
    } on PostgrestException catch (error) {
      _setLoadError(error.message);
    }
  }

  Map<String, Map<String, dynamic>> _indexById(List<dynamic> rows) {
    return {
      for (final row in rows)
        (row as Map)['id'] as String: Map<String, dynamic>.from(row),
    };
  }

  void _setLoadError(String message) {
    if (!mounted) return;
    setState(() {
      _loadError = message;
      _isLoading = false;
    });
  }

  List<Map<String, dynamic>> get _filteredTrips {
    final search = _searchController.text.trim().toLowerCase();
    return _trips.where((trip) {
      final employeeId = trip['employee_id'] as String?;
      final employee = _employeesById[employeeId];
      final route = _routesById[trip['route_id'] as String?];
      final occurredAt = DateTime.parse(trip['occurred_at'] as String)
          .toLocal();
      final voided = trip['voided_at'] != null;

      if (_employeeFilter != null && employeeId != _employeeFilter) {
        return false;
      }
      if (_tripTypeFilter != null && trip['trip_type'] != _tripTypeFilter) {
        return false;
      }
      if (_statusFilter == 'active' && voided) return false;
      if (_statusFilter == 'voided' && !voided) return false;
      if (_dateRange != null) {
        final start = DateTime(
          _dateRange!.start.year,
          _dateRange!.start.month,
          _dateRange!.start.day,
        );
        final endExclusive = DateTime(
          _dateRange!.end.year,
          _dateRange!.end.month,
          _dateRange!.end.day + 1,
        );
        if (occurredAt.isBefore(start) || !occurredAt.isBefore(endExclusive)) {
          return false;
        }
      }
      if (search.isEmpty) return true;

      final searchable = [
        _text(employee?['full_name']),
        _text(employee?['employee_number']),
        _text(route?['name']),
        _text(route?['origin']),
        _text(route?['destination']),
        _text(trip['trip_type']),
      ].join(' ').toLowerCase();
      return searchable.contains(search);
    }).toList();
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 5),
      initialDateRange: _dateRange,
    );
    if (picked != null && mounted) {
      setState(() => _dateRange = picked);
    }
  }

  Future<void> _exportCsv() async {
    final trips = _filteredTrips;
    if (trips.isEmpty) return;

    setState(() => _isExporting = true);
    final rows = <List<Object?>>[
      [
        'Fecha y hora',
        'Tipo',
        'Empleado',
        'Número de empleado',
        'Ruta',
        'Origen',
        'Destino',
        'Registrado por',
        'Estado',
        'Anulado por',
        'Motivo de anulación',
      ],
      for (final trip in trips) _csvRow(trip),
    ];
    final bytes = Uint8List.fromList(
      utf8.encode('\uFEFF${encodeCsvRows(rows)}'),
    );
    final date = DateTime.now().toIso8601String().substring(0, 10);

    try {
      await FileSaver.instance.saveFile(
        name: 'traslados_$date',
        bytes: bytes,
        fileExtension: 'csv',
        mimeType: MimeType.csv,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('CSV exportado (${trips.length} traslados).')),
        );
      }
    } on PlatformException catch (error) {
      _showMessage(
        'No se pudo exportar el CSV: ${error.message ?? error.code}',
      );
    } on MissingPluginException catch (error) {
      _showMessage('No se pudo exportar el CSV: ${error.message}');
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  List<Object?> _csvRow(Map<String, dynamic> trip) {
    final employee = _employeesById[trip['employee_id'] as String?];
    final route = _routesById[trip['route_id'] as String?];
    final creator = _profilesById[trip['created_by'] as String?];
    final voider = _profilesById[trip['voided_by'] as String?];
    return [
      _formatDateTime(trip['occurred_at'] as String),
      _text(trip['trip_type']),
      _text(employee?['full_name']),
      _text(employee?['employee_number']),
      _text(route?['name']),
      _text(route?['origin']),
      _text(route?['destination']),
      _text(creator?['full_name']),
      trip['voided_at'] == null ? 'Activo' : 'Anulado',
      _text(voider?['full_name']),
      _text(trip['void_reason']),
    ];
  }

  Future<void> _voidTrip(Map<String, dynamic> trip) async {
    if (_isVoiding) return;
    final reason = await _askVoidReason();
    if (reason == null || !mounted) return;

    setState(() => _isVoiding = true);
    try {
      await widget.client.rpc(
        'void_trip',
        params: {'p_trip_id': trip['id'], 'p_reason': reason},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Traslado anulado.')));
      await _loadData();
    } on PostgrestException catch (error) {
      _showMessage('No se pudo anular el traslado: ${error.message}');
    } finally {
      if (mounted) setState(() => _isVoiding = false);
    }
  }

  Future<String?> _askVoidReason() async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    try {
      return await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Anular traslado'),
          content: Form(
            key: formKey,
            child: TextFormField(
              controller: controller,
              autofocus: true,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Motivo',
                hintText: 'Escribe por qué se anula este traslado',
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'El motivo es obligatorio.'
                  : null,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(dialogContext, controller.text.trim());
                }
              },
              child: const Text('Confirmar anulación'),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<void> _signOut() async {
    try {
      await widget.client.auth.signOut();
    } on AuthException catch (error) {
      _showMessage('No se pudo cerrar sesión: ${error.message}');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openQrCheckIn() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => QrCheckInScreen(
          client: widget.client,
          onTripRegistered: () => unawaited(_loadData()),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trips = _filteredTrips;

    return Scaffold(
      appBar: widget.showAppBar
          ? AppBar(
              title: Text(
                _role == 'employee' ? 'Mi historial' : 'Historial de traslados',
              ),
              actions: [
                IconButton(
                  tooltip: 'Actualizar',
                  onPressed: _isLoading ? null : () => unawaited(_loadData()),
                  icon: const Icon(Icons.refresh_rounded),
                ),
                if (_role != 'employee')
                  if (_role == 'operator')
                    IconButton(
                      tooltip: 'Escanear empleado',
                      onPressed: _openQrCheckIn,
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                    ),
                if (_role != 'employee')
                  IconButton(
                    tooltip: 'Exportar CSV',
                    onPressed: _isExporting || trips.isEmpty
                        ? null
                        : _exportCsv,
                    icon: _isExporting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.download_outlined),
                  ),
                if (!widget.allowEmployeeHistory)
                  IconButton(
                    tooltip: 'Cerrar sesión',
                    onPressed: _signOut,
                    icon: const Icon(Icons.logout_rounded),
                  ),
              ],
            )
          : null,
      body: _body(trips),
    );
  }

  Widget _body(List<Map<String, dynamic>> trips) {
    if (_isLoading) {
      return const AppStatePanel(
        title: 'Cargando traslados',
        message: 'Estamos consultando el historial disponible.',
        icon: Icons.route_outlined,
        isLoading: true,
      );
    }
    if (_loadError != null) {
      return AppStatePanel(
        title: 'No se pudo cargar el historial',
        message: _loadError!,
        icon: Icons.error_outline_rounded,
        actionLabel: 'Reintentar',
        onAction: () => unawaited(_loadData()),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadData,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        itemCount: trips.isEmpty ? 4 : trips.length + 3,
        itemBuilder: (context, index) {
          if (index == 0) return _heading();
          if (index == 1) return _summary(trips);
          if (index == 2) return _filters();
          if (trips.isEmpty) return _emptyState();
          return _tripCard(trips[index - 3]);
        },
      ),
    );
  }

  Widget _heading() {
    final title = _role == 'employee' ? 'Mi historial' : 'Panel de traslados';
    final description = _role == 'employee'
        ? 'Consulta los traslados registrados a tu nombre.'
        : 'Consulta los viajes de tu empresa.';
    final trips = _filteredTrips;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 18),
      child: AppSectionHeader(
        title: title,
        description: description,
        trailing: widget.showAppBar
            ? null
            : Wrap(
                spacing: AppSpacing.xs,
                children: [
                  IconButton(
                    tooltip: 'Actualizar',
                    onPressed: _isLoading ? null : () => unawaited(_loadData()),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                  if (_role != 'employee')
                    IconButton(
                      tooltip: 'Exportar CSV',
                      onPressed: _isExporting || trips.isEmpty
                          ? null
                          : _exportCsv,
                      icon: _isExporting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download_outlined),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _summary(List<Map<String, dynamic>> trips) {
    final entries = trips
        .where((trip) => trip['trip_type'] == 'Entrada')
        .length;
    final exits = trips.where((trip) => trip['trip_type'] == 'Salida').length;
    final voided = trips.where((trip) => trip['voided_at'] != null).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          _metric('Traslados', trips.length, Icons.route_outlined),
          _metric('Entradas', entries, Icons.login_rounded),
          _metric('Salidas', exits, Icons.logout_rounded),
          _metric('Anulados', voided, Icons.block_outlined),
        ],
      ),
    );
  }

  Widget _metric(String label, int value, IconData icon) {
    return SizedBox(
      width: 160,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(icon, color: AppColors.navy),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$value',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  Text(label, style: const TextStyle(fontSize: 12)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filters() {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Buscar empleado o ruta',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Limpiar búsqueda',
                        onPressed: () {
                          _searchController.clear();
                          setState(() {});
                        },
                        icon: const Icon(Icons.close),
                      ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 170,
                  child: DropdownButtonFormField<String>(
                    initialValue: _tripTypeFilter ?? '',
                    decoration: const InputDecoration(labelText: 'Tipo'),
                    items: const [
                      DropdownMenuItem(value: '', child: Text('Todos')),
                      DropdownMenuItem(
                        value: 'Entrada',
                        child: Text('Entrada'),
                      ),
                      DropdownMenuItem(value: 'Salida', child: Text('Salida')),
                    ],
                    onChanged: (value) => setState(
                      () => _tripTypeFilter = value == '' ? null : value,
                    ),
                  ),
                ),
                SizedBox(
                  width: 190,
                  child: DropdownButtonFormField<String>(
                    initialValue: _employeeFilter ?? '',
                    decoration: const InputDecoration(labelText: 'Empleado'),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('Todos')),
                      for (final entry in _employeesById.entries)
                        DropdownMenuItem(
                          value: entry.key,
                          child: Text(
                            '${_text(entry.value['full_name'])} · '
                            '${_text(entry.value['employee_number'])}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) => setState(
                      () => _employeeFilter = value == '' ? null : value,
                    ),
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: DropdownButtonFormField<String>(
                    initialValue: _statusFilter ?? '',
                    decoration: const InputDecoration(labelText: 'Estado'),
                    items: const [
                      DropdownMenuItem(value: '', child: Text('Todos')),
                      DropdownMenuItem(value: 'active', child: Text('Activos')),
                      DropdownMenuItem(
                        value: 'voided',
                        child: Text('Anulados'),
                      ),
                    ],
                    onChanged: (value) => setState(
                      () => _statusFilter = value == '' ? null : value,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _pickDateRange,
                  icon: const Icon(Icons.date_range_outlined),
                  label: Text(_dateRangeLabel),
                ),
                if (_dateRange != null)
                  IconButton(
                    tooltip: 'Quitar filtro de fechas',
                    onPressed: () => setState(() => _dateRange = null),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String get _dateRangeLabel {
    if (_dateRange == null) return 'Todas las fechas';
    return '${_formatDate(_dateRange!.start)} – '
        '${_formatDate(_dateRange!.end)}';
  }

  Widget _emptyState() {
    final hasFilters =
        _searchController.text.isNotEmpty ||
        _employeeFilter != null ||
        _tripTypeFilter != null ||
        _statusFilter != null ||
        _dateRange != null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
      child: Column(
        children: [
          Icon(
            hasFilters ? Icons.search_off_rounded : Icons.route_outlined,
            size: 42,
            color: AppColors.mutedText,
          ),
          const SizedBox(height: 12),
          Text(
            hasFilters
                ? 'No hay traslados con esos filtros.'
                : 'Aún no hay traslados.',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _tripCard(Map<String, dynamic> trip) {
    final employee = _employeesById[trip['employee_id'] as String?];
    final route = _routesById[trip['route_id'] as String?];
    final creator = _profilesById[trip['created_by'] as String?];
    final voider = _profilesById[trip['voided_by'] as String?];
    final voided = trip['voided_at'] != null;
    final employeeName = _text(employee?['full_name']);
    final employeeNumber = _text(employee?['employee_number']);
    final routeName = _text(route?['name']);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    employeeName.isEmpty
                        ? 'Empleado no disponible'
                        : employeeName,
                    style: const TextStyle(
                      color: AppColors.navy,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                ),
                _statusBadge(
                  _text(trip['trip_type']),
                  trip['trip_type'] == 'Entrada'
                      ? AppColors.successSurface
                      : AppColors.background,
                  trip['trip_type'] == 'Entrada'
                      ? AppColors.green
                      : AppColors.navy,
                ),
              ],
            ),
            if (employeeNumber.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                'Empleado #$employeeNumber',
                style: const TextStyle(color: AppColors.mutedText),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.alt_route_rounded, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$routeName · ${_text(route?['origin'])} → '
                    '${_text(route?['destination'])}',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.schedule_outlined, size: 18),
                const SizedBox(width: 8),
                Text(_formatDateTime(trip['occurred_at'] as String)),
                const Spacer(),
                _statusBadge(
                  voided ? 'Anulado' : 'Activo',
                  voided ? AppColors.errorSurface : AppColors.successSurface,
                  voided ? AppColors.errorText : AppColors.green,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Registrado por ${_text(creator?['full_name']).isEmpty ? 'usuario' : _text(creator?['full_name'])}',
              style: const TextStyle(color: AppColors.mutedText, fontSize: 13),
            ),
            if (voided) ...[
              const SizedBox(height: 8),
              Text(
                'Motivo: ${_text(trip['void_reason'])}',
                style: const TextStyle(color: AppColors.errorText),
              ),
              Text(
                'Anulado por ${_text(voider?['full_name']).isEmpty ? 'usuario' : _text(voider?['full_name'])}',
                style: const TextStyle(
                  color: AppColors.mutedText,
                  fontSize: 13,
                ),
              ),
            ] else if (_role != 'employee') ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  onPressed: _isVoiding ? null : () => _voidTrip(trip),
                  icon: const Icon(Icons.block_outlined),
                  label: const Text('Anular'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statusBadge(String label, Color background, Color foreground) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  String _formatDateTime(String value) {
    final dateTime = DateTime.parse(value).toLocal();
    final date = _formatDate(dateTime);
    final time =
        '${dateTime.hour.toString().padLeft(2, '0')}:'
        '${dateTime.minute.toString().padLeft(2, '0')}';
    return '$date · $time';
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  String _text(Object? value) => value is String ? value : '';
}
