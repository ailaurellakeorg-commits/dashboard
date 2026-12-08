import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../config/app_theme.dart';
import '../../models/dashboard_models.dart';
import '../../repositories/census_repository.dart';
import '../../repositories/job_hours_repository.dart';
import '../../repositories/labor_directory_repository.dart';
import '../../repositories/time_tracking_repository.dart';
import '../../utils/date_formatters.dart';
import '../widgets/app_card.dart';
import '../widgets/dashboard_date_range_picker.dart';
import '../widgets/detail_matrices.dart';
import '../widgets/distribution_pie.dart';
import '../widgets/job_hours_tab.dart';
import '../widgets/trend_chart.dart';
import 'dashboard/bloc/dashboard_bloc.dart';
import 'dashboard/bloc/dashboard_event.dart';
import 'dashboard/bloc/dashboard_state.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  // Overview and Expense remain hidden until their data sources are connected.
  var _section = 1;
  var _laborViewMode = LaborViewMode.day;
  var _jobHoursViewMode = JobHoursViewMode.day;
  late Future<_LaborSource> _laborSource;
  late Future<JobHoursData> _jobHours;
  late Future<CensusData> _census;
  final Set<String> _selectedPayerCodes = {};
  List<TimeTrackingSnapshot> _periods = const [];
  final Set<DateTime> _selectedPeriodStarts = {};
  var _periodSelectionInitialized = false;
  final Set<String> _selectedDepartmentCodes = {};
  List<JobHoursSnapshot> _jobHoursPeriods = const [];
  final Set<DateTime> _selectedJobHoursPeriodStarts = {};
  final Set<String> _selectedJobCodes = {};
  var _jobHoursPeriodSelectionInitialized = false;

  @override
  void initState() {
    super.initState();
    _laborSource = _loadLaborSource();
    _jobHours = _loadJobHours();
    _census = context.read<CensusRepository>().load();
  }

  Future<JobHoursData> _loadJobHours() async {
    final data = await context.read<JobHoursRepository>().load();
    if (mounted) {
      setState(() {
        _jobHoursPeriods = data.periods;
        if (!_jobHoursPeriodSelectionInitialized && data.periods.isNotEmpty) {
          _selectedJobHoursPeriodStarts.add(data.periods.last.startDate);
          _jobHoursPeriodSelectionInitialized = true;
        }
      });
    }
    return data;
  }

  Future<_LaborSource> _loadLaborSource() async {
    final directory = context.read<LaborDirectoryRepository>();
    final timeTracking = context.read<TimeTrackingRepository>();
    final (departments, data) = await (
      directory.loadDepartments(),
      timeTracking.load(),
    ).wait;
    if (mounted) {
      setState(() {
        _periods = data.periods;
        // Start with the newest pay period selected.
        if (!_periodSelectionInitialized && data.periods.isNotEmpty) {
          _selectedPeriodStarts.add(data.periods.last.reportDate);
          _periodSelectionInitialized = true;
        }
      });
    }
    return _LaborSource(departments, data);
  }

  Future<void> _selectRange(
    BuildContext context,
    DashboardDateRange selectedRange, {
    required bool forCensus,
    bool forJobHours = false,
  }) async {
    final bloc = context.read<DashboardBloc>();
    final periods = forCensus
        ? <DashboardDateRange>[]
        : forJobHours
        ? [for (final period in _jobHoursPeriods) period.range]
        : await _laborSource.then(
            (source) => [
              for (final period in source.timeTracking.periods) period.range,
            ],
            onError: (_) => <DashboardDateRange>[],
          );
    if (!context.mounted) return;
    final range = await showDashboardDateRangePicker(
      context: context,
      selectedRange: selectedRange,
      availableRange: bloc.availableRange,
      periods: periods,
    );
    if (range != null && context.mounted) {
      if (forCensus) {
        bloc.add(DashboardCensusRangeChanged(range));
      } else {
        bloc.add(DashboardDateRangeChanged(range));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: BlocBuilder<DashboardBloc, DashboardState>(
      builder: (context, state) => LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 900;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!compact)
                _Sidebar(
                  selected: _section,
                  onSelect: (value) => setState(() => _section = value),
                ),
              Expanded(
                child: _DashboardContent(
                  section: _section,
                  range: state.range,
                  censusRange: state.censusRange,
                  laborSource: _laborSource,
                  jobHours: _jobHours,
                  periods: _periods,
                  selectedPeriodStarts: _selectedPeriodStarts,
                  onPeriodToggled: (start, selected) => setState(() {
                    if (selected) {
                      _selectedPeriodStarts.add(start);
                    } else {
                      _selectedPeriodStarts.remove(start);
                    }
                  }),
                  jobHoursPeriods: _jobHoursPeriods,
                  selectedJobHoursPeriodStarts: _selectedJobHoursPeriodStarts,
                  onJobHoursPeriodToggled: (start, selected) => setState(() {
                    if (selected) {
                      _selectedJobHoursPeriodStarts.add(start);
                    } else {
                      _selectedJobHoursPeriodStarts.remove(start);
                    }
                  }),
                  jobHoursViewMode: _jobHoursViewMode,
                  onJobHoursViewModeChanged: (mode) =>
                      setState(() => _jobHoursViewMode = mode),
                  selectedJobCodes: _selectedJobCodes,
                  onJobCodeSelectionChanged: (code, selected) => setState(() {
                    if (selected) {
                      _selectedJobCodes.add(code);
                    } else {
                      _selectedJobCodes.remove(code);
                    }
                  }),
                  onSelectRange: () => _section == 1
                      ? _selectRange(
                          context,
                          state.censusRange,
                          forCensus: true,
                        )
                      : _selectRange(
                          context,
                          state.range,
                          forCensus: false,
                          forJobHours: _section == 3,
                        ),
                  onRefresh: () => setState(() {
                    _laborSource = _loadLaborSource();
                    _jobHours = _loadJobHours();
                    _census = context.read<CensusRepository>().load();
                  }),
                  census: _census,
                  selectedPayerCodes: _selectedPayerCodes,
                  onPayerSelectionChanged: (payerCode, selected) =>
                      setState(() {
                        if (selected) {
                          _selectedPayerCodes.add(payerCode);
                        } else {
                          _selectedPayerCodes.remove(payerCode);
                        }
                      }),
                  laborViewMode: _laborViewMode,
                  onLaborViewModeChanged: (mode) =>
                      setState(() => _laborViewMode = mode),
                  selectedDepartmentCodes: _selectedDepartmentCodes,
                  onDepartmentSelectionChanged: (departmentCode, selected) =>
                      setState(() {
                        if (selected) {
                          _selectedDepartmentCodes.add(departmentCode);
                        } else {
                          _selectedDepartmentCodes.remove(departmentCode);
                        }
                      }),
                ),
              ),
            ],
          );
        },
      ),
    ),
    bottomNavigationBar: LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 900
          ? NavigationBar(
              // Section 0 (Overview) is hidden, so indexes are offset by one.
              selectedIndex: _section - 1,
              onDestinationSelected: (value) =>
                  setState(() => _section = value + 1),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.groups_outlined),
                  label: 'Census',
                ),
                NavigationDestination(
                  icon: Icon(Icons.schedule_outlined),
                  label: 'Labor',
                ),
                NavigationDestination(
                  icon: Icon(Icons.work_outline),
                  label: 'Job Hours',
                ),
              ],
            )
          : const SizedBox.shrink(),
    ),
  );
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.selected, required this.onSelect});

  final int selected;
  final ValueChanged<int> onSelect;

  static const _items = [
    (Icons.grid_view_rounded, 'Overview'),
    (Icons.groups_outlined, 'Census'),
    (Icons.schedule_outlined, 'Labor'),
    (Icons.work_outline, 'Job Hours'),
  ];

  @override
  Widget build(BuildContext context) => Container(
    width: 244,
    color: AppTheme.navy,
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(12, 0, 12, 36),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'LAUREL LAKE',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.3,
                ),
              ),
              SizedBox(height: 5),
              Text(
                'Executive Dashboard',
                style: TextStyle(color: Color(0xFFB9D3CE), fontSize: 12),
              ),
            ],
          ),
        ),
        // Overview (index 0) is hidden until it has a data source.
        ..._items.indexed.skip(1).map((entry) {
          final (index, item) = entry;
          final active = selected == index;
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: active ? const Color(0xFF24525A) : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                onTap: () => onSelect(index),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 13,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        item.$1,
                        color: active ? Colors.white : const Color(0xFFA8C0BC),
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        item.$2,
                        style: TextStyle(
                          color: active
                              ? Colors.white
                              : const Color(0xFFA8C0BC),
                          fontWeight: active
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
        const Spacer(),
        const Divider(color: Color(0xFF315860)),
        const Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'Facility data only\nRefreshed on demand',
            style: TextStyle(
              color: Color(0xFFA8C0BC),
              fontSize: 11,
              height: 1.5,
            ),
          ),
        ),
      ],
    ),
  );
}

