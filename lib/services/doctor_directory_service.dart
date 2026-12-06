import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/doctor_directory_model.dart';

/// HTTP client for the separate doctor-directory feature.
///
/// This service intentionally does not modify or depend on the existing
/// ApiService. The caller supplies the authenticated session token because
/// the current User model does not retain the token returned at login.
class DoctorDirectoryService {
  DoctorDirectoryService({
    required this.baseUrl,
    required this.sessionToken,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String baseUrl;
  final String sessionToken;
  final http.Client _client;

  Uri _uri(String path, [Map<String, String>? queryParameters]) {
    final normalizedBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse('$normalizedBase$path').replace(
      queryParameters: queryParameters == null || queryParameters.isEmpty
          ? null
          : queryParameters,
    );
  }

  Map<String, String> get _headers => {
        'Accept': 'application/json',
        'Authorization': 'Bearer $sessionToken',
      };

  Map<String, dynamic> _decodeObject(http.Response response) {
    final dynamic decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) return decoded;
    throw const FormatException('The directory server returned an invalid response.');
  }

  /// Searches the directory. An empty query is intentionally not submitted
  /// as a broad listing; the backend returns an empty result set in that case.
  Future<List<DoctorDirectoryProfile>> searchDoctors({
    required String query,
    String? specialty,
    String? hospitalId,
  }) async {
    final trimmedQuery = query.trim();
    final trimmedSpecialty = specialty?.trim() ?? '';
    final trimmedHospitalId = hospitalId?.trim() ?? '';

    if (trimmedQuery.isEmpty &&
      trimmedSpecialty.isEmpty &&
      trimmedHospitalId.isEmpty) {
    return const [];
    }

    final parameters = <String, String>{'q': trimmedQuery};

    if (trimmedSpecialty.isNotEmpty) {
      parameters['specialty'] = trimmedSpecialty; 
    }

    if (trimmedHospitalId.isNotEmpty) {
      parameters['hospital_id'] = trimmedHospitalId;
    }

    final response = await _client.get(
      _uri('/api/doctor-directory/search', parameters),
      headers: _headers,
    );
    if (response.statusCode != 200) {
      throw _directoryError(response);
    }

    final data = _decodeObject(response);
    final results = data['results'];
    if (results is! List) return const [];

    return results
        .whereType<Map>()
        .map((item) => DoctorDirectoryProfile.fromJson(
              Map<String, dynamic>.from(item),
            ))
        .toList(growable: false);
  }

  /// Loads available specialty names without loading the doctor directory.
  Future<List<String>> getSpecialties() async {
    final response = await _client.get(
      _uri('/api/doctor-directory/specialties'),
      headers: _headers,
    );
    if (response.statusCode != 200) {
      throw _directoryError(response);
    }

    final data = _decodeObject(response);
    final values = data['specialties'];
    if (values is! List) return const [];
    return values.map((value) => value.toString()).toList(growable: false);
  }

  /// Loads one profile by its stable doctor ID.
  Future<DoctorDirectoryProfile> getDoctor(String doctorId) async {
    if (doctorId.trim().isEmpty) {
      throw ArgumentError.value(doctorId, 'doctorId', 'Doctor ID cannot be empty.');
    }

    final response = await _client.get(
      _uri('/api/doctor-directory/${Uri.encodeComponent(doctorId)}'),
      headers: _headers,
    );
    if (response.statusCode != 200) {
      throw _directoryError(response);
    }

    final data = _decodeObject(response);
    final doctor = data['doctor'];
    if (doctor is! Map) {
      throw const FormatException('The directory response did not contain a doctor profile.');
    }
    return DoctorDirectoryProfile.fromJson(
      Map<String, dynamic>.from(doctor),
    );
  }

  Exception _directoryError(http.Response response) {
    String message = 'Doctor directory request failed (${response.statusCode}).';
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['detail'] != null) {
        message = decoded['detail'].toString();
      }
    } catch (_) {
      // Keep the status-based message if the server response is not JSON.
    }
    return Exception(message);
  }

  /// Close the underlying HTTP client when this service is no longer needed.
  void close() => _client.close();
}
