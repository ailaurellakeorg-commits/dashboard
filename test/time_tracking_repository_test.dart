import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laurel_lake_dashboard/repositories/time_tracking_repository.dart';

void main() {
  test('loads the newest snapshot of every report day', () async {
    final repository = HttpTimeTrackingRepository(
      client: MockClient((request) async {
        expect(request.url.path, '/api/time-tracking');
        return http.Response(
          jsonEncode({
            'days': [
              {
                'sourceFile': 'yesterday_261030_at_20261031223519.xml',
                'reportDate': '2026-10-30',
                'exportedAt': '2026-10-31T22:35:19',
                'payCodes': ['RG1', 'OT1'],
                'totals': {
                  'byPayCode': {'RG1': 10, 'OT1': 1.5},
                  'totalHours': 11.5,
                },
                'entries': [
                  {
                    'employeeCode': '1',
                    'name': 'Avery Brooks',
                    'hours': {'RG1': 8, 'OT1': 1.5},
                    'totalHours': 9.5,
                  },
                ],
              },
            ],
            'periods': [
              {
                'sourceFile': 'previous_period_from_261018_to_261031_at_20261103043955.xml',
                'startDate': '2026-10-18',
                'endDate': '2026-10-31',
                'exportedAt': '2026-11-03T04:39:55',
                'payCodes': ['RG1'],
                'totals': {
                  'byPayCode': {'RG1': 20},
                  'totalHours': 20,
                },
                'entries': [],
              },
            ],
          }),
          200,
        );
      }),
    );

    final data = await repository.load();
    final days = data.days;

    expect(data.periods.single.reportDate, DateTime(2026, 10, 18));
    expect(data.periods.single.endDate, DateTime(2026, 10, 31));
    expect(days.single.reportDate, DateTime(2026, 10, 30));
    expect(days.single.endDate, DateTime(2026, 10, 30));
    expect(days.single.totalHours, 11.5);
    expect(days.single.overtimeHours, 1.5);
    expect(days.single.employeesWithHours, 1);
    expect(days.single.entries.single.hours['RG1'], 8);
  });

  test('surfaces server errors', () async {
    final repository = HttpTimeTrackingRepository(
      client: MockClient(
        (_) async => http.Response(jsonEncode({'error': 'No export'}), 404),
      ),
    );

    expect(
      repository.load(),
      throwsA(
        isA<StateError>().having((e) => e.message, 'message', 'No export'),
      ),
    );
  });
}
