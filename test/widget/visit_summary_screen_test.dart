import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medisync_flutter/models/report_model.dart';
import 'package:medisync_flutter/screens/visit_summary_screen.dart';

void main() {
  testWidgets('VisitSummaryScreen aggregates remarks, Rx, and ordered documents for a visit',
      (WidgetTester tester) async {
    final appt = Appointment(
      id: 'apt_1',
      doctorId: 'doc_1',
      doctorName: 'Dr. Sarah Jenkins',
      doctorSpecialty: 'Cardiology',
      hospital: 'Metro Health',
      patientName: 'Alex',
      patientPhone: '555-0100',
      date: '2026-12-09',
      time: '10:00 AM',
      reason: 'Chest tightness',
      status: 'Completed',
    );

    final reports = <MedicalReport>[
      MedicalReport(
        id: 'r1',
        token: 'TK-1',
        patientName: 'Alex',
        filename: 'lipid.pdf',
        reportTitle: 'Lipid Panel',
        createdAt: '2026-12-08',
        summaryOverview: 'Lipid summary',
        parameters: const [],
        generalObservations: const [],
        questionsForDoctor: const [],
        disclaimer: 'Educational only',
        doctorNotes: [
          DoctorNote(
            id: 'n1',
            doctorName: 'Dr. Sarah Jenkins',
            notes: 'LDL slightly elevated; adjust diet.',
            prescription: 'Atorvastatin 10mg nightly',
            appointmentId: 'apt_1',
            createdAt: '2026-12-09T10:20:00',
          ),
          DoctorNote(
            id: 'n_other_visit',
            doctorName: 'Dr. Sarah Jenkins',
            notes: 'Old visit remark should not appear',
            prescription: 'Old Visit Rx 5mg',
            appointmentId: 'apt_old',
            createdAt: '2026-11-01T10:20:00',
          ),
        ],
      ),
      MedicalReport(
        id: 'r2',
        token: 'TK-2',
        patientName: 'Alex',
        filename: 'cbc.pdf',
        reportTitle: 'CBC Report',
        createdAt: '2026-12-07',
        summaryOverview: 'CBC summary',
        parameters: const [],
        generalObservations: const [],
        questionsForDoctor: const [],
        disclaimer: 'Educational only',
        doctorNotes: [
          DoctorNote(
            id: 'n2',
            doctorName: 'Dr. Sarah Jenkins',
            notes: 'Hemoglobin borderline low.',
            prescription: 'Ferrous sulfate 325mg daily',
            appointmentId: 'apt_1',
            createdAt: '2026-12-09T10:10:00',
          ),
        ],
      ),
      MedicalReport(
        id: 'r3',
        token: 'TK-3',
        patientName: 'Alex',
        filename: 'other.pdf',
        reportTitle: 'Unrelated Derm Report',
        createdAt: '2026-12-01',
        summaryOverview: 'Derm summary',
        parameters: const [],
        generalObservations: const [],
        questionsForDoctor: const [],
        disclaimer: 'Educational only',
        doctorNotes: [
          DoctorNote(
            id: 'n3',
            doctorName: 'Dr. Other',
            notes: 'Should not appear here',
            prescription: 'Topical cream',
            createdAt: '2026-12-02T09:00:00',
          ),
        ],
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: VisitSummaryScreen(appointment: appt, vaultReports: reports),
      ),
    );

    expect(find.text('Visit Folder & Summary'), findsOneWidget);
    expect(find.text('Dr. Sarah Jenkins'), findsOneWidget);
    expect(find.textContaining('Ferrous sulfate 325mg daily'), findsOneWidget);
    expect(find.textContaining('Atorvastatin 10mg nightly'), findsOneWidget);
    expect(find.text('Reviewed Documents (2)'), findsOneWidget);
    expect(find.text('CBC Report'), findsOneWidget);
    expect(find.text('Lipid Panel'), findsOneWidget);
    expect(find.text('Unrelated Derm Report'), findsNothing);
    expect(find.textContaining('Old Visit Rx 5mg'), findsNothing);
    expect(find.textContaining('Old visit remark should not appear'), findsNothing);
  });
}
