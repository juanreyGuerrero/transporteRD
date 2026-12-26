import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_localizations.dart';
import '../services/chat_notification_service.dart';
import '../services/profile_service.dart';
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
  ChatNotificationService? _chatNotifications;

  @override
  void initState() {
    super.initState();
    _loadPassengerIdentity();
    _initChatNotifications();
  }

  @override
  void dispose() {
    _chatNotifications?.removeListener(_onChatNotification);
    _chatNotifications?.dispose();
    super.dispose();
  }

  void _initChatNotifications() {
    final user = widget.client.auth.currentUser;
    if (user == null) return;
    final service = ChatNotificationService(
      widget.client,
      userId: user.id,
      operatorMode: false,
    );
    service.addListener(_onChatNotification);
    service.start();
    _chatNotifications = service;
  }

  void _onChatNotification() {
    if (!mounted) return;
    final event = _chatNotifications?.latestEvent;
    if (_selectedIndex == 2) {
      _chatNotifications?.markAllRead();
      setState(() {});
      return;
    }
    setState(() {});
    if (event == null) return;
    final l10n = AppLocalizations.of(context);
    final title = event.type == ChatNotificationType.driverReplied
        ? l10n.driverRepliedTitle
        : l10n.newChatMessageTitle;
    final preview = (event.preview ?? '').trim();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(preview.isEmpty ? title : '$title: $preview'),
        action: SnackBarAction(
          label: l10n.viewAction,
          onPressed: () {
            if (!mounted) return;
            _chatNotifications?.markAllRead();
            setState(() {
              _selectedIndex = 2;
              _hasOpenedSupport = true;
            });
          },
        ),
      ),
    );
  }

  Future<void> _loadPassengerIdentity() async {
    final user = widget.client.auth.currentUser;
    if (user == null) return;

    try {
      final passenger =
          await ProfileService(widget.client).fetchPassengerIdentity(user.id);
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
    final l10n = AppLocalizations.of(context);
    final unreadCount = _chatNotifications?.unreadCount ?? 0;
    return Scaffold(
      drawer: _passengerDrawer(l10n, unreadCount),
      appBar: AppBar(
        leading: Builder(
          builder: (context) => IconButton(
            tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
            onPressed: () => Scaffold.of(context).openDrawer(),
            icon: Badge(
              isLabelVisible: unreadCount > 0,
              label: Text('$unreadCount'),
              child: const Icon(Icons.menu),
            ),
          ),
        ),
        title: Text(
          _selectedIndex == 0
              ? l10n.registerTrip
              : _selectedIndex == 1
              ? l10n.myHistory
              : l10n.support,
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

  Widget _passengerDrawer(AppLocalizations l10n, int unreadCount) {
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
                    label: l10n.registerTrip,
                    selected: _selectedIndex == 0,
                    onTap: () => _selectPassengerPage(0),
                  ),
                  _passengerMenuItem(
                    icon: Icons.history_outlined,
                    label: l10n.myHistory,
                    selected: _selectedIndex == 1,
                    onTap: () => _selectPassengerPage(1),
                  ),
                  _passengerMenuItem(
                    icon: Icons.report_problem_outlined,
                    label: l10n.reportProblem,
                    badgeCount: unreadCount,
                    selected: _selectedIndex == 2,
                    onTap: () => _selectPassengerPage(2),
                  ),
                ],
              ),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.door_front_door_outlined),
              title: Text(l10n.signOut),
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
    if (index == 2) {
      _chatNotifications?.markAllRead();
    }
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
    int badgeCount = 0,
  }) {
    return ListTile(
      selected: selected,
      selectedTileColor: AppColors.mutedGold.withValues(alpha: 0.12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
      ),
      leading: Badge(
        isLabelVisible: badgeCount > 0,
        label: Text('$badgeCount'),
        child: Icon(icon),
      ),
      title: Text(label),
      onTap: onTap,
    );
  }
}
