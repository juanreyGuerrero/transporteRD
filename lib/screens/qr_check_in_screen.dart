import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme/app_theme.dart';
import '../widgets/app_components.dart';

class QrCheckInScreen extends StatefulWidget {
  const QrCheckInScreen({
    super.key,
    required this.client,
    this.showAppBar = true,
    this.onTripRegistered,
  });

  final SupabaseClient client;
  final bool showAppBar;
  final VoidCallback? onTripRegistered;

  @override
  State<QrCheckInScreen> createState() => _QrCheckInScreenState();
}

class _QrCheckInScreenState extends State<QrCheckInScreen> {
  final _scannerController = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _isLoading = true;
  bool _isLookingUp = false;
  bool _isSaving = false;
  String? _loadError;
  String? _companyId;
  String? _createdBy;
  String? _role;
  String _tripType = 'Entrada';
  Map<String, dynamic>? _employee;
  List<Map<String, dynamic>> _routes = [];
  String? _routeId;

  @override
  void initState() {
    super.initState();
    unawaited(_loadProfile());
  }

  @override
  void dispose() {
    _scannerController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    try {
      final user = widget.client.auth.currentUser;
      if (user == null) {
        throw const FormatException('Inicia sesión para continuar.');
      }
      final profile = await widget.client
          .from('profiles')
          .select('company_id, role, is_active')
          .eq('id', user.id)
          .maybeSingle();
      final role = profile?['role'] as String?;
      if (profile?['is_active'] != true ||
          !{'operator', 'admin', 'global_admin'}.contains(role)) {
        throw const FormatException(
          'Solo operadores y administradores activos pueden escanear pasajeros.',
        );
      }
      if (!mounted) return;
      setState(() {
        _createdBy = user.id;
        _companyId = profile?['company_id'] as String?;
        _role = role;
        _isLoading = false;
      });
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error.message;
        _isLoading = false;
      });
    } on PostgrestException catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error.message;
        _isLoading = false;
      });
    }
  }

  Future<void> _handleCapture(BarcodeCapture capture) async {
    if (_isLookingUp || _isSaving || _employee != null) return;
    if (capture.barcodes.isEmpty) return;
    final value = capture.barcodes.first.rawValue;
    if (value == null) return;

    const passengerPrefix = 'transporter-passenger:';
    const legacyPrefix = 'transporter-employee:';
    final token = value.startsWith(passengerPrefix)
        ? value.substring(passengerPrefix.length)
        : value.startsWith(legacyPrefix)
        ? value.substring(legacyPrefix.length)
        : '';
    final uuidPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
    );
    if (!uuidPattern.hasMatch(token)) {
      _showMessage('El QR no corresponde a un pasajero de TransporteRD.');
      return;
    }

    setState(() {
      _isLookingUp = true;
      _loadError = null;
    });
    await _scannerController.stop();
    try {
      final employee = await widget.client
          .from('employees')
          .select('id, company_id, employee_number, full_name, is_active')
          .eq('qr_token', token)
          .eq('is_active', true)
          .maybeSingle();
      if (employee == null) {
        throw const FormatException(
          'No se encontró un pasajero activo autorizado para esta cuenta.',
        );
      }
      final companyId = employee['company_id'] as String;
      final company = await widget.client
          .from('companies')
          .select('name')
          .eq('id', companyId)
          .maybeSingle();
      final assignments = await widget.client
          .from('company_routes')
          .select('route_id')
          .eq('company_id', companyId)
          .eq('is_active', true);
      final routeIds = assignments
          .map((row) => row['route_id'] as String)
          .toList();
      final routeRows = routeIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await widget.client
                  .from('routes')
                  .select('id, name, origin, destination')
                  .inFilter('id', routeIds)
                  .eq('is_active', true)
                  .order('name'),
            );
      if (_role != 'global_admin' && companyId != _companyId) {
        throw const FormatException(
          'El pasajero pertenece a una empresa que no puedes administrar.',
        );
      }
      if (!mounted) return;
      final employeeDetails = Map<String, dynamic>.from(employee)
        ..['company_name'] = company?['name'] as String? ?? 'Empresa';
      setState(() {
        _employee = employeeDetails;
        _routes = routeRows;
        _routeId = routeRows.isEmpty ? null : routeRows.first['id'] as String;
        _isLookingUp = false;
      });
    } on PostgrestException catch (error) {
      _showMessage(error.message);
      await _resumeScanner();
    } on FormatException catch (error) {
      _showMessage(error.message);
      await _resumeScanner();
    }
  }

  Future<void> _saveCheckIn() async {
    final employee = _employee;
    final routeId = _routeId;
    final createdBy = _createdBy;
    if (employee == null || routeId == null || createdBy == null) return;
    setState(() {
      _isSaving = true;
      _loadError = null;
    });
    try {
      await widget.client.from('trips').insert({
        'company_id': employee['company_id'],
        'employee_id': employee['id'],
        'created_by': createdBy,
        'route_id': routeId,
        'occurred_at': DateTime.now().toUtc().toIso8601String(),
        'trip_type': _tripType,
      });
      if (!mounted) return;
      widget.onTripRegistered?.call();
      setState(() {
        _employee = null;
        _routes = [];
        _routeId = null;
        _isSaving = false;
      });
      _showMessage('Check-in de ${employee['full_name']} registrado.');
      await _scannerController.start();
    } on PostgrestException catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error.message;
        _isSaving = false;
      });
    }
  }

  Future<void> _resumeScanner() async {
    if (!mounted) return;
    setState(() {
      _employee = null;
      _routes = [];
      _routeId = null;
      _isLookingUp = false;
      _loadError = null;
    });
    await _scannerController.start();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.showAppBar
          ? AppBar(title: const Text('Escanear pasajero'))
          : null,
      body: _isLoading
          ? const AppStatePanel(
              title: 'Preparando escáner',
              message: 'Validando el acceso de tu cuenta.',
              icon: Icons.qr_code_scanner_rounded,
              isLoading: true,
            )
          : _loadError != null && _employee == null
          ? AppStatePanel(
              title: 'No se pudo abrir el escáner',
              message: _loadError!,
              icon: Icons.error_outline_rounded,
              actionLabel: 'Reintentar',
              onAction: () {
                setState(() {
                  _isLoading = true;
                  _loadError = null;
                });
                unawaited(_loadProfile());
              },
            )
          : _body(),
    );
  }

  Widget _body() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppSectionHeader(
                title: 'Check-in por QR',
                description:
                    'Escanea el QR del pasajero y confirma el check-in.',
              ),
              const SizedBox(height: AppSpacing.lg),
              AppSurfaceCard(
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'Entrada',
                      label: Text('Entrada'),
                      icon: Icon(Icons.login_rounded),
                    ),
                    ButtonSegment(
                      value: 'Salida',
                      label: Text('Salida'),
                      icon: Icon(Icons.logout_rounded),
                    ),
                  ],
                  selected: {_tripType},
                  onSelectionChanged: _employee == null
                      ? (selection) =>
                            setState(() => _tripType = selection.first)
                      : null,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (_employee == null) _scannerCard() else _employeeCard(),
              if (_loadError != null && _employee != null) ...[
                const SizedBox(height: AppSpacing.md),
                AppMessageBanner(
                  tone: AppMessageTone.error,
                  message: _loadError!,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _scannerCard() {
    return AppSurfaceCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.card),
            child: SizedBox(
              height: 340,
              child: MobileScanner(
                controller: _scannerController,
                onDetect: _handleCapture,
                errorBuilder: (context, error) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: AppMessageBanner(
                      tone: AppMessageTone.error,
                      icon: Icons.camera_alt_outlined,
                      message:
                          'No se pudo iniciar la cámara. Revisa el permiso '
                          'de cámara del dispositivo o navegador.',
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            _isLookingUp
                ? 'Validando pasajero…'
                : 'Centra el QR del pasajero dentro del recuadro.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: AppColors.mutedText),
          ),
        ],
      ),
    );
  }

  Widget _employeeCard() {
    final employee = _employee!;
    return AppSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppMessageBanner(
            tone: AppMessageTone.success,
            icon: Icons.verified_rounded,
            message: 'Pasajero activo y validado',
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            employee['full_name'] as String,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Código ${employee['employee_number']}',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: AppColors.mutedText),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            employee['company_name'] as String,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: AppColors.mutedText),
          ),
          const SizedBox(height: AppSpacing.lg),
          DropdownButtonFormField<String>(
            initialValue: _routeId,
            decoration: const InputDecoration(
              labelText: 'Ruta del traslado',
              prefixIcon: Icon(Icons.alt_route_rounded),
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
            onChanged: _routes.isEmpty
                ? null
                : (value) => setState(() => _routeId = value),
          ),
          if (_routes.isEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            const AppMessageBanner(
              tone: AppMessageTone.info,
              message:
                  'Esta empresa no tiene rutas activas asignadas. '
                  'Configura una ruta antes de registrar el check-in.',
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          ElevatedButton.icon(
            onPressed: _isSaving || _routeId == null ? null : _saveCheckIn,
            icon: _isSaving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check_circle_outline_rounded),
            label: Text('Confirmar $_tripType'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextButton.icon(
            onPressed: _isSaving ? null : _resumeScanner,
            icon: const Icon(Icons.qr_code_scanner_rounded),
            label: const Text('Escanear otro pasajero'),
          ),
        ],
      ),
    );
  }
}
