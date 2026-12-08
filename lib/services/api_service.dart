import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../models/report_model.dart';
import 'api_result.dart';

class ApiService {
  // Override at build/run time with: --dart-define=API_URL=http://127.0.0.1:8000
  // Defaults to the live Render backend URL.
  static String baseUrl = const String.fromEnvironment(
    'API_URL',
    defaultValue: 'https://medisync-server.onrender.com',
  );

  // Active authenticated session
  static User? currentUser;
  static String? authToken;
  static void Function()? onUnauthorized;

  static Map<String, String> _authHeaders({bool jsonContent = true}) {
    final headers = <String, String>{};
    if (jsonContent) {
      headers['Content-Type'] = 'application/json';
    }
    if (authToken != null && authToken!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $authToken';
    }
    return headers;
  }

  static Future<http.Response> _getWithRetry(
    Uri uri, {
    Duration timeout = const Duration(seconds: 18),
    int retries = 1,
  }) async {
    int attempt = 0;
    while (true) {
      try {
        final res = await http.get(uri, headers: _authHeaders(jsonContent: false)).timeout(timeout);
        if ((res.statusCode == 502 || res.statusCode == 503) && attempt < retries) {
          attempt++;
          await Future.delayed(const Duration(milliseconds: 500));
          continue;
        }
        if (res.statusCode == 401 && authToken != null) {
          onUnauthorized?.call();
        }
        return res;
      } catch (e) {
        if (attempt < retries) {
          attempt++;
          await Future.delayed(const Duration(milliseconds: 500));
          continue;
        }
        rethrow;
      }
    }
  }

  // ------------------ Layer 0: Authentication ------------------

