import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme/app_theme.dart';
import '../widgets/app_components.dart';

class TransportRequestScreen extends StatefulWidget {
  const TransportRequestScreen({
    super.key,
    required this.client,
    this.showAppBar = true,
  });

  final SupabaseClient client;
  final bool showAppBar;

  @override
  State<TransportRequestScreen> createState() => _TransportRequestScreenState();
}

class _TransportRequestScreenState extends State<TransportRequestScreen> {
  static const _sectorGroups = <_SectorGroup>[
    _SectorGroup('Distrito Nacional · Zona colonial, histórica y centro', [
      'Ciudad Colonial',
      'Ciudad Nueva',
      'San Carlos',
      'San Lázaro / Santa Bárbara',
      'Gascue',
      'Ciudad Universitaria',
      'Centro de los Héroes',
      'Centro Olímpico Juan Pablo Duarte',
    ]),
    _SectorGroup('Distrito Nacional · Polígono Central y ensanches céntricos', [
      'Piantini',
      'Ensanche Naco',
      'Paraíso',
      'Serrallés',
      'Miraflores',
      'La Esperilla',
      'San Juan Bosco',
      'Evaristo Morales',
      'Julieta Morales',
      'Quisqueya',
      'El Millón',
      'Los Prados',
      'Los Praditos',
      'Renacimiento',
      'La Julia',
      'Bella Vista',
    ]),
    _SectorGroup('Distrito Nacional · Sur y borde costero', [
      'Mirador Sur',
      'Mirador Norte',
      'Buenos Aires Mirador',
      'Los Cacicazgos',
      'El Cacique',
      '30 de Mayo',
      'Atala',
      'Mata Hambre',
      'María Auxiliadora',
      'Nuestra Señora de la Paz',
      'Jardines del Sur',
      'Miramar',
      'Tropical Metaldom',
      'Paseo de los Indios',
    ]),
    _SectorGroup('Distrito Nacional · Norte y Arroyo Hondo', [
      'Viejo Arroyo Hondo',
      'Nuevo Arroyo Hondo',
      'Altos de Arroyo Hondo',
      'Cerros de Arroyo Hondo',
      'Arroyo Manzano',
      'Los Jardines',
      'Los Restauradores',
      'San Gerónimo',
      'San Diego',
      'Las Praderas',
      'Los Próceres',
      'Palma Real',
      'Los Ríos',
      'Jardín Botánico',
    ]),
    _SectorGroup('Distrito Nacional · Zona popular norte', [
      'Ensanche Capotillo',
      'Simón Bolívar',
      'Villas Agrícolas',
      'Villa Juana',
      'Villa Consuelo',
      'Villa Francisca',
      'Gualey',
      'Guachupita / Los Guandules',
      'Ensanche La Fe',
      'Cristo Rey',
      'La Zurza',
      'Mejoramiento Social',
      'Ensanche Espaillat',
      'Los Peralejos',
      'Los Girasoles',
    ]),
    _SectorGroup('Santo Domingo Este', [
      'Villa Duarte',
      'Ensanche Ozama',
      'Alma Rosa',
      'Mendoza',
      'San José de Mendoza',
      'Los Mameyes',
      'Villa Faro',
      'Las Américas',
      'Cancino',
      'El Tamarindo',
      'Hainamosa',
      'Los Trinitarios',
      'Los Tres Ojos',
      'La Isabelita',
      'El Almirante',
      'Brisa Oriental',
      'Brisas del Este',
      'Los Frailes',
      'Ciudad Satélite',
      'La Ureña',
      'Los Mina (Norte / Sur)',
      'Invivienda',
    ]),
    _SectorGroup('Santo Domingo Oeste', [
      'Zona Industrial de Herrera',
      'Buenos Aires de Herrera',
      'Las Caobas',
      'Bayona',
      'Manoguayabo',
      'Hato Nuevo',
      'La Venta',
      'Km. 12',
      'Km. 13',
      'Km. 14',
      'El Palmar',
      'Enriquillo',
      'Ensanche Altagracia',
      'Las Palmas',
      'La Mina',
      'La Rosa',
      'Libertador',
      'Abanico',
      'San Miguel',
      'Río Haina',
    ]),
    _SectorGroup('Santo Domingo Norte', [
      'Sabana Perdida',
      'Villa Mella',
      'Guaricano',
      'La Victoria',
    ]),
    _SectorGroup('Otros municipios de la provincia Santo Domingo', [
      'Los Alcarrizos',
      'Pedro Brand',
      'Boca Chica',
      'San Antonio de Guerra',
    ]),
  ];

