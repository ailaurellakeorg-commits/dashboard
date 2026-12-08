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

class JobHoursEntry {
  const JobHoursEntry({
    required this.jobCode,
    required this.hours,
    required this.totalHours,
  });

  factory JobHoursEntry.fromJson(Map<String, dynamic> json) => JobHoursEntry(
    jobCode: json['jobCode'] as String,
    hours: (json['hours'] as Map<String, dynamic>).map(
      (code, value) => MapEntry(code, (value as num).toDouble()),
    ),
    totalHours: (json['totalHours'] as num).toDouble(),
  );

  final String jobCode;
  final Map<String, double> hours;
  final double totalHours;
}

class JobHoursSnapshot {
  JobHoursSnapshot({
    required this.sourceFile,
    required this.startDate,
    DateTime? endDate,
    required this.exportedAt,
    required this.payCodes,
    required this.totalsByPayCode,
    required this.totalHours,
    required this.entries,
  }) : endDate = endDate ?? startDate;

  factory JobHoursSnapshot.fromJson(Map<String, dynamic> json) {
    final totals = json['totals'] as Map<String, dynamic>;
    return JobHoursSnapshot(
      sourceFile: json['sourceFile'] as String,
      startDate: DateTime.parse(
        (json['reportDate'] ?? json['startDate']) as String,
      ),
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
          .map((entry) => JobHoursEntry.fromJson(entry as Map<String, dynamic>))
          .toList(),
    );
  }

  final String sourceFile;
  final DateTime startDate;
  final DateTime endDate;
  final DateTime exportedAt;
  final List<String> payCodes;
  final Map<String, double> totalsByPayCode;
  final double totalHours;
  final List<JobHoursEntry> entries;

  DashboardDateRange get range =>
      DashboardDateRange(start: startDate, end: endDate);

  double hoursForJobCode(String jobCode) => entries
      .where((entry) => entry.jobCode == jobCode)
      .fold<double>(0, (sum, entry) => sum + entry.totalHours);
}

class JobHoursData {
  const JobHoursData({required this.days, required this.periods});

  factory JobHoursData.fromJson(Map<String, dynamic> json) {
    List<JobHoursSnapshot> parse(String key) => (json[key] as List<dynamic>)
        .map((item) => JobHoursSnapshot.fromJson(item as Map<String, dynamic>))
        .toList();
    return JobHoursData(days: parse('days'), periods: parse('periods'));
  }

  final List<JobHoursSnapshot> days;
  final List<JobHoursSnapshot> periods;

  List<String> get jobCodes => {
    for (final snapshot in [...days, ...periods])
      for (final entry in snapshot.entries) entry.jobCode,
  }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  double? ppdOn(
    DateTime date, {
    required int? census,
    required List<String> jobCodes,
  }) {
    if (census == null ||
        census <= 0 ||
        !this.jobCodes.toSet().containsAll(jobCodes)) {
      return null;
    }
    final snapshot = days
        .where(
          (item) =>
              item.startDate.year == date.year &&
              item.startDate.month == date.month &&
              item.startDate.day == date.day,
        )
        .firstOrNull;
    if (snapshot == null) return null;
    final hours = jobCodes.fold<double>(
      0,
      (total, code) => total + snapshot.hoursForJobCode(code),
    );
    return hours / census;
  }
}

abstract final class CensusPpdJobCodes {
  static const snf = [
    'RN Floor Nurse',
    'LPN Charge Nurse',
    'CNA/Nursing Asst-SNF',
  ];
  static const assistedLiving = [
    'CNA/Nursing Asst-AL',
    'Medication Aide - Certified',
    'LPN - Assisted Living',
  ];
}

enum LaborViewMode { day, period }

enum JobHoursViewMode { day, period }

class CensusPayer {
  const CensusPayer({
    required this.name,
    required this.code,
    required this.type,
    required this.dailyByDay,
  });

  final String name;
  final String code;
  final String type;

  /// Resident days keyed by day of month.
  final Map<int, int> dailyByDay;
}

/// Daily census by payer for one calendar month, from its newest export.
class CensusMonth {
  const CensusMonth({
    required this.year,
    required this.month,
    required this.sourceFile,
    required this.extractedAt,
    required this.payers,
    required this.totalByDay,
  });

  factory CensusMonth.fromJson(Map<String, dynamic> json) {
    final days = (json['days'] as List<dynamic>).cast<int>();
    Map<int, int> byDay(List<dynamic> values) => {
      for (var index = 0; index < days.length; index++)
        days[index]: (values[index] as num).toInt(),
    };
    return CensusMonth(
      year: json['year'] as int,
      month: json['month'] as int,
      sourceFile: json['sourceFile'] as String,
      extractedAt: DateTime.parse(json['extractedAt'] as String),
      payers: [
        for (final payer in json['payers'] as List<dynamic>)
          CensusPayer(
            name: (payer as Map<String, dynamic>)['name'] as String,
            code: payer['code'] as String,
            type: payer['type'] as String,
            dailyByDay: byDay(payer['daily'] as List<dynamic>),
          ),
      ],
      totalByDay: byDay(json['totalDaily'] as List<dynamic>),
    );
  }

