import '../../../../models/dashboard_models.dart';

sealed class DashboardEvent {
  const DashboardEvent();
}

class DashboardDateRangeChanged extends DashboardEvent {
  const DashboardDateRangeChanged(this.range);

  final DashboardDateRange range;
}

class DashboardCensusRangeChanged extends DashboardEvent {
  const DashboardCensusRangeChanged(this.range);

  final DashboardDateRange range;
}
