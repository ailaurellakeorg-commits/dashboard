import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laurel_lake_dashboard/main.dart';
import 'package:laurel_lake_dashboard/models/dashboard_models.dart';
import 'package:laurel_lake_dashboard/repositories/census_repository.dart';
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
        censusRepository: _FakeCensusRepository(),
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

    expect(find.text('Hours by department'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('pie-total'))).data,
      '16.0 h',
    );
    final timeGroup = find.byKey(const ValueKey('time-entries-group-53'));
    await tester.ensureVisible(timeGroup);
    await tester.tap(timeGroup);
    await tester.pumpAndSettle();
    expect(find.text('RG1 12.00 · OT1 1.50'), findsOneWidget);
    expect(find.text('Not in employee directory'), findsNWidgets(2));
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
    expect(find.text('No time cards in the selected range.'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('per period mode shows pay period totals by pay code', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.text('Per period'));
    await tester.pumpAndSettle();

    expect(metric(tester, 'Total hours'), '23.0');
    expect(find.byType(MultiTrendChart), findsNothing);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('time-entries-summary')))
          .data,
      '1 pay period with time cards · 1 employees · 23.00 h',
    );
    expect(find.text('Oct 18 – Oct 31'), findsNWidgets(2));
    expect(find.byIcon(Icons.calendar_month_outlined), findsNothing);
    await tester.ensureVisible(find.byTooltip('Expand department'));
    await tester.tap(find.byTooltip('Expand department'));
    await tester.pumpAndSettle();
    expect(find.text('RG1 20.0 + PTO 3.0'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('per period mode compares the selected pay periods', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Per period'));
    await tester.pumpAndSettle();
    expect(metric(tester, 'Total hours'), '23.0');

    await tester.tap(find.widgetWithText(FilterChip, 'Oct 4 – Oct 17'));
    await tester.pumpAndSettle();
    expect(metric(tester, 'Total hours'), '63.0');
    expect(find.text('Oct 4 – Oct 17'), findsNWidgets(2));
    expect(find.text('Oct 18 – Oct 31'), findsNWidgets(2));

    await tester.tap(find.widgetWithText(FilterChip, 'Oct 18 – Oct 31'));
    await tester.pumpAndSettle();
    expect(metric(tester, 'Total hours'), '40.0');

    await tester.tap(find.widgetWithText(FilterChip, 'Oct 4 – Oct 17'));
    await tester.pumpAndSettle();
    expect(metric(tester, 'Total hours'), '0.0');
    expect(find.text('Select at least one pay period.'), findsNWidgets(2));
  });

  testWidgets('census tab shows daily census by payer for the range', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.text('Census'));
    await tester.pumpAndSettle();

    expect(find.text('Census metrics'), findsOneWidget);
    expect(metric(tester, 'Average census'), '26.0');
    expect(metric(tester, 'Peak census'), '41');
    expect(metric(tester, 'Lowest census'), '11');
    expect(metric(tester, 'Latest census'), '41');
    expect(find.text('October 1–31, 2026'), findsOneWidget);
    expect(find.byType(MultiTrendChart), findsOneWidget);
    expect(find.text('Private Pay'), findsNWidgets(2));
    expect(find.text('Payer distribution'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('pie-total'))).data,
      '806 days',
    );

    final showAll = const ValueKey('toggle-all-payers');
    await tester.ensureVisible(find.byKey(showAll));
    await tester.tap(find.byKey(showAll));
    await tester.pumpAndSettle();
    final chart = tester.widget<MultiTrendChart>(find.byType(MultiTrendChart));
    expect(chart.series.map((series) => series.label), [
      'Total',
      'Private Pay',
      'Medicare A',
    ]);
    expect(chart.startAtZero, isTrue);
    expect(
      chart.series.first.points.map((point) => point.value).whereType<double>(),
      hasLength(31),
    );
    expect(find.text('N/A'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sections without a data source say so', (tester) async {
    await pumpApp(tester);

    expect(find.text('Overview'), findsNothing);
    expect(find.text('Expense'), findsNothing);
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
  Future<TimeTrackingData> load() async => TimeTrackingData(
    periods: [
      TimeTrackingSnapshot(
        sourceFile:
            'previous_period_from_261004_to_261017_at_20261031223505.xml',
        reportDate: DateTime(2026, 10, 4),
        endDate: DateTime(2026, 10, 17),
        exportedAt: DateTime(2026, 10, 31, 22, 35),
        payCodes: const ['RG1'],
        totalsByPayCode: const {'RG1': 40},
        totalHours: 40,
        entries: const [
          TimeTrackingEntry(
            employeeCode: '2',
            name: 'Taylor Carter',
            hours: {'RG1': 40},
            totalHours: 40,
          ),
        ],
      ),
      TimeTrackingSnapshot(
        sourceFile:
            'previous_period_from_261018_to_261031_at_20261103043955.xml',
        reportDate: DateTime(2026, 10, 18),
        endDate: DateTime(2026, 10, 31),
        exportedAt: DateTime(2026, 11, 3, 4, 39),
        payCodes: const ['RG1', 'PTO'],
        totalsByPayCode: const {'RG1': 20, 'PTO': 3},
        totalHours: 23,
        entries: const [
          TimeTrackingEntry(
            employeeCode: '1',
            name: 'Avery Brooks',
            hours: {'RG1': 20, 'PTO': 3},
            totalHours: 23,
          ),
        ],
      ),
    ],
    days: [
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
    ],
  );
}

class _FakeCensusRepository implements CensusRepository {
  @override
  Future<CensusData> load() async {
    final days = List.generate(31, (index) => index + 1);
    return CensusData(
      months: [
        CensusMonth(
          year: 2026,
          month: 10,
          sourceFile: '20261103044048.json',
          extractedAt: DateTime(2026, 11, 3, 4, 40),
          payers: [
            CensusPayer(
              name: 'Private Pay',
              code: 'PVT',
              type: 'Paid',
              dailyByDay: {for (final day in days) day: 10},
            ),
            CensusPayer(
              name: 'Medicare A',
              code: 'MCA',
              type: 'Paid',
              dailyByDay: {for (final day in days) day: day},
            ),
          ],
          totalByDay: {for (final day in days) day: 10 + day},
        ),
      ],
    );
  }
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
