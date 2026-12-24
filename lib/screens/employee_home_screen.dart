import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme/app_theme.dart';
import 'support_screen.dart';
import 'transport_request_screen.dart';
import 'trip_history_screen.dart';

class EmployeeHomeScreen extends StatefulWidget {
  const EmployeeHomeScreen({super.key, required this.client});

  final SupabaseClient client;

  @override
  State<EmployeeHomeScreen> createState() => _EmployeeHomeScreenState();
}

class _EmployeeHomeScreenState extends State<EmployeeHomeScreen> {
  int _selectedIndex = 0;
  bool _hasOpenedHistory = false;
  bool _hasOpenedSupport = false;
  String? _passengerName;
  String? _passengerId;

  @override
  void initState() {
    super.initState();
    _loadPassengerIdentity();
  }

  Future<void> _loadPassengerIdentity() async {
    final user = widget.client.auth.currentUser;
    if (user == null) return;

    try {
      final profile = await widget.client
          .from('profiles')
          .select('employee_id')
          .eq('id', user.id)
          .maybeSingle();
      final employeeId = profile?['employee_id'] as String?;
      if (employeeId == null) return;

      final passenger = await widget.client
          .from('employees')
          .select('id, employee_number, identification_number, full_name')
          .eq('id', employeeId)
          .maybeSingle();
      if (!mounted || passenger == null) return;

      final identification = passenger['identification_number'] as String?;
      final employeeNumber = passenger['employee_number'] as String?;
      setState(() {
        _passengerName = passenger['full_name'] as String?;
        _passengerId = (identification?.trim().isNotEmpty ?? false)
            ? identification
            : (employeeNumber?.trim().isNotEmpty ?? false)
            ? employeeNumber
            : passenger['id'] as String?;
      });
    } on PostgrestException {
      // Keep navigation available if profile details cannot be fetched.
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      drawer: _passengerDrawer(),
      appBar: AppBar(
        title: Text(
          _selectedIndex == 0
              ? 'Registrar traslado'
              : _selectedIndex == 1
              ? 'Mi historial'
              : 'Soporte',
        ),
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          TransportRequestScreen(client: widget.client, showAppBar: false),
          if (_hasOpenedHistory)
            TripHistoryScreen(
              client: widget.client,
              showAppBar: false,
              allowEmployeeHistory: true,
            )
          else
            const SizedBox.shrink(),
          if (_hasOpenedSupport)
            SupportCenterScreen(client: widget.client)
          else
            const SizedBox.shrink(),
        ],
      ),
    );
  }

  Widget _passengerDrawer() {
    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: AppColors.mutedGold.withValues(
                      alpha: 0.16,
                    ),
                    foregroundColor: AppColors.mutedGold,
                    child: const Icon(Icons.person_outline_rounded),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _passengerName ?? 'Pasajero',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          'ID: ${_passengerId ?? 'Cargando…'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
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
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                children: [
                  _passengerMenuItem(
                    icon: Icons.add_road_outlined,
                    label: 'Registrar traslado',
                    selected: _selectedIndex == 0,
                    onTap: () => _selectPassengerPage(0),
                  ),
                  _passengerMenuItem(
                    icon: Icons.history_outlined,
                    label: 'Mi historial',
                    selected: _selectedIndex == 1,
                    onTap: () => _selectPassengerPage(1),
                  ),
                  _passengerMenuItem(
                    icon: Icons.report_problem_outlined,
                    label: 'Reportar un problema',
                    selected: _selectedIndex == 2,
                    onTap: () => _selectPassengerPage(2),
                  ),
                ],
              ),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.door_front_door_outlined),
              title: const Text('Cerrar sesión'),
              onTap: () {
                Navigator.pop(context);
                _signOut();
              },
            ),
          ],
        ),
      ),
    );
  }

  void _selectPassengerPage(int index) {
    Navigator.pop(context);
    setState(() {
      _selectedIndex = index;
      if (index == 1) _hasOpenedHistory = true;
      if (index == 2) _hasOpenedSupport = true;
    });
  }

  Widget _passengerMenuItem({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool selected = false,
  }) {
    return ListTile(
      selected: selected,
      selectedTileColor: AppColors.mutedGold.withValues(alpha: 0.12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
      ),
      leading: Icon(icon),
      title: Text(label),
      onTap: onTap,
    );
  }
}