class _DashboardContent extends StatelessWidget {
  const _DashboardContent({
    required this.section,
    required this.range,
    required this.censusRange,
    required this.laborSource,
    required this.jobHours,
    required this.census,
    required this.selectedPayerCodes,
    required this.onPayerSelectionChanged,
    required this.periods,
    required this.selectedPeriodStarts,
    required this.onPeriodToggled,
    required this.jobHoursPeriods,
    required this.selectedJobHoursPeriodStarts,
    required this.onJobHoursPeriodToggled,
    required this.jobHoursViewMode,
    required this.onJobHoursViewModeChanged,
    required this.selectedJobCodes,
    required this.onJobCodeSelectionChanged,
    required this.onSelectRange,
    required this.onRefresh,
    required this.laborViewMode,
    required this.onLaborViewModeChanged,
    required this.selectedDepartmentCodes,
    required this.onDepartmentSelectionChanged,
  });

  final int section;
  final DashboardDateRange range;
  final DashboardDateRange censusRange;
  final Future<_LaborSource> laborSource;
  final Future<JobHoursData> jobHours;
  final Future<CensusData> census;
  final Set<String> selectedPayerCodes;
  final void Function(String payerCode, bool selected) onPayerSelectionChanged;
  final List<TimeTrackingSnapshot> periods;
  final Set<DateTime> selectedPeriodStarts;
  final void Function(DateTime start, bool selected) onPeriodToggled;
  final List<JobHoursSnapshot> jobHoursPeriods;
  final Set<DateTime> selectedJobHoursPeriodStarts;
  final void Function(DateTime start, bool selected) onJobHoursPeriodToggled;
  final JobHoursViewMode jobHoursViewMode;
  final ValueChanged<JobHoursViewMode> onJobHoursViewModeChanged;
  final Set<String> selectedJobCodes;
  final void Function(String code, bool selected) onJobCodeSelectionChanged;
  final VoidCallback onSelectRange;
  final VoidCallback onRefresh;
  final LaborViewMode laborViewMode;
  final ValueChanged<LaborViewMode> onLaborViewModeChanged;
  final Set<String> selectedDepartmentCodes;
  final void Function(String departmentCode, bool selected)
  onDepartmentSelectionChanged;

