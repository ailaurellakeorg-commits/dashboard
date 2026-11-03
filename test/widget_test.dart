import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laurel_lake_dashboard/main.dart';
import 'package:laurel_lake_dashboard/models/dashboard_models.dart';
import 'package:laurel_lake_dashboard/repositories/labor_directory_repository.dart';
import 'package:laurel_lake_dashboard/repositories/time_tracking_repository.dart';
import 'package:laurel_lake_dashboard/ui/screens/dashboard/bloc/dashboard_bloc.dart';
import 'package:laurel_lake_dashboard/ui/screens/dashboard/bloc/dashboard_event.dart';
import 'package:laurel_lake_dashboard/ui/screens/dashboard_screen.dart';
import 'package:laurel_lake_dashboard/ui/widgets/trend_chart.dart';

void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      LaurelLakeDashboardApp(
        now: () => DateTime(2026, 11, 3),
        laborDirectoryRepository: _FakeLaborDirectoryRepository(),
        timeTrackingRepository: _FakeTimeTrackingRepository(),
      ),
    );
    await tester.pumpAndSettle();
  }

  String metric(WidgetTester tester, String label) => tester
      .widget<Text>(find.byKey(ValueKey('labor-metric-value-$label')))
      .data!;

  testWidgets('labor tab shows time cards for the selected range', (
    tester,
  ) async {
    await pumpApp(tester);

    expect(find.text('Labor metrics'), findsOneWidget);
    expect(find.text('Labor cost'), findsOneWidget);
    expect(metric(tester, 'Total hours'), '16.0');
    expect(metric(tester, 'Overtime hours'), '1.5');
    expect(find.byType(MultiTrendChart), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('time-entries-summary')))
          .data,
      '2 days with time cards · 2 employees · 16.00 h',
    );

    final timeGroup = find.byKey(const ValueKey('time-entries-group-53'));
    await tester.ensureVisible(timeGroup);
    await tester.tap(timeGroup);
    await tester.pumpAndSettle();
    expect(find.text('RG1 12.00 · OT1 1.50'), findsOneWidget);
    expect(find.text('Not in employee directory'), findsOneWidget);
    await tester.tap(timeGroup);
    await tester.pumpAndSettle();

    final showAllKey = const ValueKey('toggle-all-departments');
    await tester.ensureVisible(find.byKey(showAllKey));
    await tester.tap(find.byKey(showAllKey));
    await tester.pumpAndSettle();
    final chart = tester.widget<MultiTrendChart>(find.byType(MultiTrendChart));
    expect(chart.series.map((series) => series.label), [
      'Total',
      'Housekeeping',
    ]);
    expect(
      chart.series.first.points.map((point) => point.value).whereType<double>(),
      [9.5, 6.5],
    );

    await tester.ensureVisible(find.byTooltip('Expand department'));
    await tester.tap(find.byTooltip('Expand department'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Avery Brooks').last);
    expect(find.text('Hourly · \$30/hr'), findsOneWidget);
    expect(find.text('RG1 8.0 + OT1 1.5'), findsNWidgets(2));
    expect(find.text('RG1 4.0'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('changing the date range filters labor data', (tester) async {
    await pumpApp(tester);
    expect(metric(tester, 'Total hours'), '16.0');

    tester
        .element(find.byType(DashboardScreen))
        .read<DashboardBloc>()
        .add(
          DashboardDateRangeChanged(
            DashboardDateRange(
              start: DateTime(2026, 10, 30),
              end: DateTime(2026, 10, 30),
            ),
          ),
        );
    await tester.pumpAndSettle();

    expect(metric(tester, 'Total hours'), '6.5');
    expect(metric(tester, 'Overtime hours'), '0.0');
    expect(
      find.text('1 day with time cards · 2 employees · 6.50 h'),
      findsOneWidget,
    );

    tester
        .element(find.byType(DashboardScreen))
        .read<DashboardBloc>()
        .add(
          DashboardDateRangeChanged(
            DashboardDateRange(
              start: DateTime(2026, 10, 25),
              end: DateTime(2026, 10, 26),
            ),
          ),
        );
    await tester.pumpAndSettle();

    expect(metric(tester, 'Total hours'), '0.0');
    expect(find.text('No time cards in the selected range.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sections without a data source say so', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('Census'));
    await tester.pumpAndSettle();

    expect(
      find.text('No data source is connected for this section yet.'),
      findsOneWidget,
    );
  });
}

TimeTrackingSnapshot _day(
  int day,
  List<TimeTrackingEntry> entries,
  Map<String, double> totals,
) => TimeTrackingSnapshot(
  sourceFile: 'yesterday_2610${day}_at_2026103122.xml',
  reportDate: DateTime(2026, 10, day),
  exportedAt: DateTime(2026, 10, 31, 22, 35),
  payCodes: const ['RG1', 'OT1'],
  totalsByPayCode: totals,
  totalHours: totals.values.fold(0, (a, b) => a + b),
  entries: entries,
);

class _FakeTimeTrackingRepository implements TimeTrackingRepository {
  @override
  Future<List<TimeTrackingSnapshot>> loadDays() async => [
    _day(
      29,
      const [
        TimeTrackingEntry(
          employeeCode: '1',
          name: 'Avery Brooks',
          hours: {'RG1': 8, 'OT1': 1.5},
          totalHours: 9.5,
        ),
        TimeTrackingEntry(
          employeeCode: '2',
          name: 'Taylor Carter',
          hours: {},
          totalHours: 0,
        ),
      ],
      const {'RG1': 8, 'OT1': 1.5},
    ),
    _day(
      30,
      const [
        TimeTrackingEntry(
          employeeCode: '1',
          name: 'Avery Brooks',
          hours: {'RG1': 4},
          totalHours: 4,
        ),
        TimeTrackingEntry(
          employeeCode: '999',
          name: 'Unknown Person',
          hours: {'RG1': 2.5},
          totalHours: 2.5,
        ),
      ],
      const {'RG1': 6.5},
    ),
  ];
}

class _FakeLaborDirectoryRepository implements LaborDirectoryRepository {
  @override
  Future<List<LaborDepartment>> loadDepartments() async => const [
    LaborDepartment(
      code: '53',
      name: 'Housekeeping',
      employees: [
        LaborEmployee(
          code: '1',
          name: 'Avery Brooks',
          rateType: 'hourly',
          rateAmount: 30,
        ),
        LaborEmployee(
          code: '2',
          name: 'Taylor Carter',
          rateType: 'salary',
          rateAmount: 40,
        ),
      ],
    ),
  ];
}
