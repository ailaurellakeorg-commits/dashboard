import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/dashboard_models.dart';

abstract interface class TimeTrackingRepository {
  Future<TimeTrackingData> load();
}

class HttpTimeTrackingRepository implements TimeTrackingRepository {
  const HttpTimeTrackingRepository({this.client});

  final http.Client? client;

  @override
  Future<TimeTrackingData> load() async {
    const configuredBaseUrl = String.fromEnvironment('LABOR_API_BASE_URL');
    final baseUri = configuredBaseUrl.isEmpty
        ? Uri.base
        : Uri.parse(configuredBaseUrl);
    final response = await (client?.get ?? http.get)(
      baseUri.resolve('/api/time-tracking'),
    );
    final decoded = jsonDecode(response.body);

    if (response.statusCode != 200) {
      final message = decoded is Map<String, dynamic>
          ? decoded['error']?.toString()
          : null;
      throw StateError(message ?? 'Time tracking request failed.');
    }
    if (decoded is! Map<String, dynamic> ||
        decoded['days'] is! List ||
        decoded['periods'] is! List) {
      throw const FormatException('Time tracking response is invalid.');
    }
    List<TimeTrackingSnapshot> parse(String key) => (decoded[key] as List)
        .map(
          (item) => TimeTrackingSnapshot.fromJson(item as Map<String, dynamic>),
        )
        .toList();
    return TimeTrackingData(days: parse('days'), periods: parse('periods'));
  }
}
