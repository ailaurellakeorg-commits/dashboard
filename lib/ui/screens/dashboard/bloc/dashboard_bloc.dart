import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../models/dashboard_models.dart';
import 'dashboard_event.dart';
import 'dashboard_state.dart';

/// Holds the date range of each dashboard section.
class DashboardBloc extends Bloc<DashboardEvent, DashboardState> {
  DashboardBloc({DateTime Function()? now})
    : _now = now ?? DateTime.now,
      super(
        DashboardState(
          range: _defaultRange(now ?? DateTime.now),
          censusRange: _defaultCensusRange(now ?? DateTime.now),
        ),
      ) {
    on<DashboardDateRangeChanged>(
      (event, emit) => emit(
        DashboardState(range: event.range, censusRange: state.censusRange),
      ),
    );
    on<DashboardCensusRangeChanged>(
      (event, emit) =>
          emit(DashboardState(range: state.range, censusRange: event.range)),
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

  static DashboardDateRange _defaultCensusRange(DateTime Function() now) {
    final available = _availableRange(now);
    final monthStart = DateTime(available.end.year, available.end.month);
    return DashboardDateRange(
      start: monthStart.isBefore(available.start)
          ? available.start
          : monthStart,
      end: available.end,
    );
  }

  /// A whole calendar month, cut off at the available range.
  DashboardDateRange monthRange(int year, int month) {
    final available = availableRange;
    final full = DashboardDateRange.month(year, month);
    return DashboardDateRange(
      start: full.start.isBefore(available.start)
          ? available.start
          : full.start,
      end: full.end.isAfter(available.end) ? available.end : full.end,
    );
  }
}
