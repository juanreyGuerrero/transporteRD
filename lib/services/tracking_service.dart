import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

class DriverLocationSnapshot {
  const DriverLocationSnapshot({
    required this.profileId,
    required this.companyId,
    required this.latitude,
    required this.longitude,
    this.heading,
    this.speed,
    required this.isTracking,
    this.updatedAt,
    this.driverName,
    this.companyName,
  });

  final String profileId;
  final String companyId;
  final double latitude;
  final double longitude;
  final double? heading;
  final double? speed;
  final bool isTracking;
  final DateTime? updatedAt;
  final String? driverName;
  final String? companyName;

  factory DriverLocationSnapshot.fromRow(
    Map<String, dynamic> row, {
    String? driverName,
    String? companyName,
  }) {
    return DriverLocationSnapshot(
      profileId: row['profile_id'] as String,
      companyId: row['company_id'] as String,
      latitude: (row['latitude'] as num).toDouble(),
      longitude: (row['longitude'] as num).toDouble(),
      heading: (row['heading'] as num?)?.toDouble(),
      speed: (row['speed'] as num?)?.toDouble(),
      isTracking: row['is_tracking'] == true,
      updatedAt: DateTime.tryParse(row['updated_at'] as String? ?? ''),
      driverName: driverName,
      companyName: companyName,
    );
  }
}

class TrackingService {
  const TrackingService(this._client);

  final SupabaseClient _client;

  Future<void> upsertLocation({
    required String profileId,
    required String companyId,
    required double latitude,
    required double longitude,
    double? heading,
    double? speed,
    bool isTracking = true,
  }) {
    return _client.from('driver_locations').upsert({
      'profile_id': profileId,
      'company_id': companyId,
      'latitude': latitude,
      'longitude': longitude,
      'heading': heading,
      'speed': speed,
      'is_tracking': isTracking,
    });
  }

  Future<void> stopTracking(String profileId) {
    return _client
        .from('driver_locations')
        .update({'is_tracking': false})
        .eq('profile_id', profileId);
  }

  Future<List<DriverLocationSnapshot>> fetchActiveDrivers({
    String? companyId,
  }) async {
    var query = _client
        .from('driver_locations')
        .select(
          'profile_id, company_id, latitude, longitude, heading, speed, '
          'is_tracking, updated_at',
        )
        .eq('is_tracking', true);
    if (companyId != null) {
      query = query.eq('company_id', companyId);
    }
    final rows = List<Map<String, dynamic>>.from(
      await query.order('updated_at', ascending: false),
    );
    if (rows.isEmpty) return const [];

    final profileIds =
        rows.map((row) => row['profile_id'] as String).toSet().toList();
    final companyIds =
        rows.map((row) => row['company_id'] as String).toSet().toList();

    final profilesRows = await _client
        .from('profiles')
        .select('id, full_name')
        .inFilter('id', profileIds);
    final companiesRows = await _client
        .from('companies')
        .select('id, name')
        .inFilter('id', companyIds);

    final driverNames = <String, String>{
      for (final row in profilesRows)
        row['id'] as String: (row['full_name'] as String? ?? '').trim(),
    };
    final companyNames = <String, String>{
      for (final row in companiesRows)
        row['id'] as String: (row['name'] as String? ?? '').trim(),
    };

    return rows.map((row) {
      final profileId = row['profile_id'] as String;
      final cid = row['company_id'] as String;
      return DriverLocationSnapshot.fromRow(
        row,
        driverName: driverNames[profileId],
        companyName: companyNames[cid],
      );
    }).toList();
  }

  RealtimeChannel subscribeToDriverLocations({
    String? companyId,
    required void Function() onChanged,
  }) {
    final filter = companyId == null
        ? null
        : PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'company_id',
            value: companyId,
          );
    return _client
        .channel('driver-locations-${companyId ?? 'global'}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'driver_locations',
          filter: filter,
          callback: (_) => onChanged(),
        )
        .subscribe();
  }
}