  static const _titles = [
    (
      'Executive overview',
      'A board-level view of census, labor, and expense performance.',
    ),
    ('Census', 'Occupancy and resident census, shown day by day.'),
    ('Labor', 'Hours worked per day from exported time cards.'),
    ('Job Hours', 'Hours by job code, by day or pay period.'),
  ];

  @override
  Widget build(BuildContext context) {
    final title = _titles[section];
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Header(
                  title: title.$1,
                  subtitle: title.$2,
                  range: section == 1 ? censusRange : range,
                  onSelectRange: onSelectRange,
                  onRefresh: onRefresh,
                  rangeControl:
                      section == 2 && laborViewMode == LaborViewMode.period
                      ? _PeriodSelector(
                          periods: periods,
                          selectedStarts: selectedPeriodStarts,
                          onToggled: onPeriodToggled,
                        )
                      : section == 3 &&
                            jobHoursViewMode == JobHoursViewMode.period
                      ? _JobHoursPeriodSelector(
                          periods: jobHoursPeriods,
                          selectedStarts: selectedJobHoursPeriodStarts,
                          onToggled: onJobHoursPeriodToggled,
                        )
                      : null,
                  sectionControl: section == 2
                      ? SegmentedButton<LaborViewMode>(
                          segments: const [
                            ButtonSegment(
                              value: LaborViewMode.day,
                              label: Text('Per day'),
                            ),
                            ButtonSegment(
                              value: LaborViewMode.period,
                              label: Text('Per period'),
                            ),
                          ],
                          selected: {laborViewMode},
                          showSelectedIcon: false,
                          onSelectionChanged: (selection) =>
                              onLaborViewModeChanged(selection.single),
                        )
                      : section == 3
                      ? SegmentedButton<JobHoursViewMode>(
                          segments: const [
                            ButtonSegment(
                              value: JobHoursViewMode.day,
                              label: Text('Per day'),
                            ),
                            ButtonSegment(
                              value: JobHoursViewMode.period,
                              label: Text('Per period'),
                            ),
                          ],
                          selected: {jobHoursViewMode},
                          showSelectedIcon: false,
                          onSelectionChanged: (selection) =>
                              onJobHoursViewModeChanged(selection.single),
                        )
                      : null,
                ),
                const SizedBox(height: 28),
                if (section == 2)
                  _LaborTab(
                    source: laborSource,
                    onRetry: onRefresh,
                    range: range,
                    viewMode: laborViewMode,
                    selectedPeriodStarts: selectedPeriodStarts,
                    selectedDepartmentCodes: selectedDepartmentCodes,
                    onDepartmentSelectionChanged: onDepartmentSelectionChanged,
                  )
                else if (section == 1)
                  _CensusTab(
                    source: census,
                    jobHours: jobHours,
                    onRetry: onRefresh,
                    range: censusRange,
                    selectedPayerCodes: selectedPayerCodes,
                    onPayerSelectionChanged: onPayerSelectionChanged,
                  )
                else if (section == 3)
                  JobHoursTab(
                    source: jobHours,
                    onRetry: onRefresh,
                    range: range,
                    viewMode: jobHoursViewMode,
                    selectedPeriodStarts: selectedJobHoursPeriodStarts,
                    selectedJobCodes: selectedJobCodes,
                    onJobCodeSelectionChanged: onJobCodeSelectionChanged,
                  )
                else
                  const _NoDataCard(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.subtitle,
    required this.range,
    required this.onSelectRange,
    required this.onRefresh,
    this.rangeControl,
    this.sectionControl,
  });

