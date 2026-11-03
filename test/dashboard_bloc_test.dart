import 'package:flutter_test/flutter_test.dart';
import 'package:laurel_lake_dashboard/models/dashboard_models.dart';
import 'package:laurel_lake_dashboard/ui/screens/dashboard/bloc/dashboard_bloc.dart';
import 'package:laurel_lake_dashboard/ui/screens/dashboard/bloc/dashboard_event.dart';

void main() {
  test('defaults to the last 14 days ending today', () async {
    final bloc = DashboardBloc(now: () => DateTime(2026, 11, 3, 15));

    expect(bloc.state.range.start, DateTime(2026, 10, 21));
    expect(bloc.state.range.end, DateTime(2026, 11, 3));
    expect(bloc.availableRange.start, DateTime(2026, 10));
    expect(bloc.availableRange.end, DateTime(2026, 11, 3));
    await bloc.close();
  });

  test('default range never starts before the first data day', () async {
    final bloc = DashboardBloc(now: () => DateTime(2026, 10, 7));

    expect(bloc.state.range.start, DateTime(2026, 10));
    expect(bloc.state.range.end, DateTime(2026, 10, 7));
    await bloc.close();
  });

  test('emits the newly selected range', () async {
    final bloc = DashboardBloc(now: () => DateTime(2026, 11, 3));
    final range = DashboardDateRange(
      start: DateTime(2026, 10, 29),
      end: DateTime(2026, 10, 30),
    );
    final next = bloc.stream.first;

    bloc.add(DashboardDateRangeChanged(range));

    expect((await next).range, range);
    await bloc.close();
  });
}
