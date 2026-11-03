class DashboardDateRange {
  const DashboardDateRange({required this.start, required this.end});

  factory DashboardDateRange.month(int year, int month) => DashboardDateRange(
    start: DateTime(year, month),
    end: DateTime(year, month + 1, 0),
  );

  final DateTime start;
  final DateTime end;

  // Count calendar dates independently of daylight-saving clock changes.
  int get dayCount =>
      DateTime.utc(
        end.year,
        end.month,
        end.day,
      ).difference(DateTime.utc(start.year, start.month, start.day)).inDays +
      1;

  List<DateTime> get dates => List.generate(
    dayCount,
    (index) => DateTime(start.year, start.month, start.day + index),
  );

  bool contains(DateTime date) => !date.isBefore(start) && !date.isAfter(end);
}

class LaborDepartment {
  const LaborDepartment({
    required this.code,
    required this.name,
    required this.employees,
  });

  factory LaborDepartment.fromJson(Map<String, dynamic> json) =>
      LaborDepartment(
        code: json['code'] as String,
        name: json['name'] as String,
        employees: (json['employees'] as List<dynamic>)
            .map(
              (employee) =>
                  LaborEmployee.fromJson(employee as Map<String, dynamic>),
            )
            .toList(),
      );

  final String code;
  final String name;
  final List<LaborEmployee> employees;

  double hoursOn(TimeTrackingSnapshot day) =>
      payCodeHoursOn(day).values.fold<double>(0, (sum, hours) => sum + hours);

  Map<String, double> payCodeHoursOn(TimeTrackingSnapshot day) {
    final codes = {for (final employee in employees) employee.code};
    final totals = <String, double>{};
    for (final entry in day.entries.where(
      (entry) => codes.contains(entry.employeeCode),
    )) {
      entry.hours.forEach(
        (code, hours) => totals[code] = (totals[code] ?? 0) + hours,
      );
    }
    return totals;
  }
}

class LaborEmployee {
  const LaborEmployee({
    required this.code,
    required this.name,
    required this.rateType,
    required this.rateAmount,
  });

  factory LaborEmployee.fromJson(Map<String, dynamic> json) {
    final amount = json['rateAmount'];
    return LaborEmployee(
      code: json['code'] as String,
      name: json['name'] as String,
      rateType: json['rateType'] as String?,
      rateAmount: amount is num ? amount.toDouble() : null,
    );
  }

  final String code;
  final String name;
  final String? rateType;
  final double? rateAmount;

  String get rateSubtitle {
    final amount = rateAmount;
    final type = rateType;
    if (amount == null || type == null) return 'Rate unavailable';

    final amountText = amount == amount.truncateToDouble()
        ? amount.toStringAsFixed(0)
        : amount.toStringAsFixed(2);
    return type == 'hourly'
        ? 'Hourly · \$$amountText/hr'
        : 'Salary · \$$amountText';
  }
}

class TimeTrackingEntry {
  const TimeTrackingEntry({
    required this.employeeCode,
    required this.name,
    required this.hours,
    required this.totalHours,
  });

  factory TimeTrackingEntry.fromJson(Map<String, dynamic> json) =>
      TimeTrackingEntry(
        employeeCode: json['employeeCode'] as String,
        name: json['name'] as String,
        hours: (json['hours'] as Map<String, dynamic>).map(
          (code, value) => MapEntry(code, (value as num).toDouble()),
        ),
        totalHours: (json['totalHours'] as num).toDouble(),
      );

  final String employeeCode;
  final String name;
  final Map<String, double> hours;
  final double totalHours;

  bool get hasHours => totalHours > 0;
}

/// Time cards from one export: a single report day, or a whole pay period.
class TimeTrackingSnapshot {
  TimeTrackingSnapshot({
    required this.sourceFile,
    required this.reportDate,
    DateTime? endDate,
    required this.exportedAt,
    required this.payCodes,
    required this.totalsByPayCode,
    required this.totalHours,
    required this.entries,
  }) : endDate = endDate ?? reportDate;

  factory TimeTrackingSnapshot.fromJson(Map<String, dynamic> json) {
    final totals = json['totals'] as Map<String, dynamic>;
    final start = DateTime.parse(
      (json['reportDate'] ?? json['startDate']) as String,
    );
    return TimeTrackingSnapshot(
      sourceFile: json['sourceFile'] as String,
      reportDate: start,
      endDate: json['endDate'] == null
          ? null
          : DateTime.parse(json['endDate'] as String),
      exportedAt: DateTime.parse(json['exportedAt'] as String),
      payCodes: (json['payCodes'] as List<dynamic>).cast<String>(),
      totalsByPayCode: (totals['byPayCode'] as Map<String, dynamic>).map(
        (code, value) => MapEntry(code, (value as num).toDouble()),
      ),
      totalHours: (totals['totalHours'] as num).toDouble(),
      entries: (json['entries'] as List<dynamic>)
          .map(
            (entry) =>
                TimeTrackingEntry.fromJson(entry as Map<String, dynamic>),
          )
          .toList(),
    );
  }

  final String sourceFile;

  /// First day covered; for a daily export this is the report day.
  final DateTime reportDate;
  final DateTime endDate;
  final DateTime exportedAt;
  final List<String> payCodes;
  final Map<String, double> totalsByPayCode;
  final double totalHours;
  final List<TimeTrackingEntry> entries;

  DashboardDateRange get range =>
      DashboardDateRange(start: reportDate, end: endDate);

  double get overtimeHours => totalsByPayCode.entries
      .where((entry) => entry.key.toUpperCase().startsWith('OT'))
      .fold<double>(0, (sum, entry) => sum + entry.value);

  int get employeesWithHours => entries.where((entry) => entry.hasHours).length;
}

class TimeTrackingData {
  const TimeTrackingData({required this.days, required this.periods});

  /// Newest export for each report day, oldest first.
  final List<TimeTrackingSnapshot> days;

  /// Newest export for each pay period, oldest first.
  final List<TimeTrackingSnapshot> periods;
}

enum LaborViewMode { day, period }

class TrendPoint {
  const TrendPoint(this.label, this.value);

  final String label;
  final double? value;
}
