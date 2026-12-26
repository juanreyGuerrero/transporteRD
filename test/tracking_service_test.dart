import 'package:flutter_test/flutter_test.dart';
import 'package:transporte/services/tracking_service.dart';

void main() {
  group('DriverLocationSnapshot', () {
    test('parses row coordinates, speed, and metadata', () {
      final snapshot = DriverLocationSnapshot.fromRow(
        {
          'profile_id': 'user-1',
          'company_id': 'comp-1',
          'latitude': 18.4861,
          'longitude': -69.9312,
          'heading': 90,
          'speed': 12.5,
          'is_tracking': true,
          'updated_at': '2026-12-26T18:00:00Z',
        },
        driverName: 'Carlos Ruiz',
        companyName: 'GOED',
      );

      expect(snapshot.profileId, 'user-1');
      expect(snapshot.companyId, 'comp-1');
      expect(snapshot.latitude, 18.4861);
      expect(snapshot.longitude, -69.9312);
      expect(snapshot.heading, 90.0);
      expect(snapshot.speed, 12.5);
      expect(snapshot.isTracking, isTrue);
      expect(snapshot.driverName, 'Carlos Ruiz');
      expect(snapshot.companyName, 'GOED');
    });
  });
}
