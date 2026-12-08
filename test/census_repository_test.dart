import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laurel_lake_dashboard/repositories/census_repository.dart';

void main() {
  test('loads facility stays and respects the last-modified cutoff', () async {
    final repository = HttpCensusRepository(
      client: MockClient((request) async {
        expect(request.url.path, '/api/facility-census');
        return http.Response(
          jsonEncode({
            'asOfDate': '2026-11-03',
            'facilities': [
              {
                'type': 'AL',
                'dailyCensus': {
                  '2026-11-01': 1,
                  '2026-11-02': 1,
                  '2026-11-03': 1,
                },
                'units': [
                  {
                    'number': '101',
                    'stays': [
                      {
                        'admissionDate': '2026-11-01',
                        'dischargeDate': '2026-11-02',
                        'levelOfCare': 'L1',
                        'payerType': 'PRIV',
                      },
                      {
                        'admissionDate': '2026-11-02',
                        'dischargeDate': null,
                        'levelOfCare': 'L2',
                        'payerType': 'PRIV',
                      },
                    ],
                  },
                ],
              },
            ],
          }),
          200,
        );
      }),
    );
    final data = await repository.loadFacilities();
    final facility = data.facilities.single;
    final unit = facility.units.single;
    expect(unit.staysOn(DateTime(2026, 10, 31)), isEmpty);
    expect(unit.staysOn(DateTime(2026, 11, 1)).single.levelOfCare, 'L1');
    expect(unit.staysOn(DateTime(2026, 11, 2)).single.levelOfCare, 'L2');
    expect(data.occupiedUnits(facility, DateTime(2026, 11, 3)), 1);
    expect(data.occupiedUnits(facility, DateTime(2026, 11, 4)), isNull);
    expect(data.hasData(facility, DateTime(2026, 11, 3)), isTrue);
    expect(data.hasData(facility, DateTime(2026, 11, 4)), isFalse);
    expect(facility.censusOn(DateTime(2026, 11, 2)), 1);
  });

  test('loads census months and answers per-day lookups', () async {
    final repository = HttpCensusRepository(
      client: MockClient((request) async {
        expect(request.url.path, '/api/census');
        return http.Response(
          jsonEncode({
            'months': [
              {
                'year': 2026,
                'month': 10,
                'sourceFile': '20261103044048.json',
                'extractedAt': '2026-11-03T04:40:48',
                'facility': 'Laurel Lake',
                'days': [1, 2, 3],
                'payers': [
                  {
                    'name': 'Private Pay',
                    'code': 'PVT',
                    'type': 'Paid',
                    'daily': [21, 21, 22],
                  },
                ],
                'totalDaily': [70, 69, 67],
              },
            ],
          }),
          200,
        );
      }),
    );

    final data = await repository.load();

    expect(data.totalOn(DateTime(2026, 10, 2)), 69);
    expect(data.payerOn('PVT', DateTime(2026, 10, 3)), 22);
    expect(data.payerOn('XXX', DateTime(2026, 10, 3)), 0);
    expect(data.totalOn(DateTime(2026, 10, 4)), isNull);
    expect(data.totalOn(DateTime(2026, 11, 1)), isNull);
    expect(data.payers.single.name, 'Private Pay');
  });

  test('days after the export date are not reported', () async {
    final repository = HttpCensusRepository(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'months': [
              {
                'year': 2026,
                'month': 11,
                'sourceFile': 'x.json',
                'extractedAt': '2026-11-02T08:00:00',
                'days': [1, 2, 3],
                'payers': [],
                'totalDaily': [60, 61, 0],
              },
            ],
          }),
          200,
        ),
      ),
    );

    final data = await repository.load();

    expect(data.totalOn(DateTime(2026, 11, 2)), 61);
    expect(data.totalOn(DateTime(2026, 11, 3)), isNull);
  });

  test('surfaces server errors', () async {
    final repository = HttpCensusRepository(
      client: MockClient(
        (_) async => http.Response(jsonEncode({'error': 'No export'}), 500),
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
