import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laurel_lake_dashboard/models/dashboard_models.dart';
import 'package:laurel_lake_dashboard/repositories/job_hours_repository.dart';

void main() {
  test('loads day and pay-period Job Hours snapshots', () async {
    final repository = HttpJobHoursRepository(
      client: MockClient((request) async {
        expect(request.url.path, '/api/job-hours');
        return http.Response(
          jsonEncode({
            'days': [
              {
                'sourceFile':
                    'job_hours_yesterday_20261104_at_20261105053219.xml',
                'reportDate': '2026-11-04',
                'exportedAt': '2026-11-05T05:32:19',
                'payCodes': ['RG1', 'PTO'],
                'totals': {
                  'byPayCode': {'RG1': 20, 'PTO': 3},
                  'totalHours': 23,
                },
                'entries': [
                  {
                    'jobCode': 'Nursing',
                    'hours': {'RG1': 20, 'PTO': 3},
                    'totalHours': 23,
                  },
                ],
              },
            ],
            'periods': [
              {
                'sourceFile': 'job_hours_previous_from_20261018_to_20261031_at_20261105053205.xml',
                'startDate': '2026-10-18',
                'endDate': '2026-10-31',
                'exportedAt': '2026-11-05T05:32:05',
                'payCodes': ['RG1'],
                'totals': {
                  'byPayCode': {'RG1': 40},
                  'totalHours': 40,
                },
                'entries': [
                  {
                    'jobCode': 'Nursing',
                    'hours': {'RG1': 40},
                    'totalHours': 40,
                  },
                ],
              },
            ],
          }),
          200,
        );
      }),
    );

    final data = await repository.load();

    expect(data.days.single.startDate, DateTime(2026, 11, 4));
    expect(data.days.single.endDate, DateTime(2026, 11, 4));
    expect(data.days.single.totalHours, 23);
    expect(data.days.single.entries.single.jobCode, 'Nursing');
    expect(data.days.single.entries.single.hours['PTO'], 3);
    expect(data.periods.single.startDate, DateTime(2026, 10, 18));
    expect(data.periods.single.endDate, DateTime(2026, 10, 31));
    expect(data.periods.single.hoursForJobCode('Nursing'), 40);
    expect(data.jobCodes, ['Nursing']);
  });

  test(
    'calculates daily PPD from selected job codes and resident census',
    () async {
      final data = JobHoursData(
        days: [
          JobHoursSnapshot(
            sourceFile: 'daily.xml',
            startDate: DateTime(2026, 11, 1),
            exportedAt: DateTime(2026, 11, 2),
            payCodes: const ['RG1'],
            totalsByPayCode: const {},
            totalHours: 19,
            entries: const [
              JobHoursEntry(
                jobCode: 'RN Floor Nurse',
                hours: {'RG1': 8},
                totalHours: 8,
              ),
              JobHoursEntry(
                jobCode: 'LPN Charge Nurse',
                hours: {'RG1': 5},
                totalHours: 5,
              ),
              JobHoursEntry(
                jobCode: 'CNA/Nursing Asst-SNF',
                hours: {'RG1': 6},
                totalHours: 6,
              ),
              JobHoursEntry(
                jobCode: 'Dietary',
                hours: {'RG1': 90},
                totalHours: 90,
              ),
            ],
          ),
        ],
        periods: const [],
      );

      expect(
        data.ppdOn(
          DateTime(2026, 11, 1),
          census: 10,
          jobCodes: CensusPpdJobCodes.snf,
        ),
        1.9,
      );
      expect(
        data.ppdOn(
          DateTime(2026, 11, 2),
          census: 10,
          jobCodes: CensusPpdJobCodes.snf,
        ),
        isNull,
      );
      expect(
        data.ppdOn(
          DateTime(2026, 11, 1),
          census: 0,
          jobCodes: CensusPpdJobCodes.snf,
        ),
        isNull,
      );
    },
  );

  test('surfaces server errors', () async {
    final repository = HttpJobHoursRepository(
      client: MockClient(
        (_) async => http.Response(jsonEncode({'error': 'No export'}), 500),
      ),
    );

    expect(
      repository.load(),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'No export',
        ),
      ),
    );
  });
}
