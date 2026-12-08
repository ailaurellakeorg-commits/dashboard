import 'package:flutter/material.dart';
import 'package:two_dimensional_scrollables/two_dimensional_scrollables.dart';

import '../../config/app_theme.dart';
import '../../models/dashboard_models.dart';
import '../../utils/date_formatters.dart';
import 'app_card.dart';

/// One matrix column: a day or a pay period. A null snapshot means nothing was exported.
class LaborMatrixColumn {
  const LaborMatrixColumn({required this.title, required this.snapshot});

  final String title;
  final TimeTrackingSnapshot? snapshot;
}

class EmployeeLaborMatrix extends StatefulWidget {
  const EmployeeLaborMatrix({
    super.key,
    required this.matrixId,
    required this.description,
    required this.columns,
    required this.departments,
    required this.selectedDepartmentCodes,
    required this.onDepartmentSelectionChanged,
    this.selectable = true,
    this.dataColumnWidth = 120,
  });

  final String matrixId;
  final String description;
  final List<LaborMatrixColumn> columns;
  final List<LaborDepartment> departments;
  final Set<String> selectedDepartmentCodes;
  final void Function(String departmentCode, bool selected)
  onDepartmentSelectionChanged;

  /// Whether departments carry chart-selection checkboxes.
  final bool selectable;
  final double dataColumnWidth;

  @override
  State<EmployeeLaborMatrix> createState() => _EmployeeLaborMatrixState();
}

class JobHoursMatrixColumn {
  const JobHoursMatrixColumn({required this.title, required this.snapshot});

  final String title;
  final JobHoursSnapshot? snapshot;
}

class JobHoursMatrix extends StatelessWidget {
  const JobHoursMatrix({
    super.key,
    required this.matrixId,
    required this.description,
    required this.columns,
    required this.jobCodes,
    required this.selectedJobCodes,
    required this.onJobCodeSelectionChanged,
    this.selectable = true,
    this.dataColumnWidth = 120,
  });

  final String matrixId;
  final String description;
  final List<JobHoursMatrixColumn> columns;
  final List<String> jobCodes;
  final Set<String> selectedJobCodes;
  final void Function(String code, bool selected) onJobCodeSelectionChanged;
  final bool selectable;
  final double dataColumnWidth;

  @override
  Widget build(BuildContext context) => DetailMatrix(
    matrixId: matrixId,
    title: 'Job Hours detail',
    description: '${jobCodes.length} job codes · $description',
    rowCount: jobCodes.length,
    columnCount: columns.length,
    leadingColumnWidth: 250,
    dataColumnWidth: dataColumnWidth,
    headerHeight: 72,
    rowHeight: 72,
    cornerBuilder: (_) => const MatrixHeaderCell(
      title: 'JOB CODE',
      detail: 'Hours by pay code',
      leading: true,
    ),
    rowHeaderBuilder: (context, row) {
      final code = jobCodes[row];
      return Row(
        children: [
          if (selectable)
            Checkbox(
              key: ValueKey('job-code-toggle-$code'),
              value: selectedJobCodes.contains(code),
              onChanged: (selected) =>
                  onJobCodeSelectionChanged(code, selected ?? false),
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          Expanded(
            child: MatrixHeaderCell(title: code, detail: '', leading: true),
          ),
        ],
      );
    },
    columnHeaderBuilder: (context, column) {
      final snapshot = columns[column].snapshot;
      return MatrixHeaderCell(
        title: columns[column].title,
        detail: snapshot == null
            ? 'No Job Hours\nexported'
            : '${snapshot.totalHours.toStringAsFixed(1)}h\n${snapshot.entries.length} job codes',
        missing: snapshot == null,
      );
    },
    cellBuilder: (context, row, column) {
      final snapshot = columns[column].snapshot;
      if (snapshot == null) {
        return const MatrixValueCell(primary: 'N/A', missing: true);
      }
      final jobCode = jobCodes[row];
      final entry = snapshot.entries
          .where((item) => item.jobCode == jobCode)
          .firstOrNull;
      if (entry == null || entry.totalHours <= 0) {
        return const MatrixValueCell(primary: '\u2014');
      }
      return MatrixValueCell(
        primary: '${entry.totalHours.toStringAsFixed(1)}h',
        secondary: _breakdown(snapshot.payCodes, entry.hours),
      );
    },
  );
}

class _EmployeeLaborMatrixState extends State<EmployeeLaborMatrix> {
  final Set<String> _expandedDepartments = {};

