import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/dashboard_models.dart';

abstract interface class CensusRepository {
  Future<CensusData> load();
  Future<FacilityCensusData> loadFacilities();
}

class HttpCensusRepository implements CensusRepository {
  const HttpCensusRepository({this.client});

  final http.Client? client;

  @override
  Future<FacilityCensusData> loadFacilities() async {
    const configuredBaseUrl = String.fromEnvironment('LABOR_API_BASE_URL');
    final baseUri = configuredBaseUrl.isEmpty
        ? Uri.base
        : Uri.parse(configuredBaseUrl);
    final response = await (client?.get ?? http.get)(
      baseUri.resolve('/api/facility-census'),
    );
    final decoded = jsonDecode(response.body);
    if (response.statusCode != 200) {
      final message = decoded is Map<String, dynamic>
          ? decoded['error']?.toString()
          : null;
      throw StateError(message ?? 'Facility census request failed.');
    }
    if (decoded is! Map<String, dynamic> ||
        decoded['asOfDate'] is! String ||
        decoded['facilities'] is! List) {
      throw const FormatException('Facility census response is invalid.');
    }
    return FacilityCensusData.fromJson(decoded);
  }

  @override
  Future<CensusData> load() async {
    const configuredBaseUrl = String.fromEnvironment('LABOR_API_BASE_URL');
    final baseUri = configuredBaseUrl.isEmpty
        ? Uri.base
        : Uri.parse(configuredBaseUrl);
    final response = await (client?.get ?? http.get)(
      baseUri.resolve('/api/census'),
    );
    final decoded = jsonDecode(response.body);

    if (response.statusCode != 200) {
      final message = decoded is Map<String, dynamic>
          ? decoded['error']?.toString()
          : null;
      throw StateError(message ?? 'Census request failed.');
    }
    if (decoded is! Map<String, dynamic> || decoded['months'] is! List) {
      throw const FormatException('Census response is invalid.');
    }
    return CensusData.fromJson(decoded);
  }
}
