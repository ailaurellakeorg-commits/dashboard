import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../models/dashboard_models.dart';
import 'dashboard_event.dart';
import 'dashboard_state.dart';

/// Holds the date range shared by every dashboard section.
class DashboardBloc extends Bloc<DashboardEvent, DashboardState> {
  DashboardBloc({DateTime Function()? now})
    : _now = now ?? DateTime.now,
      super(DashboardState(range: _defaultRange(now ?? DateTime.now))) {
    on<DashboardDateRangeChanged>(
      (event, emit) => emit(DashboardState(range: event.range)),
    );
  }

  // Time card exports began in October 2026.
  static final _firstDataDay = DateTime(2026, 10);
  static const _defaultDays = 14;

  final DateTime Function() _now;

  DashboardDateRange get availableRange => _availableRange(_now);

  static DashboardDateRange _availableRange(DateTime Function() now) {
    final current = now();
    final today = DateTime(current.year, current.month, current.day);
    return DashboardDateRange(
      start: _firstDataDay,
      end: today.isBefore(_firstDataDay) ? _firstDataDay : today,
    );
  }

  static DashboardDateRange _defaultRange(DateTime Function() now) {
    final available = _availableRange(now);
    final start = DateTime(
      available.end.year,
      available.end.month,
      available.end.day - (_defaultDays - 1),
    );
    return DashboardDateRange(
      start: start.isBefore(available.start) ? available.start : start,
      end: available.end,
    );
  }
}