  final _formKey = GlobalKey<FormState>();
  final _shiftController = TextEditingController();
  String? _profileId;
  String? _companyId;
  String? _companyName;
  String? _employeeId;
  String? _selectedDestination;
  String _tripType = 'Entrada';
  late DateTime _tripAt;
  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _loadError;
  String? _submitError;

  String _normalizeSectorSearch(String value) => value
      .trim()
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u')
      .replaceAll('ñ', 'n');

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
          'Esta pantalla es para pasajeros activos. '
          'Contacta al administrador si necesitas acceso.',
        );
        return;
      }

      final employee = await widget.client
          .from('employees')
          .select('id')
          .eq('id', employeeId)
          .eq('company_id', companyId)
          .eq('is_active', true)
          .maybeSingle();
      if (employee == null) {
        _setLoadError('El perfil no está vinculado a un pasajero activo.');
        return;
      }

      final company = await widget.client
          .from('companies')
          .select('name')
          .eq('id', companyId)
          .maybeSingle();
      if (company == null) {
        _setLoadError('No se pudo encontrar la empresa asociada al perfil.');
        return;
      }

      if (!mounted) return;
      setState(() {
        _profileId = user.id;
        _companyId = companyId;
        _companyName = company['name'] as String?;
        _employeeId = employeeId;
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
        (_tripType == 'Salida' && _selectedDestination == null)) {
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
        'route_id': null,
        'destination_label': _tripType == 'Entrada'
            ? _companyName
            : _selectedDestination,
        'occurred_at': _tripAt.toUtc().toIso8601String(),
        'trip_type': _tripType,
        'shift': _shiftController.text.trim(),
      });

      if (!mounted) return;
      _shiftController.clear();
      setState(() {
        _tripAt = _defaultTripAt();
        _selectedDestination = null;
      });
      _formKey.currentState?.reset();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Traslado registrado.')));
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
      appBar: widget.showAppBar
          ? AppBar(
              title: Row(
                children: [
                  Image.asset(
                    'assets/images/goed_valet_logo.png',
                    width: 74,
                    height: 44,
                    fit: BoxFit.contain,
                    semanticLabel: 'Logo de GOED VALET',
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
            )
          : null,
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isLoading) {
      return const _StatusPanel(
        icon: Icons.route_outlined,
        title: 'Preparando tu espacio',
        message: 'Estamos cargando tus datos y opciones de traslado.',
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

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Form(
                key: _formKey,
                child: Column(
                  children: [
                    AppSurfaceCard(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _FormSection(
                            icon: Icons.swap_horiz_rounded,
                            title: 'Tipo de traslado',
                            subtitle: 'Indica hacia dónde va tu viaje.',
                            showCard: false,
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
                                    onTap: () =>
                                        setState(() => _tripType = 'Salida'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          const Divider(height: 1),
                          const SizedBox(height: AppSpacing.lg),
                          _FormSection(
                            icon: Icons.alt_route_rounded,
                            title: 'Destino del traslado',
                            subtitle: _tripType == 'Entrada'
                                ? 'El traslado va a tu empresa.'
                                : 'Busca el sector donde te recogerán.',
                            showCard: false,
                            child: _tripType == 'Entrada'
                                ? InputDecorator(
                                    decoration: const InputDecoration(
                                      labelText: 'Empresa de destino',
                                      prefixIcon: Icon(Icons.business_outlined),
                                    ),
                                    child: Text(_companyName ?? 'Empresa'),
                                  )
                                : _sectorPicker(),
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          const Divider(height: 1),
                          const SizedBox(height: AppSpacing.lg),
                          _FormSection(
                            icon: Icons.work_outline_rounded,
                            title: 'Turno',
                            subtitle: 'Indica el turno asociado al traslado.',
                            showCard: false,
                            child: TextFormField(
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
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          const Divider(height: 1),
                          const SizedBox(height: AppSpacing.lg),
                          _FormSection(
                            icon: Icons.schedule_rounded,
                            title: 'Fecha y hora',
                            subtitle: '¿Cuándo necesitas el traslado?',
                            showCard: false,
                            child: Row(
                              children: [
                                Expanded(
                                  child: _DateTimeTile(
                                    icon: Icons.calendar_month_rounded,
                                    label: 'Fecha',
                                    value: _formattedTripAt()
                                        .split(' · ')
                                        .first,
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
                        ],
                      ),
                    ),
                    if (_submitError != null) ...[
                      const SizedBox(height: 14),
                      AppMessageBanner(
                        tone: AppMessageTone.error,
                        message: _submitError!,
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
                                color: AppColors.onAccent,
                              ),
                            )
                          : const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.send_rounded, size: 19),
                                SizedBox(width: 9),
                                Text('Registrar traslado'),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Se registrará con el pasajero y la empresa vinculados a tu perfil.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.mutedText, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectorPicker() {
    return FormField<String>(
      validator: (_) => _selectedDestination == null
          ? 'Selecciona un sector de destino.'
          : null,
      builder: (field) => InkWell(
        borderRadius: BorderRadius.circular(AppRadius.control),
        onTap: () async {
          final sector = await _chooseSector();
          if (sector == null || !mounted) return;
          setState(() => _selectedDestination = sector);
          field.didChange(sector);
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: 'Sector de destino',
            hintText: 'Buscar sector',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: const Icon(Icons.expand_more_rounded),
            errorText: field.errorText,
          ),
          child: Text(
            _selectedDestination ?? 'Toca para buscar un sector',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: _selectedDestination == null
                  ? AppColors.mutedText
                  : AppColors.text,
            ),
          ),
        ),
      ),
    );
  }

  Future<String?> _chooseSector() async {
    final controller = TextEditingController();
    try {
      return await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheetContext) => StatefulBuilder(
          builder: (context, setSheetState) {
            final query = _normalizeSectorSearch(controller.text);
            final visibleGroups = _sectorGroups
                .map(
                  (group) => MapEntry(
                    group,
                    group.sectors
                        .where(
                          (sector) =>
                              _normalizeSectorSearch('${group.title} $sector')
                                  .contains(query),
                        )
                        .toList(),
                  ),
                )
                .where((entry) => entry.value.isNotEmpty)
                .toList();

            return SafeArea(
              child: SizedBox(
                height: MediaQuery.of(context).size.height * 0.82,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    0,
                    AppSpacing.lg,
                    AppSpacing.lg,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Selecciona un sector',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextField(
                        controller: controller,
                        autofocus: true,
                        onChanged: (_) => setSheetState(() {}),
                        decoration: const InputDecoration(
                          hintText: 'Escribe para filtrar sectores',
                          prefixIcon: Icon(Icons.search_rounded),
                          suffixIcon: Icon(Icons.tune_rounded),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Expanded(
                        child: visibleGroups.isEmpty
                            ? const Center(
                                child: Text('No encontramos ese sector.'),
                              )
                            : ListView(
                                children: [
                                  for (final entry in visibleGroups) ...[
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        AppSpacing.sm,
                                        AppSpacing.md,
                                        AppSpacing.sm,
                                        AppSpacing.xs,
                                      ),
                                      child: Text(
                                        entry.key.title,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelLarge
                                            ?.copyWith(
                                              color: AppColors.mutedGold,
                                            ),
                                      ),
                                    ),
                                    for (final sector in entry.value)
                                      ListTile(
                                        dense: true,
                                        title: Text(sector),
                                        trailing: _selectedDestination == sector
                                            ? const Icon(
                                                Icons.check_rounded,
                                                color: AppColors.green,
                                              )
                                            : null,
                                        onTap: () =>
                                            Navigator.pop(sheetContext, sector),
                                      ),
                                  ],
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
    } finally {
      controller.dispose();
    }
  }
}

class _FormSection extends StatelessWidget {
  const _FormSection({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
    this.showCard = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;
  final bool showCard;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(AppRadius.control),
              ),
              child: Icon(icon, color: AppColors.navy, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: AppColors.navy,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: AppColors.mutedText,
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
    );
    if (!showCard) return content;
    return AppSurfaceCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: content,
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
          color: isSelected ? AppColors.raisedSurface : AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(
            color: isSelected ? primary : AppColors.border,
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
                      color: AppColors.navy,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    caption,
                    style: const TextStyle(
                      color: AppColors.mutedText,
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
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Icon(icon, color: AppColors.navy, size: 20),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: AppColors.mutedText,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    value,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.navy,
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
    return AppStatePanel(
      title: title,
      message: message,
      icon: icon,
      isLoading: isLoading,
      actionLabel: onRetry == null ? null : 'Intentar de nuevo',
      onAction: onRetry,
    );
  }
}

class _SectorGroup {
  const _SectorGroup(this.title, this.sectors);

  final String title;
  final List<String> sectors;
}