  @override
  Widget build(BuildContext context) {
    final columns = widget.columns;
    final entriesByColumn = [
      for (final column in columns)
        {
          for (final entry
              in column.snapshot?.entries ?? const <TimeTrackingEntry>[])
            entry.employeeCode: entry,
        },
    ];
    final visibleRows = <_LaborMatrixRow>[];
    for (final department in widget.departments) {
      visibleRows.add(_LaborMatrixRow.department(department));
      if (_expandedDepartments.contains(department.code)) {
        visibleRows.addAll(
          department.employees.map(
            (employee) => _LaborMatrixRow.employee(department, employee),
          ),
        );
      }
    }
    final employeeCount = widget.departments.fold<int>(
      0,
      (count, department) => count + department.employees.length,
    );

    return DetailMatrix(
      matrixId: widget.matrixId,
      title: 'Employee labor detail',
      description:
          '$employeeCount employees across ${widget.departments.length} departments · '
          '${widget.description}',
      rowCount: visibleRows.length,
      columnCount: columns.length,
      leadingColumnWidth: 250,
      dataColumnWidth: widget.dataColumnWidth,
      headerHeight: 72,
      rowHeight: 72,
      cornerBuilder: (_) => const MatrixHeaderCell(
        title: 'DEPARTMENT / EMPLOYEE',
        detail: 'Rates and hours',
        leading: true,
      ),
      rowHeaderBuilder: (context, row) {
        final item = visibleRows[row];
        if (item.employee case final employee?) {
          return Padding(
            padding: const EdgeInsets.only(left: 24),
            child: MatrixHeaderCell(
              title: employee.name,
              detail: employee.rateSubtitle,
              leading: true,
            ),
          );
        }

        final department = item.department;
        final expanded = _expandedDepartments.contains(department.code);
        return Row(
          children: [
            if (widget.selectable)
              Checkbox(
                key: ValueKey('department-toggle-${department.code}'),
                value: widget.selectedDepartmentCodes.contains(department.code),
                onChanged: (selected) => widget.onDepartmentSelectionChanged(
                  department.code,
                  selected ?? false,
                ),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            IconButton(
              key: ValueKey('expand-department-${department.code}'),
              tooltip: expanded ? 'Collapse department' : 'Expand department',
              onPressed: () => setState(() {
                if (expanded) {
                  _expandedDepartments.remove(department.code);
                } else {
                  _expandedDepartments.add(department.code);
                }
              }),
              icon: Icon(
                expanded ? Icons.expand_more : Icons.chevron_right,
                size: 18,
                color: AppTheme.muted,
              ),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 32, height: 42),
            ),
            Expanded(
              child: MatrixHeaderCell(
                title: department.name,
                detail:
                    '${department.employees.length} employees · ${department.code}',
                leading: true,
              ),
            ),
          ],
        );
      },
      columnHeaderBuilder: (context, column) {
        final snapshot = columns[column].snapshot;
        return MatrixHeaderCell(
          title: columns[column].title,
          detail: snapshot == null
              ? 'No time cards\nexported'
              : '${snapshot.totalHours.toStringAsFixed(1)}h\n${snapshot.employeesWithHours} employees',
          missing: snapshot == null,
        );
      },
      cellBuilder: (context, row, column) {
        final day = columns[column].snapshot;
        if (day == null) {
          return const MatrixValueCell(primary: 'N/A', missing: true);
        }
        final matrixRow = visibleRows[row];
        final employee = matrixRow.employee;
        if (employee == null) {
          final hours = matrixRow.department.hoursOn(day);
          return MatrixValueCell(
            primary: hours == 0 ? '—' : '${hours.toStringAsFixed(1)}h',
            secondary: hours == 0
                ? null
                : _breakdown(
                    day.payCodes,
                    matrixRow.department.payCodeHoursOn(day),
                  ),
          );
        }
        final entry = entriesByColumn[column][employee.code];
        if (entry == null || !entry.hasHours) {
          return const MatrixValueCell(primary: '—');
        }
        return MatrixValueCell(
          primary: '${entry.totalHours.toStringAsFixed(1)}h',
          secondary: _breakdown(day.payCodes, entry.hours),
          emphasized: entry.hours.keys.any(
            (code) => code.toUpperCase().startsWith('OT'),
          ),
        );
      },
    );
  }
}

String _breakdown(List<String> payCodes, Map<String, double> hours) => [
  for (final code in payCodes)
    if ((hours[code] ?? 0) > 0) '$code ${hours[code]!.toStringAsFixed(1)}',
].join(' + ');

class _LaborMatrixRow {
  const _LaborMatrixRow.department(this.department) : employee = null;

