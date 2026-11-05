import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/dashboard_models.dart';

abstract interface class JobHoursRepository {
  Future<JobHoursData> load();
}

class HttpJobHoursRepository implements JobHoursRepository {
  const HttpJobHoursRepository({this.client});

  final http.Client? client;

  @override
  Future<JobHoursData> load() async {
    const configuredBaseUrl = String.fromEnvironment('LABOR_API_BASE_URL');
    final baseUri = configuredBaseUrl.isEmpty
        ? Uri.base
        : Uri.parse(configuredBaseUrl);
    final response = await (client?.get ?? http.get)(
      baseUri.resolve('/api/job-hours'),
    );
    final decoded = jsonDecode(response.body);

    if (response.statusCode != 200) {
      final message = decoded is Map<String, dynamic>
          ? decoded['error']?.toString()
          : null;
      throw StateError(message ?? 'Job Hours request failed.');
    }
    if (decoded is! Map<String, dynamic> ||
        decoded['days'] is! List ||
        decoded['periods'] is! List) {
      throw const FormatException('Job Hours response is invalid.');
    }
    return JobHoursData.fromJson(decoded);
  }
}
