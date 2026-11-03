import '../../../../models/dashboard_models.dart';

class DashboardState {
  const DashboardState({required this.range, required this.censusRange});

  /// Range for the Labor section.
  final DashboardDateRange range;

  /// Range for the Census section.
  final DashboardDateRange censusRange;
}