  static Future<Map<String, dynamic>> loginWithResult(String email, String password, {String? role}) async {
    try {
      final res = await http
          .post(
            Uri.parse("$baseUrl/api/auth/login"),
            headers: {"Content-Type": "application/json"},
            body: json.encode({"email": email, "password": password, "role": role}),
          )
          .timeout(const Duration(seconds: 35));
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        if (data['success'] == true && data['user'] != null) {
          currentUser = User.fromJson(data['user']);
          authToken = (data['access_token'] ?? data['token'])?.toString();
          return {"user": currentUser, "token": authToken, "error": null};
        }
      }
      if (res.statusCode == 401) {
        return {"user": null, "error": "Invalid email or password for this portal."};
      }
      return {"user": null, "error": "Authentication failed (HTTP ${res.statusCode})."};
    } catch (e) {
      return {"user": null, "error": "Cannot reach MediSync server. If hosted on Render free tier, it may be waking up — please retry in a few seconds."};
    }
  }

  static Future<User?> login(String email, String password, {String? role}) async {
    final res = await loginWithResult(email, password, role: role);
    return res['user'] as User?;
  }

  static Future<User?> register({
    required String email,
    required String password,
    required String name,
    required String role,
    String? phone,
    String? specialty,
  }) async {
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/api/auth/register"),
        headers: {"Content-Type": "application/json"},
        body: json.encode({
          "email": email,
          "password": password,
          "name": name,
          "role": role,
          "phone": phone,
          "specialty": specialty,
        }),
      );
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        if (data['success'] == true && data['user'] != null) {
          currentUser = User.fromJson(data['user']);
          authToken = (data['access_token'] ?? data['token'])?.toString();
          return currentUser;
        }
      }
    } catch (e) {
      // Fallback
    }
    return null;
  }

  // ------------------ Layer 1: Centralized Medical Vault & AI ------------------

  static Future<ApiResult<List<MedicalReport>>> getReportsResult({
    String? patientName,
    String? patientUid,
    String? reportType,
  }) async {
    try {
      String url = "$baseUrl/api/reports";
      List<String> queryParams = [];
      final effectiveUid = patientUid ?? currentUser?.uid;
      if (effectiveUid != null && effectiveUid.isNotEmpty) {
        queryParams.add("patient_uid=${Uri.encodeComponent(effectiveUid)}");
      }
      if (patientName != null && patientName.isNotEmpty) {
        queryParams.add("patient_name=${Uri.encodeComponent(patientName)}");
      }
      if (reportType != null && reportType.isNotEmpty) {
        queryParams.add("report_type=${Uri.encodeComponent(reportType)}");
      }
      if (queryParams.isNotEmpty) {
        url += "?${queryParams.join('&')}";
      }

      final res = await _getWithRetry(Uri.parse(url));
      if (res.statusCode == 200) {
        final List<dynamic> list = json.decode(res.body);
        return ApiResult.ok(list.map((item) => MedicalReport.fromJson(item)).toList());
      }
      return ApiResult.err("Failed to load reports (HTTP ${res.statusCode})", statusCode: res.statusCode);
    } catch (e) {
      return const ApiResult.err("Unable to reach server to load reports.");
    }
  }

  static Future<List<MedicalReport>> getReports({String? patientName, String? patientUid, String? reportType}) async {
    final res = await getReportsResult(patientName: patientName, patientUid: patientUid, reportType: reportType);
    return res.data ?? [];
  }

  static Future<MedicalReport?> loadSampleReport(String sampleType, {String patientName = "Sarah Connor", String source = "Clinical Sample Demonstration"}) async {
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/api/sample-report?sample_type=$sampleType&patient_name=${Uri.encodeComponent(patientName)}&source=${Uri.encodeComponent(source)}"),
      );
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        if (data['success'] == true && data['record'] != null) {
          return MedicalReport.fromJson(data['record']);
        }
      }
    } catch (e) {
      // Fallback
    }
    return null;
  }

  static Future<MedicalReport?> uploadReportBytes(Uint8List bytes, String filename, String patientName, {String? patientUid, String reportType = "Laboratory Pathology"}) async {
    try {
      var request = http.MultipartRequest("POST", Uri.parse("$baseUrl/api/analyze-report"));
      if (authToken != null && authToken!.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $authToken';
      }
      request.fields['patient_name'] = patientName;
      final effectiveUid = patientUid ?? currentUser?.uid;
      if (effectiveUid != null && effectiveUid.isNotEmpty) {
        request.fields['patient_uid'] = effectiveUid;
      }
      request.fields['report_type'] = reportType;
      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: filename,
        ),
      );

      var streamedResponse = await request.send();
      var response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true && data['record'] != null) {
          return MedicalReport.fromJson(data['record']);
        }
      }
    } catch (e) {
      // Fallback
    }
    return null;
  }

  static Future<MedicalReport?> getReportByToken(String token) async {
    try {
      final res = await http.get(Uri.parse("$baseUrl/api/reports/$token"));
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        return MedicalReport.fromJson(data);
      }
    } catch (e) {
      // Fallback
    }
    return null;
  }

  static Future<bool> deleteReport(String reportId) async {
    try {
      final res = await http.delete(
        Uri.parse("$baseUrl/api/reports/$reportId"),
        headers: _authHeaders(jsonContent: false),
      );
      return res.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  static Future<Map<String, dynamic>?> sendChatMessage({
    required String message,
    String? reportId,
    String? patientName,
    List<Map<String, String>> history = const [],
  }) async {
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/api/chat"),
        headers: {"Content-Type": "application/json"},
        body: json.encode({
          "message": message,
          "report_id": reportId,
          if (patientName != null && patientName.trim().isNotEmpty) "patient_name": patientName.trim(),
          "history": history,
        }),
      );
      if (res.statusCode == 200) {
        return json.decode(res.body);
      }
    } catch (e) {
      // Fallback
    }
    return null;
  }

  static Future<Map<String, dynamic>?> getAgentStatus() async {
    try {
      final res = await http.get(Uri.parse("$baseUrl/api/agent-status"));
      if (res.statusCode == 200) {
        return json.decode(res.body);
      }
    } catch (e) {
      // Fallback
    }
    return null;
  }

  static Future<Map<String, dynamic>?> askVoiceQuery(String queryText, {String? reportId}) async {
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/api/voice/query"),
        headers: {"Content-Type": "application/json"},
        body: json.encode({"query_text": queryText, "report_id": reportId}),
      );
      if (res.statusCode == 200) {
        return json.decode(res.body);
      }
    } catch (e) {
      // Fallback
    }
    return null;
  }

  // ------------------ Layer 2: Patient-Doctor Ecosystem & Pairing ------------------

  static Future<List<Doctor>> getDoctors() async {
    try {
      final res = await http.get(Uri.parse("$baseUrl/api/doctors"));
      if (res.statusCode == 200) {
        final List<dynamic> list = json.decode(res.body);
        return list.map((d) => Doctor.fromJson(d)).toList();
      }
    } catch (e) {
      // Fallback
    }
    return [];
  }

  static Future<bool> updateDoctorSchedule(String docId, {required List<String> availableDays, String? availableTime, List<String>? offDates}) async {
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/api/doctors/$docId/schedule"),
        headers: _authHeaders(),
        body: json.encode({
          "available_days": availableDays,
          "available_time": availableTime,
          "off_dates": offDates ?? [],
        }),
      );
      return res.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  static Future<Map<String, dynamic>?> getDoctorSlots(String docId, String date) async {
    try {
      final res = await http.get(
        Uri.parse("$baseUrl/api/doctors/$docId/slots?date=${Uri.encodeComponent(date)}"),
      );
      if (res.statusCode == 200) {
        return json.decode(res.body) as Map<String, dynamic>;
      }
    } catch (e) {
      // Fallback
    }
    return null;
  }

  static Future<List<Pairing>> getPairings({String? doctorId, String? patientName, String? patientUid}) async {
    try {
      String url = "$baseUrl/api/pairings";
      List<String> q = [];
      if (doctorId != null) q.add("doctor_id=$doctorId");
      final effectiveUid = patientUid ?? (doctorId == null ? currentUser?.uid : null);
      if (effectiveUid != null && effectiveUid.isNotEmpty) {
        q.add("patient_uid=${Uri.encodeComponent(effectiveUid)}");
      }
      if (patientName != null) q.add("patient_name=${Uri.encodeComponent(patientName)}");
      if (q.isNotEmpty) url += "?${q.join('&')}";

      final res = await _getWithRetry(Uri.parse(url));
      if (res.statusCode == 200) {
        final List<dynamic> list = json.decode(res.body);
        return list.map((p) => Pairing.fromJson(p)).toList();
      }
    } catch (e) {
      // Fallback
    }
    return [];
  }

  static Future<Pairing?> createPairing({required String patientName, String? patientUid, required String doctorId, String? notes}) async {
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/api/pairings"),
        headers: _authHeaders(),
        body: json.encode({
          "patient_name": patientName,
          "patient_uid": patientUid ?? currentUser?.uid,
          "doctor_id": doctorId,
          "notes": notes,
        }),
      );
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        if (data['success'] == true && data['pairing'] != null) {
          return Pairing.fromJson(data['pairing']);
        }
      }
    } catch (e) {
      // Fallback
    }
    return null;
  }

  static Future<Map<String, dynamic>> bookAppointment({
    required String patientName,
    String? patientUid,
    required String patientPhone,
    required String doctorId,
    required String date,
    required String time,
    required String reason,
    String? hospitalId,
    String? reportToken,
  }) async {
    try {
      final res = await http
          .post(
            Uri.parse("$baseUrl/api/appointments"),
            headers: _authHeaders(),
            body: json.encode({
              "patient_name": patientName,
              "patient_uid": patientUid ?? currentUser?.uid,
              "patient_phone": patientPhone,
              "doctor_id": doctorId,
              "date": date,
              "time": time,
              "reason": reason,
              "hospital_id": hospitalId,
              "report_token": reportToken,
            }),
          )
          .timeout(const Duration(seconds: 30));
      if (res.statusCode == 200) {
        return {"success": true};
      }
      final err = json.decode(res.body);
      return {"success": false, "detail": err['detail']?.toString() ?? "Slot unavailable"};
    } catch (e) {
      return {"success": false, "detail": "Unable to reach server"};
    }
  }

  static Future<ApiResult<List<Appointment>>> getAppointmentsResult({
    String? doctorId,
    String? patientName,
    String? patientUid,
    String? hospitalId,
  }) async {
    try {
      String url = "$baseUrl/api/appointments";
      List<String> q = [];
      if (doctorId != null) q.add("doctor_id=$doctorId");
      final effectiveUid = patientUid ?? (doctorId == null ? currentUser?.uid : null);
      if (effectiveUid != null && effectiveUid.isNotEmpty) {
        q.add("patient_uid=${Uri.encodeComponent(effectiveUid)}");
      }
      if (patientName != null) q.add("patient_name=${Uri.encodeComponent(patientName)}");
      if (hospitalId != null) q.add("hospital_id=$hospitalId");
      if (q.isNotEmpty) url += "?${q.join('&')}";

      final res = await _getWithRetry(Uri.parse(url), timeout: const Duration(seconds: 20));
      if (res.statusCode == 200) {
        final List<dynamic> list = json.decode(res.body);
        return ApiResult.ok(list.map((a) => Appointment.fromJson(a)).toList());
      }
      return ApiResult.err("Failed to load appointments (HTTP ${res.statusCode})", statusCode: res.statusCode);
    } catch (e) {
      return const ApiResult.err("Unable to reach server. Tap retry to refresh appointments.");
    }
  }

  static Future<List<Appointment>?> getAppointmentsOrNull({String? doctorId, String? patientName, String? patientUid, String? hospitalId}) async {
    final res = await getAppointmentsResult(
      doctorId: doctorId,
      patientName: patientName,
      patientUid: patientUid,
      hospitalId: hospitalId,
    );
    return res.data;
  }

  static Future<List<Appointment>> getAppointments({String? doctorId, String? patientName, String? patientUid, String? hospitalId}) async {
    return (await getAppointmentsOrNull(doctorId: doctorId, patientName: patientName, patientUid: patientUid, hospitalId: hospitalId)) ?? [];
  }

  static Future<bool> updateAppointmentStatus(String apptId, String status) async {
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/api/appointments/$apptId/status"),
        headers: _authHeaders(),
        body: json.encode({"status": status}),
      );
      return res.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  static Future<ApiResult<Map<String, dynamic>>> createAppointmentShareToken(String apptId) async {
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/api/appointments/$apptId/share-token"),
        headers: _authHeaders(),
      );
      if (res.statusCode == 200) {
        return ApiResult.ok(json.decode(res.body) as Map<String, dynamic>);
      }
      final err = json.decode(res.body);
      return ApiResult.err(err['detail']?.toString() ?? "Unable to create share pass", statusCode: res.statusCode);
    } catch (e) {
      return const ApiResult.err("Unable to reach server to generate share pass.");
    }
  }

  static Future<ApiResult<Map<String, dynamic>>> createReportShareToken(String reportId) async {
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/api/reports/$reportId/share-token"),
        headers: _authHeaders(),
      );
      if (res.statusCode == 200) {
        return ApiResult.ok(json.decode(res.body) as Map<String, dynamic>);
      }
      final err = json.decode(res.body);
      return ApiResult.err(err['detail']?.toString() ?? "Unable to create report share token", statusCode: res.statusCode);
    } catch (e) {
      return const ApiResult.err("Unable to reach server to share this report.");
    }
  }

  static Future<ApiResult<Map<String, dynamic>>> redeemShareToken(String tokenOrQrPayload) async {
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/api/share/redeem"),
        headers: _authHeaders(),
        body: json.encode({"token": tokenOrQrPayload.trim()}),
      );
      if (res.statusCode == 200) {
        return ApiResult.ok(json.decode(res.body) as Map<String, dynamic>);
      }
      final err = json.decode(res.body);
      return ApiResult.err(err['detail']?.toString() ?? "Invalid or unauthorized pass", statusCode: res.statusCode);
    } catch (e) {
      return const ApiResult.err("Unable to reach server to redeem pass.");
    }
  }

  static Future<bool> addDoctorNotes(String reportId, String doctorName, String notes, {String? prescription, String? appointmentId}) async {
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/api/reports/$reportId/notes"),
        headers: _authHeaders(),
        body: json.encode({
          "doctor_name": doctorName,
          "notes": notes,
          "prescription": prescription ?? "",
          "appointment_id": appointmentId ?? "",
        }),
      );
      return res.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  // ------------------ Layer 3: Hospital Administration Client ------------------

  static Future<List<Hospital>> getHospitals() async {
    try {
      final res = await http.get(Uri.parse("$baseUrl/api/hospitals"));
      if (res.statusCode == 200) {
        final List<dynamic> list = json.decode(res.body);
        return list.map((h) => Hospital.fromJson(h)).toList();
      }
    } catch (e) {
      // Fallback
    }
    return [];
  }

  static Future<List<HospitalPairing>> getHospitalPairings({String? patientName, String? patientUid}) async {
    try {
      String url = "$baseUrl/api/hospital-pairings";
      final q = <String>[];
      final effectiveUid = patientUid ?? currentUser?.uid;
      if (effectiveUid != null && effectiveUid.isNotEmpty) {
        q.add("patient_uid=${Uri.encodeComponent(effectiveUid)}");
      }
      if (patientName != null) q.add("patient_name=${Uri.encodeComponent(patientName)}");
      if (q.isNotEmpty) url += "?${q.join('&')}";
      final res = await _getWithRetry(Uri.parse(url));
      if (res.statusCode == 200) {
        final List<dynamic> list = json.decode(res.body);
        return list.map((hp) => HospitalPairing.fromJson(hp)).toList();
      }
    } catch (e) {
      // Fallback
    }
    return [];
  }

  static Future<HospitalPairing?> pairWithHospital(String hospitalId, String patientName, {String? patientUid}) async {
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/api/hospitals/$hospitalId/pair"),
        headers: _authHeaders(),
        body: json.encode({
          "patient_name": patientName,
          "patient_uid": patientUid ?? currentUser?.uid,
        }),
      );
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        if (data['success'] == true && data['pairing'] != null) {
          return HospitalPairing.fromJson(data['pairing']);
        }
      }
    } catch (e) {
      // Fallback
    }
    return null;
  }

  static Future<bool> deliverHospitalReport({
    required String hospitalId,
    required String patientName,
    required String sampleType,
    String? clinicalNotes,
  }) async {
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/api/hospitals/$hospitalId/reports/deliver"),
        headers: {"Content-Type": "application/json"},
        body: json.encode({
          "patient_name": patientName,
          "sample_type": sampleType,
          "clinical_notes": clinicalNotes,
        }),
      );
      return res.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  static Future<Map<String, dynamic>?> getHospitalAnalytics(String hospitalId) async {
    try {
      final res = await http.get(Uri.parse("$baseUrl/api/hospitals/$hospitalId/analytics"));
      if (res.statusCode == 200) {
        return json.decode(res.body);
      }
    } catch (e) {
      // Fallback
    }
    return null;
  }

  // ------------------ Knowledge Base, Profile & Health ------------------

  static Future<Map<String, dynamic>?> getKnowledgeBase() async {
    try {
      final res = await http.get(Uri.parse("$baseUrl/api/knowledge-base"));
      if (res.statusCode == 200) {
        return json.decode(res.body) as Map<String, dynamic>;
      }
    } catch (e) {
      // Fallback
    }
    return null;
  }

  static Future<User?> updateProfile({
    required String uid,
    String? name,
    String? phone,
    String? specialty,
  }) async {
    try {
      final res = await http.put(
        Uri.parse("$baseUrl/api/auth/profile"),
        headers: _authHeaders(),
        body: json.encode({
          "uid": uid,
          "name": name,
          "phone": phone,
          "specialty": specialty,
        }),
      );
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        if (data['success'] == true && data['user'] != null) {
          currentUser = User.fromJson(data['user']);
          authToken = (data['access_token'] ?? data['token'])?.toString();
          return currentUser;
        }
      }
    } catch (e) {
      // Fallback
    }
    return null;
  }

  static Future<String?> changePassword({
    required String uid,
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/api/auth/change-password"),
        headers: _authHeaders(),
        body: json.encode({
          "uid": uid,
          "current_password": currentPassword,
          "new_password": newPassword,
        }),
      );
      if (res.statusCode == 200) {
        return null; // null means success
      }
      final err = json.decode(res.body);
      return err['detail']?.toString() ?? "Password update failed";
    } catch (e) {
      return "Unable to reach server";
    }
  }

  static Future<Map<String, dynamic>?> checkHealth() async {
    try {
      final res = await http.get(Uri.parse("$baseUrl/health")).timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        return json.decode(res.body) as Map<String, dynamic>;
      }
    } catch (e) {
      // Offline or cold start
    }
    return null;
  }

  static Future<bool> verifyAccountPassword(String email, String password) async {
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/api/auth/login"),
        headers: {"Content-Type": "application/json"},
        body: json.encode({"email": email, "password": password}),
      );
      return res.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  static Future<Map<String, dynamic>?> getMedicalProfile(String uid) async {
    try {
      final res = await _getWithRetry(Uri.parse("$baseUrl/api/patients/$uid/medical-profile"));
      if (res.statusCode == 200) {
        return json.decode(res.body) as Map<String, dynamic>;
      }
    } catch (e) {
      // Fallback
    }
    return null;
  }

  static Future<Map<String, dynamic>?> syncMedicalProfile({
    required String uid,
    required String patientName,
    required String reportType,
    required List<ReportParameter> parameters,
    String? recordedAt,
  }) async {
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/api/patients/$uid/medical-profile"),
        headers: _authHeaders(),
        body: json.encode({
          "patient_name": patientName,
          "report_type": reportType,
          "recorded_at": recordedAt,
          "parameters": parameters
              .map((p) => {
                    "name": p.name,
                    "value": p.value,
                    "reference_range": p.referenceRange,
                    "status": p.status,
                    "explanation": p.explanation,
                  })
              .toList(),
        }),
      );
      if (res.statusCode == 200) {
        final data = json.decode(res.body) as Map<String, dynamic>;
        return data['profile'] as Map<String, dynamic>?;
      }
    } catch (e) {
      // Fallback
    }
    return null;
  }
}