  final int year;
  final int month;
  final String sourceFile;
  final DateTime extractedAt;
  final List<CensusPayer> payers;
  final Map<int, int> totalByDay;

  bool covers(DateTime date) => date.year == year && date.month == month;

  /// Days after the export date are not reported yet.
  bool hasData(DateTime date) =>
      covers(date) &&
      totalByDay.containsKey(date.day) &&
      !date.isAfter(
        DateTime(extractedAt.year, extractedAt.month, extractedAt.day),
      );
}

class CensusData {
  const CensusData({required this.months});

  factory CensusData.fromJson(Map<String, dynamic> json) => CensusData(
    months: [
      for (final month in json['months'] as List<dynamic>)
        CensusMonth.fromJson(month as Map<String, dynamic>),
    ],
  );

  final List<CensusMonth> months;

  CensusMonth? _monthOf(DateTime date) {
    for (final month in months) {
      if (month.hasData(date)) return month;
    }
    return null;
  }

  bool hasData(DateTime date) => _monthOf(date) != null;

  int? totalOn(DateTime date) => _monthOf(date)?.totalByDay[date.day];

  int? payerOn(String payerCode, DateTime date) {
    final month = _monthOf(date);
    if (month == null) return null;
    for (final payer in month.payers) {
      if (payer.code == payerCode) return payer.dailyByDay[date.day] ?? 0;
    }
    return 0;
  }

  /// Payers of every month, in the order of the newest month that lists them.
  List<CensusPayer> get payers {
    final byCode = <String, CensusPayer>{};
    for (final month in months) {
      for (final payer in month.payers) {
        byCode[payer.code] = payer;
      }
    }
    return byCode.values.toList();
  }
}

class FacilityCensusData {
  const FacilityCensusData({required this.asOfDate, required this.facilities});

  factory FacilityCensusData.fromJson(Map<String, dynamic> json) =>
      FacilityCensusData(
        asOfDate: DateTime.parse(json['asOfDate'] as String),
        facilities: [
          for (final facility in json['facilities'] as List<dynamic>)
            FacilityCensus.fromJson(facility as Map<String, dynamic>),
        ],
      );

  final DateTime asOfDate;
  final List<FacilityCensus> facilities;

  bool hasData(FacilityCensus facility, DateTime date) =>
      !DateTime(date.year, date.month, date.day).isAfter(asOfDate) &&
      facility.censusOn(date) != null;

  int? occupiedUnits(FacilityCensus facility, DateTime date) =>
      hasData(facility, date)
      ? facility.units.where((unit) => unit.staysOn(date).isNotEmpty).length
      : null;
}

class FacilityCensus {
  const FacilityCensus({
    required this.type,
    required this.units,
    required this.dailyCensus,
  });

  factory FacilityCensus.fromJson(Map<String, dynamic> json) => FacilityCensus(
    type: json['type'] as String,
    dailyCensus: (json['dailyCensus'] as Map<String, dynamic>).map(
      (date, census) => MapEntry(date, (census as num).toInt()),
    ),
    units: [
      for (final unit in json['units'] as List<dynamic>)
        FacilityCensusUnit.fromJson(unit as Map<String, dynamic>),
    ],
  );

  final String type;
  final List<FacilityCensusUnit> units;
  final Map<String, int> dailyCensus;

  int? censusOn(DateTime date) =>
      dailyCensus['${date.year.toString().padLeft(4, '0')}-'
          '${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')}'];
}

class FacilityCensusUnit {
  const FacilityCensusUnit({required this.number, required this.stays});

  factory FacilityCensusUnit.fromJson(Map<String, dynamic> json) =>
      FacilityCensusUnit(
        number: json['number'] as String,
        stays: [
          for (final stay in json['stays'] as List<dynamic>)
            FacilityCensusStay.fromJson(stay as Map<String, dynamic>),
        ],
      );

  final String number;
  final List<FacilityCensusStay> stays;

  List<FacilityCensusStay> staysOn(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    return stays.where((stay) => stay.occupies(day)).toList();
  }
}

class FacilityCensusStay {
  const FacilityCensusStay({
    required this.admissionDate,
    required this.dischargeDate,
    required this.levelOfCare,
    required this.payerType,
  });

  factory FacilityCensusStay.fromJson(Map<String, dynamic> json) =>
      FacilityCensusStay(
        admissionDate: DateTime.parse(json['admissionDate'] as String),
        dischargeDate: json['dischargeDate'] == null
            ? null
            : DateTime.parse(json['dischargeDate'] as String),
        levelOfCare: json['levelOfCare'] as String,
        payerType: json['payerType'] as String,
      );

  final DateTime admissionDate;
  final DateTime? dischargeDate;
  final String levelOfCare;
  final String payerType;

  bool occupies(DateTime day) =>
      !day.isBefore(admissionDate) &&
      (dischargeDate == null || day.isBefore(dischargeDate!));
}

class TrendPoint {
  const TrendPoint(this.label, this.value);

  final String label;
  final double? value;
}