  const _LaborMatrixRow.employee(this.department, this.employee);

  final LaborDepartment department;
  final LaborEmployee? employee;
}

class FacilityCensusMatrix extends StatefulWidget {
  const FacilityCensusMatrix({
    super.key,
    required this.range,
    required this.data,
    required this.facility,
    required this.jobHours,
    required this.selected,
    required this.onSelectionChanged,
  });

  final DashboardDateRange range;
  final FacilityCensusData data;
  final FacilityCensus facility;
  final JobHoursData? jobHours;
  final bool selected;
  final ValueChanged<bool> onSelectionChanged;

  @override
  State<FacilityCensusMatrix> createState() => _FacilityCensusMatrixState();
}

class _FacilityCensusMatrixState extends State<FacilityCensusMatrix> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final dates = widget.range.dates.reversed.toList();
    final facility = widget.facility;
    return DetailMatrix(
      matrixId:
          'facility-${facility.type}-${widget.range.start.toIso8601String()}-${widget.range.end.toIso8601String()}',
      title: '${facility.type} census',
      description:
          '${facility.units.length} recorded units · residents in house per day',
      expanded: true,
      headerLeading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Checkbox(
            key: ValueKey('facility-toggle-${facility.type}'),
            value: widget.selected,
            onChanged: (value) => widget.onSelectionChanged(value ?? false),
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            key: ValueKey('facility-expand-${facility.type}'),
            tooltip: _expanded
                ? 'Collapse ${facility.type} census'
                : 'Expand ${facility.type} census',
            onPressed: () => setState(() => _expanded = !_expanded),
            icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
          ),
        ],
      ),
      rowCount: _expanded ? facility.units.length + 1 : 1,
      columnCount: dates.length,
      leadingColumnWidth: 250,
      dataColumnWidth: 130,
      headerHeight: 72,
      rowHeight: 72,
      cornerBuilder: (_) => const SizedBox.shrink(),
      rowHeaderBuilder: (context, row) => row == 0
          ? const MatrixHeaderCell(
              title: 'Total census',
              detail: 'Residents',
              leading: true,
            )
          : MatrixHeaderCell(
              title: facility.units[row - 1].number,
              detail: '',
              leading: true,
            ),
      columnHeaderBuilder: (context, column) {
        final date = dates[column];
        final total = facility.censusOn(date);
        return MatrixHeaderCell(
          title: formatShortDate(date),
          detail: total == null ? 'No data\nreported' : '$total residents',
          missing: total == null,
        );
      },
      cellBuilder: (context, row, column) {
        final date = dates[column];
        if (!widget.data.hasData(facility, date)) {
          return MatrixValueCell(
            primary: 'N/A',
            secondary:
                row == 0 && (facility.type == 'AL' || facility.type == 'IL')
                ? 'PPD N/A'
                : null,
            missing: true,
          );
        }
        if (row == 0) {
          final census = facility.censusOn(date);
          if (census == null) {
            return const MatrixValueCell(primary: 'N/A', missing: true);
          }
          final ppd = facility.type == 'AL' || facility.type == 'IL'
              ? widget.jobHours?.ppdOn(
                  date,
                  census: census,
                  jobCodes: CensusPpdJobCodes.assistedLiving,
                )
              : null;
          return MatrixValueCell(
            primary: '$census',
            secondary: facility.type == 'AL' || facility.type == 'IL'
                ? 'PPD ${ppd?.toStringAsFixed(2) ?? 'N/A'}'
                : null,
            emphasized: true,
          );
        }
        final stays = facility.units[row - 1].staysOn(date);
        if (stays.isEmpty) return const MatrixValueCell(primary: '\u2014');
        final care = stays
            .map(
              (stay) => stay.levelOfCare.isEmpty ? 'Unknown' : stay.levelOfCare,
            )
            .toSet()
            .join(' + ');
        final payers = stays
            .map((stay) => stay.payerType.isEmpty ? 'Unknown' : stay.payerType)
            .toSet()
            .join(' + ');
        return Tooltip(
          message: '$care / $payers',
          child: MatrixValueCell(
            primary: care,
            secondary: payers,
            emphasized: true,
          ),
        );
      },
    );
  }
}

