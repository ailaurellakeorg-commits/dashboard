import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../models/dashboard_models.dart';
import '../../utils/date_formatters.dart';
import 'app_card.dart';
import 'detail_matrices.dart';
import 'distribution_pie.dart';
import 'trend_chart.dart';

class JobHoursTab extends StatelessWidget {
  const JobHoursTab({
    super.key,
    required this.source,
    required this.onRetry,
    required this.range,
    required this.viewMode,
    required this.selectedPeriodStarts,
    required this.selectedJobCodes,
    required this.onJobCodeSelectionChanged,
  });

  final Future<JobHoursData> source;
  final VoidCallback onRetry;
  final DashboardDateRange range;
  final JobHoursViewMode viewMode;
  final Set<DateTime> selectedPeriodStarts;
  final Set<String> selectedJobCodes;
  final void Function(String code, bool selected) onJobCodeSelectionChanged;

  @override
  Widget build(BuildContext context) => FutureBuilder<JobHoursData>(
    future: source,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const AppCard(
          child: SizedBox(
            height: 120,
            child: Center(child: CircularProgressIndicator()),
          ),
        );
      }
      final data = snapshot.data;
      if (snapshot.hasError || data == null) {
        return AppCard(
          child: Row(
            children: [
              const Expanded(child: Text('Could not load Job Hours data.')),
              IconButton(
                tooltip: 'Retry loading Job Hours',
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        );
      }

      final byPeriod = viewMode == JobHoursViewMode.period;
      final snapshots = byPeriod
          ? data.periods
                .where(
                  (period) => selectedPeriodStarts.contains(period.startDate),
                )
                .toList()
          : data.days.where((day) => range.contains(day.startDate)).toList();
      final jobCodes = data.jobCodes;
      final tableJobCodes = [...jobCodes]
        ..sort((a, b) {
          double totalFor(String code) => snapshots.fold<double>(
            0,
            (sum, snapshot) => sum + snapshot.hoursForJobCode(code),
          );
          final byHours = totalFor(b).compareTo(totalFor(a));
          return byHours != 0
              ? byHours
              : a.toLowerCase().compareTo(b.toLowerCase());
        });
      final snapshotsByDay = {for (final day in snapshots) day.startDate: day};
      final columns = byPeriod
          ? [
              for (final period in snapshots.reversed)
                JobHoursMatrixColumn(
                  title: _periodLabel(period),
                  snapshot: period,
                ),
            ]
          : [
              for (final date in range.dates.reversed)
                JobHoursMatrixColumn(
                  title: formatShortDate(date),
                  snapshot: snapshotsByDay[date],
                ),
            ];

      return Column(
        children: [
          _JobHoursMetricsPanel(
            range: range,
            snapshots: snapshots,
            byPeriod: byPeriod,
          ),
          const SizedBox(height: 20),
          _JobHoursChartPanel(
            range: range,
            snapshots: snapshots,
            byPeriod: byPeriod,
            jobCodes: jobCodes,
            selectedJobCodes: selectedJobCodes,
            onToggleAll: () {
              final selectAll = selectedJobCodes.length != jobCodes.length;
              for (final code in jobCodes) {
                onJobCodeSelectionChanged(code, selectAll);
              }
            },
          ),
          const SizedBox(height: 20),
          DistributionPieCard(
            title: 'Hours by Job Code',
            emptyMessage: byPeriod
                ? 'Select at least one pay period.'
                : 'No Job Hours data in the selected range.',
            formatValue: (value) => '${value.toStringAsFixed(1)} h',
            slices: [
              for (final (index, code) in jobCodes.indexed)
                PieSlice(
                  label: code,
                  color: _jobCodeColor(index),
                  value: snapshots.fold<double>(
                    0,
                    (sum, item) => sum + item.hoursForJobCode(code),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          if (!byPeriod || snapshots.isNotEmpty)
            JobHoursMatrix(
              matrixId: byPeriod
                  ? 'job-hours-period-${snapshots.map((item) => item.startDate.toIso8601String()).join(',')}'
                  : 'job-hours-day-${range.start.toIso8601String()}-${range.end.toIso8601String()}',
              description:
                  'hours per ${byPeriod ? 'pay period' : 'day'} by Job Code',
              columns: columns,
              jobCodes: tableJobCodes,
              selectedJobCodes: selectedJobCodes,
              onJobCodeSelectionChanged: onJobCodeSelectionChanged,
              selectable: !byPeriod,
              dataColumnWidth: byPeriod ? 170 : 120,
            ),
        ],
      );
    },
  );
}

class _JobHoursMetricsPanel extends StatelessWidget {
  const _JobHoursMetricsPanel({
    required this.range,
    required this.snapshots,
    required this.byPeriod,
  });

  final DashboardDateRange range;
  final List<JobHoursSnapshot> snapshots;
  final bool byPeriod;

  @override
  Widget build(BuildContext context) {
    final totalHours = snapshots.fold<double>(
      0,
      (sum, snapshot) => sum + snapshot.totalHours,
    );
    final description = byPeriod
        ? snapshots.isEmpty
              ? 'No pay period is selected.'
              : 'Selected pay periods: ${snapshots.map(_periodLabel).join(', ')}'
        : '${snapshots.length} of ${range.dayCount} days in the range have Job Hours data.';

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Job Hours metrics',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(description),
          const SizedBox(height: 14),
          Wrap(
            spacing: 28,
            runSpacing: 12,
            children: [
              _JobHoursMetric(
                label: 'Total hours',
                value: totalHours.toStringAsFixed(1),
              ),
              _JobHoursMetric(
                label: byPeriod ? 'Pay periods' : 'Days with data',
                value: snapshots.length.toString(),
              ),
              _JobHoursMetric(
                label: 'Job codes',
                value: snapshots
                    .expand((snapshot) => snapshot.entries)
                    .map((entry) => entry.jobCode)
                    .toSet()
                    .length
                    .toString(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _JobHoursMetric extends StatelessWidget {
  const _JobHoursMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 150,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 4),
        Text(
          value,
          key: ValueKey('job-hours-metric-value-$label'),
          style: const TextStyle(fontSize: 24, color: AppTheme.ink),
        ),
      ],
    ),
  );
}

class _JobHoursChartPanel extends StatelessWidget {
  const _JobHoursChartPanel({
    required this.range,
    required this.snapshots,
    required this.byPeriod,
    required this.jobCodes,
    required this.selectedJobCodes,
    required this.onToggleAll,
  });

  final DashboardDateRange range;
  final List<JobHoursSnapshot> snapshots;
  final bool byPeriod;
  final List<String> jobCodes;
  final Set<String> selectedJobCodes;
  final VoidCallback onToggleAll;

  @override
  Widget build(BuildContext context) {
    final selected = jobCodes.where(selectedJobCodes.contains).toList();
    final allSelected =
        jobCodes.isNotEmpty && selectedJobCodes.length == jobCodes.length;
    final allValue = allSelected
        ? true
        : selectedJobCodes.isEmpty
        ? false
        : null;
    final dayByDate = {
      for (final snapshot in snapshots) snapshot.startDate: snapshot,
    };
    final chartSnapshots = byPeriod
        ? [
            for (final snapshot in snapshots)
              (label: _periodLabel(snapshot), snapshot: snapshot),
          ]
        : [
            for (final date in range.dates)
              (label: '${date.month}/${date.day}', snapshot: dayByDate[date]),
          ];
    List<TrendPoint> points(double Function(JobHoursSnapshot) value) => [
      for (final item in chartSnapshots)
        TrendPoint(
          item.label,
          item.snapshot == null ? null : value(item.snapshot!),
        ),
    ];
    final hasData = snapshots.isNotEmpty;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            byPeriod ? 'Hours by pay period' : 'Daily Job Hours',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 18,
            runSpacing: 8,
            children: [
              const _JobHoursLegendItem(label: 'Total', color: AppTheme.orange),
              for (final code in selected)
                _JobHoursLegendItem(
                  label: code,
                  color: _jobCodeColor(jobCodes.indexOf(code)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 240,
            width: double.infinity,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppTheme.canvas,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppTheme.line),
              ),
              child: !hasData
                  ? Center(
                      child: Text(
                        byPeriod
                            ? 'Select at least one pay period.'
                            : 'No Job Hours data in the selected range.',
                        style: const TextStyle(color: AppTheme.muted),
                      ),
                    )
                  : MultiTrendChart(
                      series: [
                        TrendSeries(
                          label: 'Total',
                          points: points((snapshot) => snapshot.totalHours),
                          color: AppTheme.orange,
                        ),
                        for (final code in selected)
                          TrendSeries(
                            label: code,
                            points: points(
                              (snapshot) => snapshot.hoursForJobCode(code),
                            ),
                            color: _jobCodeColor(jobCodes.indexOf(code)),
                          ),
                      ],
                      axisFormat: TrendAxisFormat.number,
                    ),
            ),
          ),
          Row(
            children: [
              Checkbox(
                key: const ValueKey('toggle-all-job-codes'),
                visualDensity: VisualDensity.compact,
                tristate: true,
                value: allValue,
                onChanged: jobCodes.isEmpty ? null : (_) => onToggleAll(),
              ),
              const Text('Show all job codes'),
            ],
          ),
        ],
      ),
    );
  }
}

class _JobHoursLegendItem extends StatelessWidget {
  const _JobHoursLegendItem({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 3,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      const SizedBox(width: 6),
      Text(label, style: Theme.of(context).textTheme.labelMedium),
    ],
  );
}

Color _jobCodeColor(int index) =>
    HSLColor.fromAHSL(1, (index * 137.508) % 360, .62, .42).toColor();

String _periodLabel(JobHoursSnapshot snapshot) =>
    '${formatShortDate(snapshot.startDate)} – ${formatShortDate(snapshot.endDate)}';
