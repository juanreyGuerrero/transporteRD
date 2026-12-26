import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../l10n/app_localizations.dart';
import '../../services/profile_service.dart';
import '../../services/tracking_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_components.dart';

class DriverTrackingScreen extends StatefulWidget {
  const DriverTrackingScreen({
    super.key,
    required this.client,
    this.isGlobalAdmin = false,
  });

  final SupabaseClient client;
  final bool isGlobalAdmin;

  @override
  State<DriverTrackingScreen> createState() => _DriverTrackingScreenState();
}

class _DriverTrackingScreenState extends State<DriverTrackingScreen> {
  static const _defaultCenter = LatLng(18.4861, -69.9312);

  final _mapController = MapController();
  List<DriverLocationSnapshot> _drivers = const [];
  String? _companyId;
  bool _isLoading = true;
  String? _error;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  @override
  void dispose() {
    final channel = _channel;
    if (channel != null) {
      unawaited(widget.client.removeChannel(channel));
    }
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final user = widget.client.auth.currentUser;
    if (user == null) {
      setState(() {
        _error = 'Inicia sesión para ver el rastreo.';
        _isLoading = false;
      });
      return;
    }

    try {
      String? companyId;
      if (!widget.isGlobalAdmin) {
        final profile =
            await ProfileService(widget.client).fetchProfile(user.id);
        companyId = profile?['company_id'] as String?;
      }
      _companyId = companyId;
      await _loadDrivers();
      _channel ??= TrackingService(widget.client).subscribeToDriverLocations(
        companyId: _companyId,
        onChanged: () => unawaited(_loadDrivers()),
      );
    } on PostgrestException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _isLoading = false;
      });
    }
  }

  Future<void> _loadDrivers() async {
    try {
      final drivers = await TrackingService(widget.client)
          .fetchActiveDrivers(companyId: _companyId);
      if (!mounted) return;
      setState(() {
        _drivers = drivers;
        _isLoading = false;
        _error = null;
      });
    } on PostgrestException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _isLoading = false;
      });
    }
  }

  void _focusDriver(DriverLocationSnapshot driver) {
    _mapController.move(LatLng(driver.latitude, driver.longitude), 15);
  }

  String _formatUpdatedAt(DateTime? updatedAt) {
    if (updatedAt == null) return 'Reciente';
    final local = updatedAt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return AppStatePanel(
        title: l10n.liveTracking,
        message: _error!,
        icon: Icons.gps_off_rounded,
        actionLabel: l10n.retry,
        onAction: _init,
      );
    }

    final initialCenter = _drivers.isNotEmpty
        ? LatLng(_drivers.first.latitude, _drivers.first.longitude)
        : _defaultCenter;

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSectionHeader(
            title: l10n.liveTracking,
            description: '${_drivers.length} activos',
            trailing: IconButton(
              tooltip: l10n.retry,
              onPressed: _loadDrivers,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Expanded(
            flex: 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.card),
              child: FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: initialCenter,
                  initialZoom: _drivers.isNotEmpty ? 13 : 12,
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.goedvalet.transporte',
                  ),
                  MarkerLayer(
                    markers: _drivers.map((driver) {
                      final label = (driver.driverName ?? '').isNotEmpty
                          ? driver.driverName!
                          : 'Operador';
                      return Marker(
                        point: LatLng(driver.latitude, driver.longitude),
                        width: 140,
                        height: 64,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: AppColors.navy),
                              ),
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.text,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.directions_bus_rounded,
                              color: AppColors.navy,
                              size: 28,
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Expanded(
            flex: 2,
            child: _drivers.isEmpty
                ? Center(
                    child: Text(
                      l10n.noActiveDrivers,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: AppColors.mutedText),
                    ),
                  )
                : ListView.separated(
                    itemCount: _drivers.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final driver = _drivers[index];
                      final name = (driver.driverName ?? '').isNotEmpty
                          ? driver.driverName!
                          : 'Operador';
                      final company = (driver.companyName ?? '').isNotEmpty
                          ? '${driver.companyName} · '
                          : '';
                      final speedKmh = driver.speed == null
                          ? ''
                          : ' · ${(driver.speed! * 3.6).toStringAsFixed(0)} km/h';
                      return Card(
                        margin: EdgeInsets.zero,
                        child: ListTile(
                          leading: const CircleAvatar(
                            backgroundColor: AppColors.successSurface,
                            child: Icon(
                              Icons.gps_fixed_rounded,
                              color: AppColors.green,
                            ),
                          ),
                          title: Text(name),
                          subtitle: Text(
                            '$company${_formatUpdatedAt(driver.updatedAt)}$speedKmh',
                          ),
                          trailing: const Icon(Icons.my_location_rounded),
                          onTap: () => _focusDriver(driver),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