  final String title;
  final String subtitle;
  final DashboardDateRange range;
  final VoidCallback onSelectRange;
  final VoidCallback onRefresh;

  /// Replaces the date range button when set.
  final Widget? rangeControl;
  final Widget? sectionControl;

  @override
  Widget build(BuildContext context) {
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 6),
        Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
      ],
    );
    final refreshButton = IconButton(
      tooltip: 'Refresh dashboard',
      onPressed: onRefresh,
      icon: const Icon(Icons.refresh),
    );
    final dateRangeButton = OutlinedButton.icon(
      onPressed: onSelectRange,
      icon: const Icon(Icons.calendar_month_outlined, size: 19),
      label: Text(formatDateRange(range.start, range.end)),
      style: OutlinedButton.styleFrom(
        foregroundColor: AppTheme.ink,
        backgroundColor: Colors.white,
        side: const BorderSide(color: AppTheme.line),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 900) {
          return Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 16,
            spacing: 20,
            children: [
              heading,
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  refreshButton,
                  rangeControl ?? dateRangeButton,
                  ?sectionControl,
                ],
              ),
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: heading),
            refreshButton,
            const SizedBox(width: 8),
            if (rangeControl case final control?)
              Flexible(
                child: Align(alignment: Alignment.centerRight, child: control),
              )
            else
              dateRangeButton,
            if (sectionControl != null) ...[
              const SizedBox(width: 12),
              const Expanded(child: SizedBox.shrink()),
              sectionControl!,
            ],
          ],
        );
      },
    );
  }
}

class _PeriodSelector extends StatelessWidget {
  const _PeriodSelector({
    required this.periods,
    required this.selectedStarts,
    required this.onToggled,
  });

  final List<TimeTrackingSnapshot> periods;
  final Set<DateTime> selectedStarts;
  final void Function(DateTime start, bool selected) onToggled;

  @override
  Widget build(BuildContext context) => periods.isEmpty
      ? const Text('No pay periods exported')
      : Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final period in periods)
              FilterChip(
                label: Text(_periodLabel(period)),
                selected: selectedStarts.contains(period.reportDate),
                onSelected: (selected) =>
                    onToggled(period.reportDate, selected),
              ),
          ],
        );
}

String _periodLabel(TimeTrackingSnapshot period) =>
    '${formatShortDate(period.reportDate)} – ${formatShortDate(period.endDate)}';

class _JobHoursPeriodSelector extends StatelessWidget {
  const _JobHoursPeriodSelector({
    required this.periods,
    required this.selectedStarts,
    required this.onToggled,
  });

  final List<JobHoursSnapshot> periods;
  final Set<DateTime> selectedStarts;
  final void Function(DateTime start, bool selected) onToggled;

  @override
  Widget build(BuildContext context) => periods.isEmpty
      ? const Text('No Job Hours periods exported')
      : Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final period in periods)
              FilterChip(
                label: Text(_jobHoursPeriodLabel(period)),
                selected: selectedStarts.contains(period.startDate),
                onSelected: (selected) => onToggled(period.startDate, selected),
              ),
          ],
        );
}

String _jobHoursPeriodLabel(JobHoursSnapshot period) =>
    '${formatShortDate(period.startDate)} – ${formatShortDate(period.endDate)}';

class _CensusTab extends StatefulWidget {
  const _CensusTab({
    required this.source,
    required this.jobHours,
    required this.onRetry,
    required this.range,
    required this.selectedPayerCodes,
    required this.onPayerSelectionChanged,
  });

  final Future<CensusData> source;
  final Future<JobHoursData> jobHours;
  final VoidCallback onRetry;
  final DashboardDateRange range;
  final Set<String> selectedPayerCodes;
  final void Function(String payerCode, bool selected) onPayerSelectionChanged;

  @override
  State<_CensusTab> createState() => _CensusTabState();
}

