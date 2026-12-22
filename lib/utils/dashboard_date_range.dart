typedef DashboardDayRange = ({DateTime start, DateTime endExclusive});

DashboardDayRange dashboardDayRange(DateTime localDate) {
  final start = DateTime(localDate.year, localDate.month, localDate.day);
  final endExclusive = DateTime(
    localDate.year,
    localDate.month,
    localDate.day + 1,
  );
  return (start: start, endExclusive: endExclusive);
}
