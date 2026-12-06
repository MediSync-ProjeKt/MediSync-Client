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
    _BiomarkerRule(
      canonicalName: 'RBC Count',
      aliases: ['rbc', 'red blood cell', 'erythrocytes'],
      unit: 'mil/uL',
      minRef: 4.0,
      maxRef: 5.9,
      refLabel: '4.0 - 5.9 mil/uL',
      explanation: 'Red blood cells carry oxygen from the lungs throughout the body.',
      limitations: 'Hydration status and altitude affect circulating RBC concentration.',
    ),
    _BiomarkerRule(
      canonicalName: 'Hematocrit',
      aliases: ['hematocrit', 'hct', 'pcv'],
      unit: '%',
      minRef: 36.0,
      maxRef: 50.0,
      refLabel: '36.0 - 50.0 %',
      explanation: 'Proportion of whole blood volume composed of red blood cells.',
      limitations: 'Dehydration can falsely elevate hematocrit.',
    ),
    _BiomarkerRule(
      canonicalName: 'Free T4',
      aliases: ['free t4', 'ft4'],
      unit: 'ng/dL',
      minRef: 0.8,
      maxRef: 1.8,
      refLabel: '0.8 - 1.8 ng/dL',
      explanation: 'Unbound thyroxine hormone available for tissue metabolism.',
      limitations: 'Evaluated alongside TSH for complete thyroid context.',
    ),
    _BiomarkerRule(
      canonicalName: 'eGFR',
      aliases: ['egfr', 'estimated gfr', 'glomerular filtration rate'],
      unit: 'mL/min/1.73m2',
      minRef: 90.0,
      maxRef: 150.0,
      refLabel: '>= 90 mL/min/1.73m2',
      explanation: 'Estimated kidney filtration efficiency calculated from creatinine and age.',
      limitations: 'Temporary dehydration or intense exercise before blood draw may shift values.',
    ),
    _BiomarkerRule(
      canonicalName: 'Blood Urea Nitrogen (BUN)',
      aliases: ['bun', 'blood urea nitrogen', 'blood urea'],
      unit: 'mg/dL',
      minRef: 7.0,
      maxRef: 20.0,
      refLabel: '7.0 - 20.0 mg/dL',
      explanation: 'Measures nitrogenous waste from protein metabolism filtered by the kidneys.',
      limitations: 'High-protein intake or dehydration can elevate BUN.',
    ),
    _BiomarkerRule(
      canonicalName: 'Vitamin D (25-OH)',
      aliases: ['vitamin d', '25-oh vitamin d', '25 hydroxy vitamin d'],
      unit: 'ng/mL',
      minRef: 30.0,
      maxRef: 100.0,
      refLabel: '30 - 100 ng/mL',
      explanation: 'Fat-soluble vitamin supporting calcium balance and bone/immune wellness.',
      limitations: 'Shows seasonal variation based on sun exposure.',
    ),
    _BiomarkerRule(
      canonicalName: 'Vitamin B12',
      aliases: ['vitamin b12', 'cobalamin', 'b12'],
      unit: 'pg/mL',
      minRef: 200.0,
      maxRef: 900.0,
      refLabel: '200 - 900 pg/mL',
      explanation: 'Essential nutrient for red blood cell formation and nerve function.',
      limitations: 'Recent supplementation elevates serum B12 transiently.',
    ),
    _BiomarkerRule(
      canonicalName: 'Ferritin',
      aliases: ['ferritin', 'serum ferritin'],
      unit: 'ng/mL',
      minRef: 20.0,
      maxRef: 250.0,
      refLabel: '20 - 250 ng/mL',
      explanation: 'Primary iron-storage protein reflecting body iron reserves.',
      limitations: 'Acts as an acute-phase reactant and can rise temporarily during inflammation.',
    ),
  ];

  /// Extracts readable text locally from TXT or uncompressed text PDFs without dumping raw binary gibberish.
  static String extractTextLocally(Uint8List bytes, String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      return 'Image medical document ($filename, ${(bytes.length / 1024).toStringAsFixed(1)} KB). Connect to MediSync RAG Server with Gemini Vision OCR to extract values.';
    }

    final decoded = utf8.decode(bytes, allowMalformed: true);
    if (lower.endsWith('.pdf')) {
      final isCompressedOrBinaryPdf = decoded.contains('%PDF-') ||
          decoded.contains('/FlateDecode') ||
          decoded.contains('/ASCII85Decode') ||
          decoded.contains('endobj');

      if (isCompressedOrBinaryPdf) {
        // Extract only readable literal strings inside PDF Tj operators if uncompressed text exists
        final literalMatches = RegExp(r'\(([A-Za-z0-9][A-Za-z0-9\s.,:/%+\-]{3,80})\)').allMatches(decoded);
        final pdfMetaNoise = RegExp(
          r'^(anonymous|unspecified|ReportLab|Helvetica|WinAnsiEncoding|PDF|D:\d+|CreationDate|Producer)',
          caseSensitive: false,
        );
        final cleanLines = literalMatches
            .map((m) => m.group(1)!.trim())
            .where((s) => s.length > 3 && !pdfMetaNoise.hasMatch(s) && RegExp(r'[A-Za-z]{2,}').hasMatch(s))
            .take(80)
            .toList();

        if (cleanLines.isNotEmpty) {
          return cleanLines.join('\n');
        }
        return 'Scanned or compressed PDF "$filename" (${(bytes.length / 1024).toStringAsFixed(1)} KB). Upload while connected to the MediSync RAG Server for full PDF & Vision OCR extraction.';
      }
      return decoded.trim();
    }

    return decoded;
  }

  /// Automatically classifies a medical report into a clinical category.
  static String classifyReport(String rawText, String filename, List<ReportParameter> params) {
    final combined = '${filename.toLowerCase()} ${rawText.toLowerCase()}';
    final paramNames = params.map((p) => p.name.toLowerCase()).join(' ');

    if (combined.contains('ecg') ||
        combined.contains('ekg') ||
        combined.contains('echo') ||
        combined.contains('lipid') ||
        combined.contains('cardio') ||
        paramNames.contains('cholesterol') ||
        paramNames.contains('triglycerides')) {
      return 'Cardiology & ECG';
    }
    if (combined.contains('thyroid') ||
        combined.contains('diabetes') ||
        combined.contains('metabolic') ||
        combined.contains('glucose') ||
        paramNames.contains('tsh') ||
        paramNames.contains('hba1c') ||
        paramNames.contains('glucose')) {
      return 'Endocrine & Metabolic';
    }
    if (combined.contains('x-ray') ||
        combined.contains('xray') ||
        combined.contains('mri') ||
        combined.contains('ct scan') ||
        combined.contains('ultrasound') ||
        combined.contains('radiology')) {
      return 'Imaging & Radiology';
    }
    if (combined.contains('prescription') ||
        combined.contains('rx') ||
        combined.contains('discharge') ||
        combined.contains('tablet') ||
        combined.contains('mg daily')) {
      return 'Prescription & Discharge';
    }
    return 'Laboratory Pathology';
  }

  /// Processes a user-selected file 100% locally on-device.
  static MedicalReport processFileOnDevice({
    required Uint8List bytes,
    required String filename,
    required String patientName,
    String reportType = 'Auto-Detect',
  }) {
    final rawText = extractTextLocally(bytes, filename);
    final params = _extractParameters(rawText);
    final classifiedType = (reportType == 'Auto-Detect' || reportType.isEmpty)
        ? classifyReport(rawText, filename, params)
        : reportType;

    final flagged = params.where((p) => p.status != 'Normal').toList();
    final now = DateTime.now().toIso8601String();
    final rand = Random();
    final token = 'TK-${(100000 + rand.nextInt(899999))}';
    final id = 'local_${DateTime.now().millisecondsSinceEpoch}';

    final summary = params.isEmpty
        ? 'Document "$filename" was classified as $classifiedType and stored locally on your device.'
        : 'Processed "$filename" ($classifiedType) locally on-device: detected ${params.length} clinical indicator(s) (${flagged.length} flagged outside standard intervals, ${params.length - flagged.length} within reference range).';

    final observations = <String>[
      'Processed 100% on-device — raw file never left your device.',
      'Classified as: $classifiedType.',
      if (flagged.isNotEmpty)
        '${flagged.length} indicator(s) (${flagged.map((e) => e.name).join(', ')}) fall outside standard reference intervals and merit discussion with your physician.'
      else if (params.isNotEmpty)
        'All detected numeric indicators are within standard reference intervals.',
    ];

    final questions = <String>[
      if (flagged.isNotEmpty)
        'What could explain my ${flagged.first.name} value of ${flagged.first.value}?'
      else
        'Can you review my $classifiedType report ($filename) at my next visit?',
      'Are any follow-up tests recommended based on these results?',
    ];

    return MedicalReport(
      id: id,
      token: token,
      patientName: patientName,
      filename: filename,
      createdAt: now,
      reportType: classifiedType,
      source: 'Processed On-Device (Private)',
      reportTitle: _titleFromFilename(filename, classifiedType),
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
