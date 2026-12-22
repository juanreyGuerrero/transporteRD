import 'package:flutter_test/flutter_test.dart';

import 'package:transporte/utils/dashboard_date_range.dart';

void main() {
  test('uses the local calendar day with an exclusive next-day boundary', () {
    final range = dashboardDayRange(DateTime(2026, 12, 22, 16, 19));

    expect(range.start, DateTime(2026, 12, 22));
    expect(range.endExclusive, DateTime(2026, 12, 23));
    expect(range.endExclusive.isAfter(range.start), isTrue);
  });
}
