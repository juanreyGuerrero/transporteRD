import 'dart:async';

import 'package:excel/excel.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme/app_theme.dart';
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
          .select(
            'id, employee_number, identification_number, full_name, is_active',
          )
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

      if (search.isEmpty) return true;

      final searchable = [
        _text(employee?['full_name']),
        _text(employee?['employee_number']),
        _text(employee?['identification_number']),
        _text(route?['name']),
        _text(route?['origin']),
        _text(route?['destination']),
        _text(trip['trip_type']),
      ].join(' ').toLowerCase();
      return searchable.contains(search);
    }).toList();
  }

  Future<void> _exportExcel() async {
    final trips = _filteredTrips;
    if (trips.isEmpty) return;

    setState(() => _isExporting = true);
    try {
      final workbook = Excel.createExcel();
      workbook.rename('Sheet1', 'Traslados');
      final sheet = workbook['Traslados'];
      sheet.appendRow([
        for (final title in [
          'Fecha y hora',
          'Tipo',
          'Pasajero',
          'Número de pasajero',
          'Ruta',
          'Origen',
          'Destino',
          'Registrado por',
          'Estado',
          'Anulado por',
          'Motivo de anulación',
        ])
          TextCellValue(title),
      ]);
      for (final trip in trips) {
        sheet.appendRow([
          for (final value in _excelRow(trip)) TextCellValue(_text(value)),
        ]);
      }
      final encoded = workbook.encode();
      if (encoded == null) {
        _showMessage('No se pudo crear el archivo Excel.');
        return;
      }
      final bytes = Uint8List.fromList(encoded);
      final date = DateTime.now().toIso8601String().substring(0, 10);
      await FileSaver.instance.saveFile(
        name: 'goed_valet_traslados_$date',
        bytes: bytes,
        fileExtension: 'xlsx',
        mimeType: MimeType.microsoftExcel,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Excel exportado (${trips.length} traslados).'),
          ),
        );
      }
    } on PlatformException catch (error) {
      _showMessage('No se pudo exportar Excel: ${error.message ?? error.code}');
    } on MissingPluginException catch (error) {
      _showMessage('No se pudo exportar Excel: ${error.message}');
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  List<Object?> _excelRow(Map<String, dynamic> trip) {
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
              title: Text(_role == 'employee' ? 'Mi historial' : 'Traslados'),
              actions: [
                if (_role != 'employee')
                  if (_role == 'operator')
                    IconButton(
                      tooltip: 'Escanear pasajero',
                      onPressed: _openQrCheckIn,
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                    ),
                if (_role != 'employee')
                  IconButton(
                    tooltip: 'Exportar Excel',
                    onPressed: _isExporting || trips.isEmpty
                        ? null
                        : _exportExcel,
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
        itemCount: trips.isEmpty ? 3 : trips.length + 2,
        itemBuilder: (context, index) {
          if (index == 0) return _filters();
          if (index == 1) return _summary(trips);
          if (trips.isEmpty) return _emptyState();
          return _tripCard(trips[index - 2]);
        },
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
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 560 ? 4 : 2;
          final gap = AppSpacing.sm;
          final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
          final metrics = [
            ('Traslados', trips.length, Icons.route_outlined),
            ('Entradas', entries, Icons.login_rounded),
            ('Salidas', exits, Icons.logout_rounded),
            ('Anulados', voided, Icons.block_outlined),
          ];
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final metric in metrics)
                SizedBox(
                  width: width,
                  child: _metric(metric.$1, metric.$2, metric.$3),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _metric(String label, int value, IconData icon) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: AppColors.navy, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$value',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filters() {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchController,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Buscar pasajero o ruta',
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
            ),
            if (!widget.showAppBar && _role != 'employee') ...[
              const SizedBox(width: AppSpacing.xs),
              IconButton.filledTonal(
                tooltip: 'Exportar Excel',
                onPressed: _isExporting || _filteredTrips.isEmpty
                    ? null
                    : _exportExcel,
                icon: _isExporting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.file_download_outlined),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _emptyState() {
    final hasFilters = _searchController.text.isNotEmpty;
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
    final identification = _text(employee?['identification_number']);
    final passengerId = identification.isNotEmpty
        ? identification
        : employeeNumber.isNotEmpty
        ? employeeNumber
        : '—';
    final routeName = _text(route?['name']);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ExpansionTile(
        key: ValueKey('trip-${trip['id']}'),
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
                employeeName.isEmpty ? 'Pasajero no disponible' : employeeName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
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
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              _statusBadge(
                _text(trip['trip_type']),
                trip['trip_type'] == 'Entrada'
                    ? AppColors.successSurface
                    : AppColors.raisedSurface,
                trip['trip_type'] == 'Entrada'
                    ? AppColors.green
                    : AppColors.navy,
              ),
              _statusBadge(
                voided ? 'Anulado' : 'Activo',
                voided ? AppColors.errorSurface : AppColors.successSurface,
                voided ? AppColors.errorText : AppColors.green,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          _tripDetailRow(
            Icons.alt_route_rounded,
            '$routeName · ${_text(route?['origin'])} → '
            '${_text(route?['destination'])}',
          ),
          const SizedBox(height: AppSpacing.sm),
          _tripDetailRow(
            Icons.schedule_outlined,
            _formatDateTime(trip['occurred_at'] as String),
          ),
          const SizedBox(height: AppSpacing.sm),
          _tripDetailRow(
            Icons.person_outline_rounded,
            'Registrado por ${_text(creator?['full_name']).isEmpty ? 'usuario' : _text(creator?['full_name'])}',
          ),
          if (voided) ...[
            const SizedBox(height: AppSpacing.sm),
            _tripDetailRow(
              Icons.info_outline_rounded,
              'Motivo: ${_text(trip['void_reason'])}',
              color: AppColors.errorText,
            ),
            const SizedBox(height: AppSpacing.xs),
            _tripDetailRow(
              Icons.person_off_outlined,
              'Anulado por ${_text(voider?['full_name']).isEmpty ? 'usuario' : _text(voider?['full_name'])}',
            ),
          ] else if (_role != 'employee') ...[
            const SizedBox(height: AppSpacing.sm),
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
    );
  }

  Widget _tripDetailRow(IconData icon, String value, {Color? color}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color ?? AppColors.mutedGold),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            value,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: color ?? AppColors.text),
          ),
        ),
      ],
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
