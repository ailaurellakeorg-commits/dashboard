import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laurel_lake_dashboard/main.dart';
import 'package:laurel_lake_dashboard/models/dashboard_models.dart';
import 'package:laurel_lake_dashboard/repositories/census_repository.dart';
import 'package:laurel_lake_dashboard/repositories/job_hours_repository.dart';
import 'package:laurel_lake_dashboard/repositories/labor_directory_repository.dart';
import 'package:laurel_lake_dashboard/repositories/time_tracking_repository.dart';
import 'package:laurel_lake_dashboard/ui/screens/dashboard/bloc/dashboard_bloc.dart';
import 'package:laurel_lake_dashboard/ui/screens/dashboard/bloc/dashboard_event.dart';
import 'package:laurel_lake_dashboard/ui/screens/dashboard_screen.dart';
import 'package:laurel_lake_dashboard/ui/widgets/detail_matrices.dart';
import 'package:laurel_lake_dashboard/ui/widgets/trend_chart.dart';

void main() {
  Future<void> pumpApp(
    WidgetTester tester, {
    bool startOnCensus = false,
    bool failFacilities = false,
    JobHoursRepository? jobHoursRepository,
  }) async {
    await tester.pumpWidget(
      LaurelLakeDashboardApp(
        now: () => DateTime(2026, 11, 3),
        laborDirectoryRepository: _FakeLaborDirectoryRepository(),
        timeTrackingRepository: _FakeTimeTrackingRepository(),
        jobHoursRepository: jobHoursRepository ?? _FakeJobHoursRepository(),
        censusRepository: _FakeCensusRepository(failFacilities: failFacilities),
      ),
    );
    await tester.pumpAndSettle();
    if (!startOnCensus) {
      await tester.tap(find.text('Labor').first);
      await tester.pumpAndSettle();
    }
  }

  String metric(WidgetTester tester, String label) => tester
      .widget<Text>(find.byKey(ValueKey('labor-metric-value-$label')))
      .data!;

  String jobHoursMetric(WidgetTester tester, String label) => tester
      .widget<Text>(find.byKey(ValueKey('job-hours-metric-value-$label')))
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
    expect(find.text('Time entries'), findsNothing);

    expect(find.text('Hours by department'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('pie-total'))).data,
      '16.0 h',
    );
    expect(find.text('Not in employee directory'), findsOneWidget);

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
    expect(find.text('Time entries'), findsNothing);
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
    expect(find.text('Select at least one pay period.'), findsOneWidget);
  });

  testWidgets('census tab shows daily census by payer for the range', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.text('Census'));
    await tester.pumpAndSettle();

    expect(find.text('Census metrics'), findsOneWidget);
    expect(metric(tester, 'Average census'), '12.0');
    expect(metric(tester, 'Peak census'), '13');
    expect(metric(tester, 'Lowest census'), '11');
    expect(metric(tester, 'Latest census'), '13');
    expect(find.text('November 1–3, 2026'), findsOneWidget);
    expect(find.byType(MultiTrendChart), findsOneWidget);
    expect(find.text('Private Pay'), findsNWidgets(2));
    expect(find.text('Payer distribution'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('pie-total'))).data,
      '36 days',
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
      hasLength(3),
    );
    expect(find.text('N/A'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard opens on Census for the current month', (
    tester,
  ) async {
    await pumpApp(tester, startOnCensus: true);

    expect(find.text('Census metrics'), findsOneWidget);
    expect(find.text('November 1–3, 2026'), findsOneWidget);
    expect(find.text('Labor metrics'), findsNothing);
  });

  testWidgets('Job Hours tab supports day and pay-period views', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Job Hours').first);
    await tester.pumpAndSettle();

    expect(find.text('Job Hours metrics'), findsOneWidget);
    expect(find.text('Job code'), findsNothing);
    expect(find.text('Daily Job Hours'), findsOneWidget);
    expect(jobHoursMetric(tester, 'Total hours'), '26.5');
    expect(find.text('Hours by Job Code'), findsNothing);
    expect(find.byKey(const ValueKey('pie-total')), findsNothing);
    expect(find.byType(MultiTrendChart), findsOneWidget);
    expect(
      tester.widget<JobHoursMatrix>(find.byType(JobHoursMatrix)).jobCodes,
      ['CNA', 'Dietary', 'Nursing'],
    );
    expect(
      find.byKey(const ValueKey('job-code-toggle-Nursing')),
      findsOneWidget,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('job-code-toggle-Nursing')),
    );
    await tester.tap(find.byKey(const ValueKey('job-code-toggle-Nursing')));
    await tester.pumpAndSettle();
    final dailyChart = tester.widget<MultiTrendChart>(
      find.byType(MultiTrendChart),
    );
    expect(dailyChart.series.map((series) => series.label), [
      'Total',
      'Nursing',
    ]);
    expect(find.text('RG1 8.0 + OT1 1.5'), findsOneWidget);

    await tester.ensureVisible(find.text('Per period'));
    await tester.tap(find.text('Per period'));
    await tester.pumpAndSettle();
    expect(find.text('Hours by pay period'), findsOneWidget);
    expect(jobHoursMetric(tester, 'Total hours'), '23.0');
    expect(find.text('Oct 18 – Oct 31'), findsNWidgets(3));
    expect(find.byType(MultiTrendChart), findsOneWidget);

    final earlierPeriod = find.widgetWithText(FilterChip, 'Oct 4 – Oct 17');
    await tester.ensureVisible(earlierPeriod);
    await tester.tap(earlierPeriod);
    await tester.pumpAndSettle();
    expect(jobHoursMetric(tester, 'Total hours'), '63.0');
    expect(find.text('RG1 20.0 + PTO 3.0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'facility census tables start collapsed and control chart series',
    (tester) async {
      await pumpApp(tester);
      await tester.tap(find.text('Census'));
      await tester.pumpAndSettle();

      expect(find.text('AL census'), findsOneWidget);
      expect(find.text('IL census'), findsOneWidget);
      expect(find.text('UNIT'), findsNothing);
      expect(find.text('Level of care / payer'), findsNothing);
      expect(
        find.byKey(
          const ValueKey(
            'facility-AL-2026-11-01T00:00:00.000-2026-11-03T00:00:00.000',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const ValueKey(
            'facility-IL-2026-11-01T00:00:00.000-2026-11-03T00:00:00.000',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text('101'), findsNothing);
      expect(find.text('201'), findsNothing);
      expect(find.text('Total census'), findsNWidgets(3));

      final alSelection = find.byKey(const ValueKey('facility-toggle-AL'));
      await tester.ensureVisible(alSelection);
      await tester.tap(alSelection);
      await tester.pumpAndSettle();
      var chart = tester.widget<MultiTrendChart>(find.byType(MultiTrendChart));
      final alSeries = chart.series.singleWhere(
        (series) => series.label == 'AL census',
      );
      expect(alSeries.points.first.value, 2);
      expect(alSeries.points.last.value, 2);

      final expandAl = find.byKey(const ValueKey('facility-expand-AL'));
      await tester.ensureVisible(expandAl);
      await tester.tap(expandAl);
      await tester.pumpAndSettle();
      expect(find.text('101'), findsOneWidget);
      expect(find.text('L1 + L2'), findsWidgets);
      expect(find.text('PRIV'), findsWidgets);
      expect(find.text('N/A'), findsNothing);

      await tester.ensureVisible(expandAl);
      await tester.tap(expandAl);
      await tester.pumpAndSettle();
      expect(find.text('101'), findsNothing);
      final ilSelection = find.byKey(const ValueKey('facility-toggle-IL'));
      await tester.ensureVisible(ilSelection);
      await tester.tap(ilSelection);
      await tester.pumpAndSettle();
      chart = tester.widget<MultiTrendChart>(find.byType(MultiTrendChart));
      expect(
        chart.series.map((series) => series.label),
        containsAll(['AL census', 'IL census']),
      );
      await tester.ensureVisible(alSelection);
      await tester.tap(alSelection);
      await tester.pumpAndSettle();
      chart = tester.widget<MultiTrendChart>(find.byType(MultiTrendChart));
      expect(
        chart.series.map((series) => series.label),
        isNot(contains('AL census')),
      );
      expect(chart.series.map((series) => series.label), contains('IL census'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('facility census failure leaves existing census available', (
    tester,
  ) async {
    await pumpApp(tester, failFacilities: true);
    await tester.tap(find.text('Census'));
    await tester.pumpAndSettle();
    expect(find.text('Census metrics'), findsOneWidget);
    expect(find.text('Could not load AL and IL census data.'), findsOneWidget);
    expect(find.byType(MultiTrendChart), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SNF, AL, and IL total census rows show daily PPD', (
    tester,
  ) async {
    await pumpApp(tester, jobHoursRepository: _FakePpdJobHoursRepository());
    await tester.tap(find.text('Census'));
    await tester.pumpAndSettle();
    expect(find.text('PPD 1.82'), findsOneWidget);
    expect(find.text('PPD 6.00'), findsOneWidget);
    expect(find.text('PPD 12.00'), findsOneWidget);

    final expandAl = find.byKey(const ValueKey('facility-expand-AL'));
    await tester.ensureVisible(expandAl);
    await tester.tap(expandAl);
    await tester.pumpAndSettle();
    expect(find.text('101'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('facility census controls fit a narrow screen', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final data = await _FakeCensusRepository().loadFacilities();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: FacilityCensusMatrix(
              range: DashboardDateRange(
                start: DateTime(2026, 10, 1),
                end: DateTime(2026, 10, 31),
              ),
              data: data,
              facility: data.facilities.first,
              jobHours: null,
              selected: false,
              onSelectionChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final expand = find.byKey(const ValueKey('facility-expand-AL'));
    await tester.ensureVisible(expand);
    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('census page fits a narrow screen', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Census'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpAndSettle();
    final expand = find.byKey(const ValueKey('facility-expand-AL'));
    await tester.ensureVisible(expand);
    await tester.tap(expand);
    await tester.pumpAndSettle();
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

class _FakeJobHoursRepository implements JobHoursRepository {
  @override
  Future<JobHoursData> load() async => JobHoursData(
    days: [
      JobHoursSnapshot(
        sourceFile: 'job_hours_yesterday_20261029_at_20261030000000.xml',
        startDate: DateTime(2026, 10, 29),
        exportedAt: DateTime(2026, 10, 30),
        payCodes: const ['RG1', 'OT1', 'RG2'],
        totalsByPayCode: const {'RG1': 12, 'OT1': 1.5, 'RG2': 6.5},
        totalHours: 20,
        entries: const [
          JobHoursEntry(
            jobCode: 'Nursing',
            hours: {'RG1': 8, 'OT1': 1.5},
            totalHours: 9.5,
          ),
          JobHoursEntry(
            jobCode: 'CNA',
            hours: {'RG1': 4, 'RG2': 4.5},
            totalHours: 8.5,
          ),
          JobHoursEntry(jobCode: 'Dietary', hours: {'RG2': 2}, totalHours: 2),
        ],
      ),
      JobHoursSnapshot(
        sourceFile: 'job_hours_yesterday_20261101_at_20261102000000.xml',
        startDate: DateTime(2026, 11, 1),
        exportedAt: DateTime(2026, 11, 2),
        payCodes: const ['RG1', 'RG2'],
        totalsByPayCode: const {'RG1': 4, 'RG2': 2.5},
        totalHours: 6.5,
        entries: const [
          JobHoursEntry(jobCode: 'Nursing', hours: {'RG1': 4}, totalHours: 4),
          JobHoursEntry(jobCode: 'CNA', hours: {'RG2': 2.5}, totalHours: 2.5),
        ],
      ),
    ],
    periods: [
      JobHoursSnapshot(
        sourceFile: 'job_hours_previous_from_20261004_to_20261017.xml',
        startDate: DateTime(2026, 10, 4),
        endDate: DateTime(2026, 10, 17),
        exportedAt: DateTime(2026, 10, 18),
        payCodes: const ['RG1'],
        totalsByPayCode: const {'RG1': 40},
        totalHours: 40,
        entries: const [
          JobHoursEntry(jobCode: 'Nursing', hours: {'RG1': 30}, totalHours: 30),
          JobHoursEntry(jobCode: 'CNA', hours: {'RG1': 10}, totalHours: 10),
        ],
      ),
      JobHoursSnapshot(
        sourceFile: 'job_hours_previous_from_20261018_to_20261031.xml',
        startDate: DateTime(2026, 10, 18),
        endDate: DateTime(2026, 10, 31),
        exportedAt: DateTime(2026, 11, 1),
        payCodes: const ['RG1', 'PTO'],
        totalsByPayCode: const {'RG1': 20, 'PTO': 3},
        totalHours: 23,
        entries: const [
          JobHoursEntry(
            jobCode: 'Nursing',
            hours: {'RG1': 20, 'PTO': 3},
            totalHours: 23,
          ),
        ],
      ),
    ],
  );
}

class _FakeCensusRepository implements CensusRepository {
  _FakeCensusRepository({this.failFacilities = false});

  final bool failFacilities;

  @override
  Future<FacilityCensusData> loadFacilities() async {
    if (failFacilities) throw StateError('Missing facility census');
    return FacilityCensusData(
      asOfDate: DateTime(2026, 11, 3),
      facilities: [
        FacilityCensus(
          type: 'AL',
          dailyCensus: {
            for (var day = 1; day <= 31; day++)
              '2026-10-${day.toString().padLeft(2, '0')}': 2,
            '2026-11-01': 2,
            '2026-11-02': 2,
            '2026-11-03': 2,
          },
          units: [
            FacilityCensusUnit(
              number: '101',
              stays: [
                FacilityCensusStay(
                  admissionDate: DateTime(2026, 10, 1),
                  dischargeDate: null,
                  levelOfCare: 'L1',
                  payerType: 'PRIV',
                ),
                FacilityCensusStay(
                  admissionDate: DateTime(2026, 10, 1),
                  dischargeDate: null,
                  levelOfCare: 'L2',
                  payerType: 'PRIV',
                ),
              ],
            ),
          ],
        ),
        FacilityCensus(
          type: 'IL',
          dailyCensus: {
            for (var day = 1; day <= 31; day++)
              '2026-10-${day.toString().padLeft(2, '0')}': 1,
            '2026-11-01': 1,
            '2026-11-02': 1,
            '2026-11-03': 1,
          },
          units: [
            FacilityCensusUnit(
              number: '201',
              stays: [
                FacilityCensusStay(
                  admissionDate: DateTime(2026, 10, 1),
                  dischargeDate: null,
                  levelOfCare: 'IL1',
                  payerType: 'PRIV',
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  @override
  Future<CensusData> load() async {
    final days = List.generate(31, (index) => index + 1);
    const novemberDays = [1, 2, 3];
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
        CensusMonth(
          year: 2026,
          month: 11,
          sourceFile: '20261103044048.json',
          extractedAt: DateTime(2026, 11, 3, 4, 40),
          payers: [
            CensusPayer(
              name: 'Private Pay',
              code: 'PVT',
              type: 'Paid',
              dailyByDay: {for (final day in novemberDays) day: 10},
            ),
            CensusPayer(
              name: 'Medicare A',
              code: 'MCA',
              type: 'Paid',
              dailyByDay: {for (final day in novemberDays) day: day},
            ),
          ],
          totalByDay: {for (final day in novemberDays) day: 10 + day},
        ),
      ],
    );
  }
}

class _FakePpdJobHoursRepository implements JobHoursRepository {
  @override
  Future<JobHoursData> load() async => JobHoursData(
    days: [
      JobHoursSnapshot(
        sourceFile: 'job_hours_yesterday_20261101_at_20261102000000.xml',
        startDate: DateTime(2026, 11, 1),
        exportedAt: DateTime(2026, 11, 2),
        payCodes: const ['RG1'],
        totalsByPayCode: const {'RG1': 40},
        totalHours: 40,
        entries: const [
          JobHoursEntry(
            jobCode: 'RN Floor Nurse',
            hours: {'RG1': 8},
            totalHours: 8,
          ),
          JobHoursEntry(
            jobCode: 'LPN Charge Nurse',
            hours: {'RG1': 4},
            totalHours: 4,
          ),
          JobHoursEntry(
            jobCode: 'CNA/Nursing Asst-SNF',
            hours: {'RG1': 8},
            totalHours: 8,
          ),
          JobHoursEntry(
            jobCode: 'CNA/Nursing Asst-AL',
            hours: {'RG1': 6},
            totalHours: 6,
          ),
          JobHoursEntry(
            jobCode: 'Medication Aide - Certified',
            hours: {'RG1': 2},
            totalHours: 2,
          ),
          JobHoursEntry(
            jobCode: 'LPN - Assisted Living',
            hours: {'RG1': 4},
            totalHours: 4,
          ),
        ],
      ),
    ],
    periods: const [],
  );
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
