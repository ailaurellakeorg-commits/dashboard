import 'package:flutter_test/flutter_test.dart';
import 'package:laurel_lake_dashboard/models/dashboard_models.dart';
import 'package:laurel_lake_dashboard/ui/screens/dashboard/bloc/dashboard_bloc.dart';
import 'package:laurel_lake_dashboard/ui/screens/dashboard/bloc/dashboard_event.dart';

void main() {
  test('defaults to the last 14 days ending today', () async {
    final bloc = DashboardBloc(now: () => DateTime(2026, 11, 3, 15));

    expect(bloc.state.range.start, DateTime(2026, 10, 21));
    expect(bloc.state.range.end, DateTime(2026, 11, 3));
    expect(bloc.state.censusRange.start, DateTime(2026, 11, 1));
    expect(bloc.state.censusRange.end, DateTime(2026, 11, 3));
    expect(bloc.availableRange.start, DateTime(2026, 10));
    expect(bloc.availableRange.end, DateTime(2026, 11, 3));
    await bloc.close();
  });

  test('default range never starts before the first data day', () async {
    final bloc = DashboardBloc(now: () => DateTime(2026, 10, 7));

    expect(bloc.state.range.start, DateTime(2026, 10));
    expect(bloc.state.range.end, DateTime(2026, 10, 7));
    expect(bloc.state.censusRange.start, DateTime(2026, 10, 1));
    expect(bloc.state.censusRange.end, DateTime(2026, 10, 7));
    await bloc.close();
  });

  test('labor and census ranges change independently', () async {
    final bloc = DashboardBloc(now: () => DateTime(2026, 11, 3));
    final laborRange = DashboardDateRange(
      start: DateTime(2026, 10, 29),
      end: DateTime(2026, 10, 30),
    );
    final censusRange = bloc.monthRange(2026, 10);

    bloc.add(DashboardDateRangeChanged(laborRange));
    await bloc.stream.first;
    bloc.add(DashboardCensusRangeChanged(censusRange));
    await bloc.stream.first;

    expect(bloc.state.range, laborRange);
    expect(bloc.state.censusRange, censusRange);
    expect(censusRange.start, DateTime(2026, 10));
    expect(censusRange.end, DateTime(2026, 10, 31));
    await bloc.close();
  });

  test('month range is cut off at today', () async {
    final bloc = DashboardBloc(now: () => DateTime(2026, 11, 3));

    final range = bloc.monthRange(2026, 11);

    expect(range.start, DateTime(2026, 11));
    expect(range.end, DateTime(2026, 11, 3));
    await bloc.close();
  });
}
