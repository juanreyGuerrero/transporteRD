import 'package:flutter_test/flutter_test.dart';
import 'package:transporte/data/sector_groups.dart';

void main() {
  group('santoDomingoSectorGroups', () {
    test('contains non-empty groups and sectors', () {
      expect(santoDomingoSectorGroups, isNotEmpty);
      for (final group in santoDomingoSectorGroups) {
        expect(group.title.trim(), isNotEmpty);
        expect(group.sectors, isNotEmpty);
        for (final sector in group.sectors) {
          expect(sector.trim(), isNotEmpty);
        }
      }
    });
  });
}