class CensusPayerMatrix extends StatelessWidget {
  const CensusPayerMatrix({
    super.key,
    required this.range,
    required this.data,
    required this.jobHours,
    required this.selectedPayerCodes,
    required this.onPayerSelectionChanged,
  });

  final DashboardDateRange range;
  final CensusData data;
  final JobHoursData? jobHours;
  final Set<String> selectedPayerCodes;
  final void Function(String payerCode, bool selected) onPayerSelectionChanged;

  @override
  Widget build(BuildContext context) {
    final dates = range.dates.reversed.toList();
    final payers = data.payers;
    final reportedDays = dates.where(data.hasData).length;
    return DetailMatrix(
      matrixId:
          'census-${range.start.toIso8601String()}-${range.end.toIso8601String()}',
      title: 'Census by payer',
      description:
          '${payers.length} payers · residents in house per day · '
          '$reportedDays/${dates.length} days reported',
      rowCount: payers.length + 1,
      columnCount: dates.length,
      leadingColumnWidth: 250,
      dataColumnWidth: 96,
      headerHeight: 72,
      rowHeight: 48,
      cornerBuilder: (_) => const MatrixHeaderCell(
        title: 'PAYER',
        detail: 'Daily census',
        leading: true,
      ),
      rowHeaderBuilder: (context, row) {
        if (row == 0) {
          return const Padding(
            padding: EdgeInsets.only(left: 12),
            child: MatrixHeaderCell(
              title: 'Total census',
              detail: 'All payers',
              leading: true,
            ),
          );
        }
        final payer = payers[row - 1];
        return Row(
          children: [
            Checkbox(
              key: ValueKey('payer-toggle-${payer.code}'),
              value: selectedPayerCodes.contains(payer.code),
              onChanged: (selected) =>
                  onPayerSelectionChanged(payer.code, selected ?? false),
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            Expanded(
              child: MatrixHeaderCell(
                title: payer.name,
                detail: '${payer.code} · ${payer.type}',
                leading: true,
              ),
            ),
          ],
        );
      },
      columnHeaderBuilder: (context, column) {
        final date = dates[column];
        final total = data.totalOn(date);
        return MatrixHeaderCell(
          title: formatShortDate(date),
          detail: total == null ? 'No data\nreported' : '$total residents',
          missing: total == null,
        );
      },
      cellBuilder: (context, row, column) {
        final date = dates[column];
        final value = row == 0
            ? data.totalOn(date)
            : data.payerOn(payers[row - 1].code, date);
        if (value == null) {
          return MatrixValueCell(
            primary: 'N/A',
            secondary: row == 0 ? 'PPD N/A' : null,
            missing: true,
          );
        }
        final ppd = row == 0
            ? jobHours?.ppdOn(
                date,
                census: value,
                jobCodes: CensusPpdJobCodes.snf,
              )
            : null;
        return MatrixValueCell(
          primary: value == 0 ? '\u2014' : '$value',
          secondary: row == 0
              ? 'PPD ${ppd?.toStringAsFixed(2) ?? 'N/A'}'
              : null,
          emphasized: row == 0,
        );
      },
    );
  }
}

typedef MatrixIndexedBuilder = Widget Function(BuildContext context, int index);
typedef MatrixCellBuilder = Widget Function(
  BuildContext context,
  int row,
  int column,
);

class DetailMatrix extends StatelessWidget {
  const DetailMatrix({
    super.key,
    required this.matrixId,
    required this.title,
    required this.description,
    required this.rowCount,
    required this.columnCount,
    required this.leadingColumnWidth,
    required this.dataColumnWidth,
    required this.headerHeight,
    required this.rowHeight,
    required this.cornerBuilder,
    required this.rowHeaderBuilder,
    required this.columnHeaderBuilder,
    required this.cellBuilder,
    this.headerLeading,
    this.expanded = true,
  });

