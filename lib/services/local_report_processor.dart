import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import '../models/report_model.dart';

class _BiomarkerRule {
  final String canonicalName;
  final List<String> aliases;
  final String unit;
  final double minRef;
  final double maxRef;
  final String refLabel;
  final String explanation;
  final String limitations;

  const _BiomarkerRule({
    required this.canonicalName,
    required this.aliases,
    required this.unit,
    required this.minRef,
    required this.maxRef,
    required this.refLabel,
    required this.explanation,
    required this.limitations,
  });
}

/// 100% On-Device Medical Document Processor.
/// Extracts text, parses clinical biomarkers, and generates educational RAG summaries
/// locally without uploading raw files to any external server or cloud.
class LocalReportProcessor {
  static const List<_BiomarkerRule> _rules = [
    _BiomarkerRule(
      canonicalName: 'Hemoglobin',
      aliases: ['hemoglobin', 'haemoglobin', 'hgb', 'hb'],
      unit: 'g/dL',
      minRef: 12.0,
      maxRef: 17.5,
      refLabel: '12.0 - 17.5 g/dL',
      explanation: 'Hemoglobin is the oxygen-carrying protein in red blood cells.',
      limitations: 'Reference ranges vary by biological sex, hydration, and altitude.',
    ),
    _BiomarkerRule(
      canonicalName: 'WBC Count',
      aliases: ['wbc', 'white blood cell', 'leukocytes', 'total leukocyte'],
      unit: 'K/uL',
      minRef: 4.5,
      maxRef: 11.0,
      refLabel: '4.5 - 11.0 K/uL',
      explanation: 'White blood cells are key components of the immune defense system.',
      limitations: 'Can fluctuate with stress, exercise, or mild transient infections.',
    ),
    _BiomarkerRule(
      canonicalName: 'Platelets',
      aliases: ['platelets', 'platelet count', 'plt'],
      unit: 'K/uL',
      minRef: 150,
      maxRef: 450,
      refLabel: '150 - 450 K/uL',
      explanation: 'Platelets assist in blood clotting and vascular repair.',
      limitations: 'Sample clumping can occasionally affect automated counts.',
    ),
    _BiomarkerRule(
      canonicalName: 'Fasting Blood Glucose',
      aliases: ['fasting glucose', 'fasting blood glucose', 'fbs', 'glucose'],
      unit: 'mg/dL',
      minRef: 70,
      maxRef: 99,
      refLabel: '70 - 99 mg/dL',
      explanation: 'Measures circulating blood sugar after an overnight fast.',
      limitations: 'Requires an 8-12 hour fast; acute stress can elevate readings.',
    ),
    _BiomarkerRule(
      canonicalName: 'HbA1c',
      aliases: ['hba1c', 'a1c', 'glycated hemoglobin'],
      unit: '%',
      minRef: 4.0,
      maxRef: 5.6,
      refLabel: '4.0 - 5.6 %',
      explanation: 'Reflects average blood glucose levels over the preceding 2-3 months.',
      limitations: 'Red blood cell turnover conditions can alter A1c accuracy.',
    ),
    _BiomarkerRule(
      canonicalName: 'Total Cholesterol',
      aliases: ['total cholesterol', 'cholesterol'],
      unit: 'mg/dL',
      minRef: 120,
      maxRef: 199,
      refLabel: '< 200 mg/dL',
      explanation: 'Sum of circulating HDL, LDL, and triglyceride-rich lipoproteins.',
      limitations: 'Should be interpreted alongside HDL, LDL, and overall cardiovascular risk.',
    ),
    _BiomarkerRule(
      canonicalName: 'LDL Cholesterol',
      aliases: ['ldl', 'ldl cholesterol', 'ldl-c'],
      unit: 'mg/dL',
      minRef: 0,
      maxRef: 99,
      refLabel: '< 100 mg/dL',
      explanation: 'Low-density lipoprotein transports cholesterol to peripheral tissues.',
      limitations: 'Calculated LDL may be less accurate when triglycerides are high.',
    ),
    _BiomarkerRule(
      canonicalName: 'HDL Cholesterol',
      aliases: ['hdl', 'hdl cholesterol', 'hdl-c'],
      unit: 'mg/dL',
      minRef: 40,
      maxRef: 100,
      refLabel: '>= 40 mg/dL',
      explanation: 'High-density lipoprotein assists in reverse cholesterol transport.',
      limitations: 'Genetics, exercise, and diet influence baseline HDL.',
    ),
    _BiomarkerRule(
      canonicalName: 'Triglycerides',
      aliases: ['triglycerides', 'tg'],
      unit: 'mg/dL',
      minRef: 0,
      maxRef: 149,
      refLabel: '< 150 mg/dL',
      explanation: 'Circulating lipids used for energy storage and transport.',
      limitations: 'Sensitive to recent meals and alcohol intake.',
    ),
    _BiomarkerRule(
      canonicalName: 'TSH',
      aliases: ['tsh', 'thyroid stimulating hormone'],
      unit: 'mIU/L',
      minRef: 0.4,
      maxRef: 4.0,
      refLabel: '0.4 - 4.0 mIU/L',
      explanation: 'Pituitary hormone regulating thyroid hormone production.',
      limitations: 'Shows diurnal variation and can be affected by biotin supplements.',
    ),
    _BiomarkerRule(
      canonicalName: 'Serum Creatinine',
      aliases: ['creatinine', 'serum creatinine'],
      unit: 'mg/dL',
      minRef: 0.6,
      maxRef: 1.3,
      refLabel: '0.6 - 1.3 mg/dL',
      explanation: 'Waste product filtered by the kidneys; used to estimate kidney filtration.',
      limitations: 'Affected by muscle mass, hydration, and recent high-protein meals.',
    ),
    _BiomarkerRule(
      canonicalName: 'ALT (SGPT)',
      aliases: ['alt', 'sgpt', 'alanine aminotransferase'],
      unit: 'U/L',
      minRef: 7,
      maxRef: 56,
      refLabel: '7 - 56 U/L',
      explanation: 'Enzyme predominantly found in liver cells.',
      limitations: 'Can rise transiently after strenuous exercise or certain medications.',
    ),
    _BiomarkerRule(
      canonicalName: 'AST (SGOT)',
      aliases: ['ast', 'sgot', 'aspartate aminotransferase'],
      unit: 'U/L',
      minRef: 10,
      maxRef: 40,
      refLabel: '10 - 40 U/L',
      explanation: 'Enzyme present in liver, heart, and skeletal muscle.',
      limitations: 'Not liver-specific; muscle exertion can elevate AST.',
    ),
  ];