class _CensusTabState extends State<_CensusTab> {
  late Future<FacilityCensusData> _facilities;
  final Set<String> _selectedFacilities = {};

  @override
  void initState() {
    super.initState();
    _facilities = context.read<CensusRepository>().loadFacilities();
  }

  @override
  void didUpdateWidget(covariant _CensusTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      _facilities = context.read<CensusRepository>().loadFacilities();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<FacilityCensusData>(
    future: _facilities,
    builder: (context, facilitySnapshot) => FutureBuilder<JobHoursData>(
      future: widget.jobHours,
      builder: (context, jobHoursSnapshot) => FutureBuilder<CensusData>(
        future: widget.source,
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
                  const Expanded(child: Text('Could not load census data.')),
                  IconButton(
                    tooltip: 'Retry loading census data',
                    onPressed: widget.onRetry,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
            );
          }
          final facilityData = facilitySnapshot.data;
          final jobHoursData = jobHoursSnapshot.data;
          return Column(
            children: [
              _CensusMetricsPanel(range: widget.range, data: data),
              const SizedBox(height: 20),
              _CensusChartPanel(
                range: widget.range,
                data: data,
                facilityData: facilityData,
                selectedFacilities: _selectedFacilities,
                selectedPayerCodes: widget.selectedPayerCodes,
                onToggleAll: () {
                  final selectAll =
                      widget.selectedPayerCodes.length != data.payers.length;
                  for (final payer in data.payers) {
                    widget.onPayerSelectionChanged(payer.code, selectAll);
                  }
                },
              ),
              const SizedBox(height: 20),
              DistributionPieCard(
                title: 'Payer distribution',
                emptyMessage: 'No census data in the selected range.',
                formatValue: (value) => '${value.round()} days',
                slices: [
                  for (final (index, payer) in data.payers.indexed)
                    PieSlice(
                      label: payer.name,
                      color: _departmentColor(index),
                      value: widget.range.dates
                          .where(data.hasData)
                          .fold<double>(
                            0,
                            (sum, date) =>
                                sum + (data.payerOn(payer.code, date) ?? 0),
                          ),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              CensusPayerMatrix(
                range: widget.range,
                data: data,
                jobHours: jobHoursData,
                selectedPayerCodes: widget.selectedPayerCodes,
                onPayerSelectionChanged: widget.onPayerSelectionChanged,
              ),
              if (facilitySnapshot.connectionState ==
                  ConnectionState.waiting) ...[
                const SizedBox(height: 20),
                const Center(child: CircularProgressIndicator()),
              ] else if (facilitySnapshot.hasError || facilityData == null) ...[
                const SizedBox(height: 20),
                AppCard(
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text('Could not load AL and IL census data.'),
                      ),
                      IconButton(
                        tooltip: 'Retry loading facility census',
                        onPressed: () => setState(() {
                          _facilities = context
                              .read<CensusRepository>()
                              .loadFacilities();
                        }),
                        icon: const Icon(Icons.refresh),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                for (final facility in facilityData.facilities) ...[
                  const SizedBox(height: 20),
                  FacilityCensusMatrix(
                    key: ValueKey('facility-matrix-${facility.type}'),
                    range: widget.range,
                    data: facilityData,
                    facility: facility,
                    jobHours: jobHoursData,
                    selected: _selectedFacilities.contains(facility.type),
                    onSelectionChanged: (selected) => setState(() {
                      if (selected) {
                        _selectedFacilities.add(facility.type);
                      } else {
                        _selectedFacilities.remove(facility.type);
                      }
                    }),
                  ),
                ],
              ],
            ],
          );
        },
      ),
    ),
  );
}

class _CensusMetricsPanel extends StatelessWidget {
  const _CensusMetricsPanel({required this.range, required this.data});

  final DashboardDateRange range;
  final CensusData data;

  @override
  Widget build(BuildContext context) {
    final reported = range.dates.where(data.hasData).toList();
    final totals = [for (final date in reported) data.totalOn(date)!];
    final exports = data.months
        .where((month) => reported.any(month.covers))
        .map((month) => month.extractedAt);
    final latestExport = exports.isEmpty
        ? null
        : exports.reduce((a, b) => a.isAfter(b) ? a : b);
    String stat(num? value, {int decimals = 0}) =>
        value == null ? '\u2014' : value.toStringAsFixed(decimals);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Census metrics', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            '${reported.length} of ${range.dayCount} days in the range have census data'
            '${latestExport == null ? '' : ' \u00b7 latest export ${formatShortDate(latestExport)}, ${latestExport.year}'}',
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 28,
            runSpacing: 12,
            children: [
              _Metric(
                label: 'Average census',
                value: stat(
                  totals.isEmpty
                      ? null
                      : totals.reduce((a, b) => a + b) / totals.length,
                  decimals: 1,
                ),
              ),
              _Metric(
                label: 'Peak census',
                value: stat(
                  totals.isEmpty
                      ? null
                      : totals.reduce((a, b) => a > b ? a : b),
                ),
              ),
              _Metric(
                label: 'Lowest census',
                value: stat(
                  totals.isEmpty
                      ? null
                      : totals.reduce((a, b) => a < b ? a : b),
                ),
              ),
              _Metric(
                label: 'Latest census',
                value: stat(totals.isEmpty ? null : totals.last),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CensusChartPanel extends StatelessWidget {
  const _CensusChartPanel({
    required this.range,
    required this.data,
    required this.facilityData,
    required this.selectedFacilities,
    required this.selectedPayerCodes,
    required this.onToggleAll,
  });

  final DashboardDateRange range;
  final CensusData data;
  final FacilityCensusData? facilityData;
  final Set<String> selectedFacilities;
  final Set<String> selectedPayerCodes;
  final VoidCallback onToggleAll;

  @override
  Widget build(BuildContext context) {
    final payers = data.payers;
    final selected = payers
        .where((payer) => selectedPayerCodes.contains(payer.code))
        .toList();
    final facilities = facilityData?.facilities ?? const <FacilityCensus>[];
    final selectedFacilityData = facilities
        .where((facility) => selectedFacilities.contains(facility.type))
        .toList();
    final allValue =
        selectedPayerCodes.length == payers.length && payers.isNotEmpty
        ? true
        : selectedPayerCodes.isEmpty
        ? false
        : null;
    final hasFacilityData = selectedFacilityData.any(
      (facility) =>
          range.dates.any((date) => facilityData!.hasData(facility, date)),
    );
    final hasData = range.dates.any(data.hasData) || hasFacilityData;
    List<TrendPoint> points(int? Function(DateTime) value) => [
      for (final date in range.dates)
        TrendPoint('${date.month}/${date.day}', value(date)?.toDouble()),
    ];

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Daily census', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Wrap(
            spacing: 18,
            runSpacing: 8,
            children: [
              const _LaborLegendItem(label: 'Total', color: AppTheme.teal),
              for (final payer in selected)
                _LaborLegendItem(
                  label: payer.name,
                  color: _departmentColor(payers.indexOf(payer)),
                ),
              for (final facility in selectedFacilityData)
                _LaborLegendItem(
                  label: '${facility.type} census',
                  color: _facilityColor(facility.type),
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
                  ? const Center(
                      child: Text(
                        'No census data in the selected range.',
                        style: TextStyle(color: AppTheme.muted),
                      ),
                    )
                  : MultiTrendChart(
                      series: [
                        TrendSeries(
                          label: 'Total',
                          points: points(data.totalOn),
                          color: AppTheme.teal,
                        ),
                        for (final payer in selected)
                          TrendSeries(
                            label: payer.name,
                            points: points(
                              (date) => data.payerOn(payer.code, date),
                            ),
                            color: _departmentColor(payers.indexOf(payer)),
                          ),
                        for (final facility in selectedFacilityData)
                          TrendSeries(
                            label: '${facility.type} census',
                            points: points(
                              (date) => facilityData!.hasData(facility, date)
                                  ? facility.censusOn(date)
                                  : null,
                            ),
                            color: _facilityColor(facility.type),
                          ),
                      ],
                      axisFormat: TrendAxisFormat.number,
                      startAtZero: true,
                    ),
            ),
          ),
          Row(
            children: [
              Checkbox(
                key: const ValueKey('toggle-all-payers'),
                visualDensity: VisualDensity.compact,
                tristate: true,
                value: allValue,
                onChanged: payers.isEmpty ? null : (_) => onToggleAll(),
              ),
              const Text('Show all payers'),
            ],
          ),
        ],
      ),
    );
  }
}

Color _facilityColor(String type) =>
    type == 'AL' ? AppTheme.orange : const Color(0xFF4269A4);

class _NoDataCard extends StatelessWidget {
  const _NoDataCard();

  @override
  Widget build(BuildContext context) => const AppCard(
    child: SizedBox(
      height: 160,
      child: Center(
        child: Text(
          'No data source is connected for this section yet.',
          style: TextStyle(color: AppTheme.muted),
        ),
      ),
    ),
  );
}

class _LaborSource {
  const _LaborSource(this.departments, this.timeTracking);

  final List<LaborDepartment> departments;
  final TimeTrackingData timeTracking;
}

class _LaborTab extends StatelessWidget {
  const _LaborTab({
    required this.source,
    required this.onRetry,
    required this.range,
    required this.viewMode,
    required this.selectedPeriodStarts,
    required this.selectedDepartmentCodes,
    required this.onDepartmentSelectionChanged,
  });

  final Future<_LaborSource> source;
  final VoidCallback onRetry;
  final DashboardDateRange range;
  final LaborViewMode viewMode;
  final Set<DateTime> selectedPeriodStarts;
  final Set<String> selectedDepartmentCodes;
  final void Function(String departmentCode, bool selected)
  onDepartmentSelectionChanged;

  @override
  Widget build(BuildContext context) => FutureBuilder<_LaborSource>(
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
      final loaded = snapshot.data;
      if (snapshot.hasError || loaded == null) {
        return AppCard(
          child: Row(
            children: [
              const Expanded(
                child: Text('Could not load employees and time entries.'),
              ),
              IconButton(
                tooltip: 'Retry loading labor data',
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        );
      }

      final byPeriod = viewMode == LaborViewMode.period;
      final departments = loaded.departments;
      // Pay periods are shown whole, even when only part of one is in range.
      final snapshots = byPeriod
          ? loaded.timeTracking.periods
                .where(
                  (period) => selectedPeriodStarts.contains(period.reportDate),
                )
                .toList()
          : loaded.timeTracking.days
                .where((day) => range.contains(day.reportDate))
                .toList();
      final dayByDate = {for (final day in snapshots) day.reportDate: day};
      final columns = byPeriod
          ? [
              for (final period in snapshots.reversed)
                LaborMatrixColumn(
                  title: _periodLabel(period),
                  snapshot: period,
                ),
            ]
          : [
              for (final date in range.dates.reversed)
                LaborMatrixColumn(
                  title: formatShortDate(date),
                  snapshot: dayByDate[date],
                ),
            ];
      return Column(
        children: [
          _LaborMetricsPanel(
            range: range,
            snapshots: snapshots,
            byPeriod: byPeriod,
          ),
          const SizedBox(height: 20),
          if (!byPeriod) ...[
            _LaborChartPanel(
              range: range,
              days: snapshots,
              departments: departments,
              selectedDepartmentCodes: selectedDepartmentCodes,
              onToggleAll: () {
                final selectAll =
                    selectedDepartmentCodes.length != departments.length;
                for (final department in departments) {
                  onDepartmentSelectionChanged(department.code, selectAll);
                }
              },
            ),
            const SizedBox(height: 20),
          ],
          DistributionPieCard(
            title: 'Hours by department',
            emptyMessage: byPeriod
                ? 'Select at least one pay period.'
                : 'No time cards in the selected range.',
            formatValue: (value) => '${value.toStringAsFixed(1)} h',
            slices: _departmentHours(departments, snapshots),
          ),
          const SizedBox(height: 20),
          EmployeeLaborMatrix(
            matrixId: byPeriod
                ? 'labor-period-${snapshots.map((period) => period.reportDate.toIso8601String()).join(',')}'
                : 'labor-day-${range.start.toIso8601String()}-${range.end.toIso8601String()}',
            description:
                'hours per ${byPeriod ? 'pay period' : 'day'} from exported time cards',
            columns: columns,
            departments: departments,
            selectedDepartmentCodes: selectedDepartmentCodes,
            onDepartmentSelectionChanged: onDepartmentSelectionChanged,
            selectable: !byPeriod,
            dataColumnWidth: byPeriod ? 170 : 120,
          ),
          const SizedBox(height: 22),
          const _DataNote(),
        ],
      );
    },
  );
}

/// Hours per department, plus a slice for employees missing from the directory.
List<PieSlice> _departmentHours(
  List<LaborDepartment> departments,
  List<TimeTrackingSnapshot> snapshots,
) {
  final knownCodes = {
    for (final department in departments)
      for (final employee in department.employees) employee.code,
  };
  final unassigned = snapshots.fold<double>(
    0,
    (sum, snapshot) =>
        sum +
        snapshot.entries
            .where((entry) => !knownCodes.contains(entry.employeeCode))
            .fold<double>(0, (inner, entry) => inner + entry.totalHours),
  );
  return [
    for (final (index, department) in departments.indexed)
      PieSlice(
        label: department.name,
        color: _departmentColor(index),
        value: snapshots.fold<double>(
          0,
          (sum, snapshot) => sum + department.hoursOn(snapshot),
        ),
      ),
    PieSlice(
      label: 'Not in employee directory',
      color: AppTheme.muted,
      value: unassigned,
    ),
  ];
}

class _LaborMetricsPanel extends StatelessWidget {
  const _LaborMetricsPanel({
    required this.range,
    required this.snapshots,
    required this.byPeriod,
  });

  final DashboardDateRange range;
  final List<TimeTrackingSnapshot> snapshots;
  final bool byPeriod;

  @override
  Widget build(BuildContext context) {
    final totalHours = snapshots.fold<double>(
      0,
      (sum, day) => sum + day.totalHours,
    );
    final overtimeHours = snapshots.fold<double>(
      0,
      (sum, day) => sum + day.overtimeHours,
    );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Labor metrics', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            byPeriod
                ? snapshots.isEmpty
                      ? 'No pay period is selected.'
                      : 'Selected pay periods: ${snapshots.map(_periodLabel).join(', ')} · '
                            'labor cost needs payroll amounts, which are not available.'
                : '${snapshots.length} of ${range.dayCount} days in the range have time cards · '
                      'labor cost needs payroll amounts, which are not available.',
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 28,
            runSpacing: 12,
            children: [
              const _Metric(label: 'Labor cost', value: '—'),
              _Metric(
                label: 'Total hours',
                value: totalHours.toStringAsFixed(1),
              ),
              _Metric(
                label: 'Overtime hours',
                value: overtimeHours.toStringAsFixed(1),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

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
          key: ValueKey('labor-metric-value-$label'),
          style: const TextStyle(fontSize: 24, color: AppTheme.ink),
        ),
      ],
    ),
  );
}

class _LaborChartPanel extends StatelessWidget {
  const _LaborChartPanel({
    required this.range,
    required this.days,
    required this.departments,
    required this.selectedDepartmentCodes,
    required this.onToggleAll,
  });

  final DashboardDateRange range;
  final List<TimeTrackingSnapshot> days;
  final List<LaborDepartment> departments;
  final Set<String> selectedDepartmentCodes;
  final VoidCallback onToggleAll;

  @override
  Widget build(BuildContext context) {
    final selected = departments
        .where(
          (department) => selectedDepartmentCodes.contains(department.code),
        )
        .toList();
    final allSelected =
        departments.isNotEmpty &&
        selectedDepartmentCodes.length == departments.length;
    final allValue = allSelected
        ? true
        : selectedDepartmentCodes.isEmpty
        ? false
        : null;
    final dayByDate = {
      for (final day in days)
        DateTime(day.reportDate.year, day.reportDate.month, day.reportDate.day):
            day,
    };
    List<TrendPoint> points(double Function(TimeTrackingSnapshot) hours) => [
      for (final date in range.dates)
        TrendPoint(
          '${date.month}/${date.day}',
          dayByDate[date] == null ? null : hours(dayByDate[date]!),
        ),
    ];

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Daily labor hours',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 18,
            runSpacing: 8,
            children: [
              const _LaborLegendItem(label: 'Total', color: AppTheme.orange),
              for (final department in selected)
                _LaborLegendItem(
                  label: department.name,
                  color: _departmentColor(departments.indexOf(department)),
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
              child: days.isEmpty
                  ? const Center(
                      child: Text(
                        'No time cards in the selected range.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.muted),
                      ),
                    )
                  : MultiTrendChart(
                      series: [
                        TrendSeries(
                          label: 'Total',
                          points: points((day) => day.totalHours),
                          color: AppTheme.orange,
                        ),
                        for (final department in selected)
                          TrendSeries(
                            label: department.name,
                            points: points(department.hoursOn),
                            color: _departmentColor(
                              departments.indexOf(department),
                            ),
                          ),
                      ],
                      axisFormat: TrendAxisFormat.number,
                    ),
            ),
          ),
          Row(
            children: [
              Checkbox(
                key: const ValueKey('toggle-all-departments'),
                visualDensity: VisualDensity.compact,
                tristate: true,
                value: allValue,
                onChanged: departments.isEmpty ? null : (_) => onToggleAll(),
              ),
              const Text('Show all departments'),
            ],
          ),
        ],
      ),
    );
  }
}

class _LaborLegendItem extends StatelessWidget {
  const _LaborLegendItem({required this.label, required this.color});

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

Color _departmentColor(int index) =>
    HSLColor.fromAHSL(1, (index * 137.508) % 360, .62, .42).toColor();

class _DataNote extends StatelessWidget {
  const _DataNote();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppTheme.mint,
      borderRadius: BorderRadius.circular(12),
    ),
    child: const Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.verified_user_outlined, color: AppTheme.teal),
        SizedBox(width: 12),
        Expanded(
          child: Text(
            'Employee-level hours come from the exported time cards. Confirm role-based access and data-handling requirements before sharing this dashboard widely.',
            style: TextStyle(color: AppTheme.navy, height: 1.4),
          ),
        ),
      ],
    ),
  );
}