  final String matrixId;
  final String title;
  final String description;
  final int rowCount;
  final int columnCount;
  final double leadingColumnWidth;
  final double dataColumnWidth;
  final double headerHeight;
  final double rowHeight;
  final WidgetBuilder cornerBuilder;
  final MatrixIndexedBuilder rowHeaderBuilder;
  final MatrixIndexedBuilder columnHeaderBuilder;
  final MatrixCellBuilder cellBuilder;
  final Widget? headerLeading;
  final bool expanded;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 11),
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                ?headerLeading,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        description,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                if (expanded && constraints.maxWidth >= 500) ...[
                  const SizedBox(width: 12),
                  const Row(
                    children: [
                      Icon(Icons.swap_horiz, size: 16, color: AppTheme.muted),
                      SizedBox(width: 6),
                      Text(
                        'Drag sideways for dates',
                        style: TextStyle(fontSize: 12, color: AppTheme.muted),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        if (expanded) ...[
          const Divider(height: 1, color: AppTheme.line),
          SizedBox(
            // Full content height, so the page scrolls vertically instead of the table.
            height: headerHeight + rowCount * rowHeight,
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(16),
              ),
              child: TableView.builder(
                key: ValueKey(matrixId),
                pinnedRowCount: 1,
                pinnedColumnCount: 1,
                verticalDetails: const ScrollableDetails.vertical(
                  physics: NeverScrollableScrollPhysics(),
                ),
                // Only horizontal movement stays inside the table; lock it to the
                // dominant axis so it needs an intentional sideways gesture.
                diagonalDragBehavior: DiagonalDragBehavior.none,
                rowCount: rowCount + 1,
                columnCount: columnCount + 1,
                rowBuilder: (row) => TableSpan(
                  extent: FixedTableSpanExtent(
                    row == 0 ? headerHeight : rowHeight,
                  ),
                ),
                columnBuilder: (column) => TableSpan(
                  extent: FixedTableSpanExtent(
                    column == 0 ? leadingColumnWidth : dataColumnWidth,
                  ),
                ),
                cellBuilder: (context, vicinity) {
                  final row = vicinity.row;
                  final column = vicinity.column;
                  final child = switch ((row, column)) {
                    (0, 0) => cornerBuilder(context),
                    (0, _) => columnHeaderBuilder(context, column - 1),
                    (_, 0) => rowHeaderBuilder(context, row - 1),
                    _ => cellBuilder(context, row - 1, column - 1),
                  };
                  return TableViewCell(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: row == 0
                            ? AppTheme.mint
                            : column == 0
                            ? AppTheme.canvas
                            : Colors.white,
                        border: const Border(
                          right: BorderSide(color: AppTheme.line),
                          bottom: BorderSide(color: AppTheme.line),
                        ),
                      ),
                      child: child,
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

class MatrixHeaderCell extends StatelessWidget {
  const MatrixHeaderCell({
    super.key,
    required this.title,
    required this.detail,
    this.leading = false,
    this.missing = false,
  });

  final String title;
  final String detail;
  final bool leading;
  final bool missing;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: missing ? AppTheme.red.withValues(alpha: .08) : Colors.transparent,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: leading
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Text(
            title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            textAlign: leading ? TextAlign.start : TextAlign.center,
            style: TextStyle(
              color: missing ? AppTheme.red : AppTheme.ink,
              fontSize: leading ? 12 : 11,
              fontWeight: FontWeight.w700,
              height: 1.18,
            ),
          ),
          if (detail.isNotEmpty) ...[
            const SizedBox(height: 1),
            Text(
              detail,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: leading ? TextAlign.start : TextAlign.center,
              style: TextStyle(
                color: missing ? AppTheme.red : AppTheme.muted,
                fontSize: 9.5,
                fontWeight: FontWeight.w500,
                height: 1.25,
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class MatrixValueCell extends StatelessWidget {
  const MatrixValueCell({
    super.key,
    required this.primary,
    this.secondary,
    this.emphasized = false,
    this.partial = false,
    this.missing = false,
  });

  final String primary;
  final String? secondary;
  final bool emphasized;
  final bool partial;
  final bool missing;

  @override
  Widget build(BuildContext context) {
    final color = missing
        ? AppTheme.red
        : emphasized
        ? AppTheme.teal
        : partial
        ? AppTheme.orange
        : AppTheme.muted;
    return ColoredBox(
      color: missing
          ? AppTheme.red.withValues(alpha: .08)
          : emphasized
          ? AppTheme.mint.withValues(alpha: .55)
          : partial
          ? AppTheme.orange.withValues(alpha: .08)
          : Colors.transparent,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              primary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: emphasized || partial
                    ? FontWeight.w700
                    : FontWeight.w500,
              ),
            ),
            if (secondary != null) ...[
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                child: Divider(height: 1, color: AppTheme.line),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  secondary!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 10),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