  /// Extracts readable text locally from TXT or basic PDF/binary streams.
  static String extractTextLocally(Uint8List bytes, String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      return 'Image medical document ($filename, ${(bytes.length / 1024).toStringAsFixed(1)} KB) stored and processed locally on-device.';
    }

    final decoded = utf8.decode(bytes, allowMalformed: true);
    if (lower.endsWith('.pdf')) {
      // Pull readable ASCII sequences from PDF text streams
      final matches = RegExp(r'[A-Za-z0-9][A-Za-z0-9\s.,:/%()\-]{3,}').allMatches(decoded);
      final lines = matches
          .map((m) => m.group(0)!.trim())
          .where((s) => s.length > 3 && !s.startsWith('obj') && !s.startsWith('endobj'))
          .take(120)
          .toList();
      if (lines.isNotEmpty) {
        return lines.join('\n');
      }
      return 'PDF document ($filename, ${(bytes.length / 1024).toStringAsFixed(1)} KB) stored locally on-device.';
    }

    return decoded;
  }

  /// Processes a user-selected file 100% locally on-device.
  static MedicalReport processFileOnDevice({
    required Uint8List bytes,
    required String filename,
    required String patientName,
    required String reportType,
  }) {
    final rawText = extractTextLocally(bytes, filename);
    final params = _extractParameters(rawText);

    final flagged = params.where((p) => p.status != 'Normal').toList();
    final now = DateTime.now().toIso8601String();
    final rand = Random();
    final token = 'TK-${(100000 + rand.nextInt(899999))}';
    final id = 'local_${DateTime.now().millisecondsSinceEpoch}';

    final summary = params.isEmpty
        ? 'Document "$filename" was stored and indexed locally on your device. Open to view the original document and ask the AI assistant about any terms.'
        : 'Processed "$filename" locally on-device: detected ${params.length} clinical indicator(s) (${flagged.length} flagged outside standard intervals, ${params.length - flagged.length} within reference range).';

    final observations = <String>[
      'Processed 100% on-device — raw file never left your device.',
      if (flagged.isNotEmpty)
        '${flagged.length} indicator(s) (${flagged.map((e) => e.name).join(', ')}) fall outside standard reference intervals and merit discussion with your physician.'
      else if (params.isNotEmpty)
        'All detected numeric indicators are within standard reference intervals.',
    ];

    final questions = <String>[
      if (flagged.isNotEmpty)
        'What could explain my ${flagged.first.name} value of ${flagged.first.value}?'
      else
        'Can you review my $reportType report ($filename) at my next visit?',
      'Are any follow-up tests recommended based on these results?',
    ];

    return MedicalReport(
      id: id,
      token: token,
      patientName: patientName,
      filename: filename,
      createdAt: now,
      reportType: reportType,
      source: 'Processed On-Device (Private)',
      reportTitle: _titleFromFilename(filename, reportType),
      summaryOverview: summary,
      disclaimer: 'On-device educational summary only. Does not diagnose diseases. Consult a qualified physician.',
      parameters: params,
      generalObservations: observations,
      questionsForDoctor: questions,
      doctorNotes: const [],
      localBytes: bytes,
      rawText: rawText,
      isOnDeviceOnly: true,
    );
  }

  /// Generates a sample clinical panel 100% locally on-device.
  static MedicalReport generateSampleOnDevice({
    required String sampleType,
    required String patientName,
  }) {
    final sampleMap = <String, Map<String, String>>{
      'cbc': {
        'title': 'Complete Blood Count (CBC)',
        'type': 'Laboratory Pathology',
        'text': 'Hemoglobin: 11.4 g/dL\nWBC Count: 7.2 K/uL\nPlatelets: 245 K/uL',
      },
      'lipid': {
        'title': 'Comprehensive Lipid & Cardio Panel',
        'type': 'Cardiology & ECG',
        'text': 'Total Cholesterol: 218 mg/dL\nLDL Cholesterol: 138 mg/dL\nHDL Cholesterol: 52 mg/dL\nTriglycerides: 140 mg/dL',
      },
      'metabolic': {
        'title': 'Metabolic & Glucose Panel',
        'type': 'Endocrine & Metabolic',
        'text': 'Fasting Blood Glucose: 108 mg/dL\nHbA1c: 5.9 %',
      },
      'thyroid': {
        'title': 'Thyroid Function Profile',
        'type': 'Endocrine & Metabolic',
        'text': 'TSH: 4.8 mIU/L',
      },
      'liver': {
        'title': 'Hepatic Function Panel (LFT)',
        'type': 'Laboratory Pathology',
        'text': 'ALT (SGPT): 32 U/L\nAST (SGOT): 28 U/L',
      },
      'kidney': {
        'title': 'Renal Function Panel (KFT)',
        'type': 'Laboratory Pathology',
        'text': 'Serum Creatinine: 1.05 mg/dL',
      },
    };

    final spec = sampleMap[sampleType] ?? sampleMap['cbc']!;
    final text = spec['text']!;
    final bytes = Uint8List.fromList(utf8.encode(text));
    final report = processFileOnDevice(
      bytes: bytes,
      filename: '${sampleType}_panel_local.txt',
      patientName: patientName,
      reportType: spec['type']!,
    );

    return MedicalReport(
      id: report.id,
      token: report.token,
      patientName: report.patientName,
      filename: report.filename,
      createdAt: report.createdAt,
      reportType: spec['type']!,
      source: 'On-Device Sample Panel',
      reportTitle: spec['title']!,
      summaryOverview: report.summaryOverview,
      disclaimer: report.disclaimer,
      parameters: report.parameters,
      generalObservations: report.generalObservations,
      questionsForDoctor: report.questionsForDoctor,
      doctorNotes: const [],
      localBytes: bytes,
      rawText: text,
      isOnDeviceOnly: true,
    );
  }

  static List<ReportParameter> _extractParameters(String text) {
    final results = <ReportParameter>[];
    final lower = text.toLowerCase();

    for (final rule in _rules) {
      for (final alias in rule.aliases) {
        final escaped = RegExp.escape(alias);
        final pattern = RegExp('$escaped[^0-9\\n]{0,20}(\\d+(?:\\.\\d+)?)', caseSensitive: false);
        final match = pattern.firstMatch(lower);
        if (match != null) {
          final val = double.tryParse(match.group(1) ?? '');
          if (val != null) {
            final status = val < rule.minRef
                ? 'Low'
                : (val > rule.maxRef ? 'High' : 'Normal');
            results.add(ReportParameter(
              name: rule.canonicalName,
              value: '$val ${rule.unit}',
              referenceRange: rule.refLabel,
              status: status,
              explanation: rule.explanation,
              biologicalLimitations: rule.limitations,
            ));
            break;
          }
        }
      }
    }
    return results;
  }

  static String _titleFromFilename(String filename, String reportType) {
    final base = filename.replaceAll(RegExp(r'\.[^.]+$'), '').replaceAll('_', ' ').replaceAll('-', ' ').trim();
    if (base.isEmpty) return reportType;
    return base[0].toUpperCase() + base.substring(1);
  }
}
