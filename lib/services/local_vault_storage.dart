import 'dart:convert';
import '../models/report_model.dart';
import 'local_kv.dart';

/// Persists on-device medical documents and Locked Folder passwords locally per user.
/// Raw documents never leave the device.
class LocalVaultStorage {
  static String _docsKey(String uid) => 'medisync_local_docs_$uid';
  static String _lockKey(String uid) => 'medisync_folder_pwd_$uid';

  static Future<bool> hasFolderPassword(String uid) async {
    final pwd = await LocalKv.getString(_lockKey(uid));
    return pwd != null && pwd.isNotEmpty;
  }

  static Future<void> setFolderPassword(String uid, String password) async {
    await LocalKv.setString(_lockKey(uid), password);
  }

  static Future<bool> verifyFolderPassword(String uid, String input) async {
    final saved = await LocalKv.getString(_lockKey(uid));
    return saved != null && saved == input;
  }

  static Future<List<MedicalReport>> loadReports(String uid) async {
    final raw = await LocalKv.getString(_docsKey(uid));
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = json.decode(raw) as List<dynamic>;
      return list.map((item) {
        final m = Map<String, dynamic>.from(item as Map);
        final bytesB64 = m['local_bytes_b64'] as String?;
        final params = (m['parameters'] as List<dynamic>? ?? [])
            .map((p) => ReportParameter.fromJson(Map<String, dynamic>.from(p as Map)))
            .toList();
        return MedicalReport(
          id: m['id'] ?? '',
          token: m['token'] ?? '',
          patientName: m['patient_name'] ?? '',
          filename: m['filename'] ?? '',
          createdAt: m['created_at'] ?? '',
          reportType: m['report_type'] ?? 'Laboratory Pathology',
          source: m['source'] ?? 'Processed On-Device (Private)',
          reportTitle: m['report_title'] ?? 'Medical Report',
          summaryOverview: m['summary_overview'] ?? '',
          disclaimer: m['disclaimer'] ?? '',
          parameters: params,
          generalObservations: (m['general_observations'] as List<dynamic>? ?? []).map((e) => e.toString()).toList(),
          questionsForDoctor: (m['questions_for_doctor'] as List<dynamic>? ?? []).map((e) => e.toString()).toList(),
          doctorNotes: const [],
          localBytes: bytesB64 != null ? base64Decode(bytesB64) : null,
          rawText: m['raw_text']?.toString(),
          isOnDeviceOnly: true,
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveReports(String uid, List<MedicalReport> reports) async {
    final serialized = reports.where((r) => r.isOnDeviceOnly).map((r) {
      // Store up to 1.5MB inline bytes per file in local preferences
      String? b64;
      if (r.localBytes != null && r.localBytes!.length <= 1500000) {
        b64 = base64Encode(r.localBytes!);
      }
      return {
        'id': r.id,
        'token': r.token,
        'patient_name': r.patientName,
        'filename': r.filename,
        'created_at': r.createdAt,
        'report_type': r.reportType,
        'source': r.source,
        'report_title': r.reportTitle,
        'summary_overview': r.summaryOverview,
        'disclaimer': r.disclaimer,
        'parameters': r.parameters
            .map((p) => {
                  'name': p.name,
                  'value': p.value,
                  'reference_range': p.referenceRange,
                  'status': p.status,
                  'explanation': p.explanation,
                  'biological_limitations': p.biologicalLimitations,
                })
            .toList(),
        'general_observations': r.generalObservations,
        'questions_for_doctor': r.questionsForDoctor,
        'raw_text': r.rawText,
        'local_bytes_b64': b64,
      };
    }).toList();
    await LocalKv.setString(_docsKey(uid), json.encode(serialized));
  }
}
