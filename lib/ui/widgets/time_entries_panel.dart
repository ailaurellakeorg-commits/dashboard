import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../models/dashboard_models.dart';
import '../../utils/date_formatters.dart';
import 'app_card.dart';

const _unmatchedGroupCode = '__not_in_directory__';

/// Time entries for every report day in the selected range, summed per employee.
class TimeEntriesPanel extends StatelessWidget {
  const TimeEntriesPanel({
    super.key,
    required this.emptyMessage,
    required this.days,
    required this.departments,
    this.unit = 'day',
  });

  final String emptyMessage;
  final List<TimeTrackingSnapshot> days;
  final List<LaborDepartment> departments;

  /// Singular name of what each snapshot covers, such as "day" or "pay period".
  final String unit;

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) {
      return AppCard(child: Text(emptyMessage));
    }
    final employees = _aggregate();
    final groups = _groups(employees);
    final totalHours = employees.fold<double>(
      0,
      (sum, employee) => sum + employee.totalHours,
    );
    final latestExport = days
        .map((day) => day.exportedAt)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    final latestTime =
        '${latestExport.hour.toString().padLeft(2, '0')}:'
        '${latestExport.minute.toString().padLeft(2, '0')}';
    final payCodes = {for (final day in days) ...day.payCodes}.toList();

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Time entries', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            '${days.length} $unit${days.length == 1 ? '' : 's'} with time cards · '
            '${employees.length} employees · ${totalHours.toStringAsFixed(2)} h',
            key: const ValueKey('time-entries-summary'),
          ),
          const SizedBox(height: 4),
          Text(
            'Newest export for each $unit; latest exported '
            '${formatShortDate(latestExport)}, ${latestExport.year} $latestTime',
            style: const TextStyle(fontSize: 12, color: AppTheme.muted),
          ),
          const SizedBox(height: 8),
          // ExpansionTile paints ink on the nearest Material, which AppCard's decoration would hide.
          Material(
            color: Colors.transparent,
            child: Column(
              children: [
                for (final group in groups)
                  ExpansionTile(
                    key: ValueKey('time-entries-group-${group.code}'),
                    shape: const Border(),
                    collapsedShape: const Border(),
                    tilePadding: EdgeInsets.zero,
                    title: Text(group.name),
                    subtitle: Text(
                      '${group.employees.length} employees · '
                      '${group.totalHours.toStringAsFixed(2)} h',
                    ),
                    children: [
                      for (final employee in group.employees)
                        ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.only(left: 16),
                          title: Text(employee.name),
                          subtitle: Text(
                            [
                              for (final code in payCodes)
                                if (employee.hours[code] case final hours?)
                                  '$code ${hours.toStringAsFixed(2)}',
                            ].join(' · '),
                          ),
                          trailing: Text(
                            '${employee.totalHours.toStringAsFixed(2)} h',
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<_EmployeeHours> _aggregate() {
    final byCode = <String, _EmployeeHours>{};
    for (final day in days) {
      for (final entry in day.entries.where((entry) => entry.hasHours)) {
        final employee = byCode.putIfAbsent(
          entry.employeeCode,
          () => _EmployeeHours(entry.employeeCode, entry.name),
        );
        employee.totalHours += entry.totalHours;
        entry.hours.forEach(
          (code, hours) =>
              employee.hours[code] = (employee.hours[code] ?? 0) + hours,
        );
      }
    }
    return byCode.values.toList();
  }

  List<_EntryGroup> _groups(List<_EmployeeHours> employees) {
    final departmentByEmployee = {
      for (final department in departments)
        for (final employee in department.employees) employee.code: department,
    };
    final byDepartment = <String, List<_EmployeeHours>>{};
    final unmatched = <_EmployeeHours>[];
    for (final employee in employees) {
      final department = departmentByEmployee[employee.code];
      if (department == null) {
        unmatched.add(employee);
      } else {
        byDepartment.putIfAbsent(department.code, () => []).add(employee);
      }
    }
    int byName(_EmployeeHours a, _EmployeeHours b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return [
      for (final department in departments)
        if (byDepartment[department.code] case final members?)
          _EntryGroup(department.code, department.name, members..sort(byName)),
      if (unmatched.isNotEmpty)
        _EntryGroup(
          _unmatchedGroupCode,
          'Not in employee directory',
          unmatched..sort(byName),
        ),
    ];
  }
}

class _EmployeeHours {
  _EmployeeHours(this.code, this.name);

  final String code;
  final String name;
  final Map<String, double> hours = {};
  double totalHours = 0;
}

class _EntryGroup {
  const _EntryGroup(this.code, this.name, this.employees);

  final String code;
  final String name;
  final List<_EmployeeHours> employees;

  double get totalHours =>
      employees.fold<double>(0, (sum, employee) => sum + employee.totalHours);
}
