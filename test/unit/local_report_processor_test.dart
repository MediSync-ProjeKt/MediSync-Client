import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:medisync_flutter/services/local_report_processor.dart';

void main() {
  group('LocalReportProcessor', () {
    test('extracts biomarkers and classifies pathology report on device', () {
      const sampleText = '''
COMPLETE BLOOD COUNT (CBC)
Hemoglobin: 10.8 g/dL
WBC Count: 7.2 K/uL
Platelets: 240 K/uL
''';
      final bytes = Uint8List.fromList(utf8.encode(sampleText));
      final report = LocalReportProcessor.processFileOnDevice(
        bytes: bytes,
        filename: 'cbc_lab_report.txt',
        patientName: 'Alex Mercer',
      );

      expect(report.patientName, 'Alex Mercer');
      expect(report.parameters.length, greaterThanOrEqualTo(3));

      final hgb = report.parameters.firstWhere((p) => p.name == 'Hemoglobin');
      expect(hgb.value, '10.8 g/dL');
      expect(hgb.status, 'Low');

      final wbc = report.parameters.firstWhere((p) => p.name == 'WBC Count');
      expect(wbc.status, 'Normal');
    });
  });
}
