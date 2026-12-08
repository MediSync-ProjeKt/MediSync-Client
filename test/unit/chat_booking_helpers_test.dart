import 'package:flutter_test/flutter_test.dart';
import 'package:medisync_flutter/models/report_model.dart';
import 'package:medisync_flutter/services/chat_booking_helpers.dart';

void main() {
  group('ChatBookingHelpers', () {
    test('isBookingIntent detects booking requests and ignores cancellations & doctor-recommendation questions', () {
      expect(ChatBookingHelpers.isBookingIntent('I want to book an appointment'), isTrue);
      expect(ChatBookingHelpers.isBookingIntent('Can you schedule a doctor visit?'), isTrue);
      expect(ChatBookingHelpers.isBookingIntent('I want to cancel my appointment'), isFalse);
      expect(ChatBookingHelpers.isBookingIntent('What is my hemoglobin level?'), isFalse);
      expect(ChatBookingHelpers.isBookingIntent('Which specialist doctor should I book an appointment with?'), isFalse);
      expect(ChatBookingHelpers.isBookingIntent('which doctor should i book an appointment with'), isFalse);
      expect(ChatBookingHelpers.isBookingIntent('Who should I visit for my lab report?'), isFalse);
    });

    test('isCancelIntent detects cancellation requests', () {
      expect(ChatBookingHelpers.isCancelIntent('I wish to cancel my appointment'), isTrue);
      expect(ChatBookingHelpers.isCancelIntent('Cancel booking please'), isTrue);
      expect(ChatBookingHelpers.isCancelIntent('Book an appointment'), isFalse);
    });

    test('upcomingDatesForDoctor respects availableDays and skips offDates', () {
      final doc = Doctor(
        id: 'doc_1',
        name: 'Dr. Sarah Jenkins',
        specialty: 'Cardiology',
        qualification: 'MD, FACC',
        hospital: 'Metro Health',
        avatar: '',
        availableDays: ['Mon', 'Wed', 'Fri'],
        availableTime: '09:00 AM - 04:00 PM',
        offDates: ['2026-12-09'], // Wednesday
      );

      // 2026-12-07 is Monday
      final dates = ChatBookingHelpers.upcomingDatesForDoctor(
        doc,
        fromDate: DateTime(2026, 12, 7),
      );

      expect(dates, contains('2026-12-07')); // Mon
      expect(dates, isNot(contains('2026-12-09'))); // Wed offDate skipped
      expect(dates, contains('2026-12-11')); // Fri
      expect(dates.length, 5);
    });

    test('matchDoctorByQuery matches by name or specialty', () {
      final docs = <Doctor>[
        Doctor(id: '1', name: 'Dr. Sarah Jenkins', specialty: 'Cardiology', qualification: 'MD', hospital: 'Metro', avatar: ''),
        Doctor(id: '2', name: 'Dr. Raj Patel', specialty: 'Endocrinology', qualification: 'MD', hospital: 'Metro', avatar: ''),
      ];

      expect(ChatBookingHelpers.matchDoctorByQuery(docs, 'sarah')?.id, '1');
      expect(ChatBookingHelpers.matchDoctorByQuery(docs, 'endocrinology')?.id, '2');
      expect(ChatBookingHelpers.matchDoctorByQuery(docs, 'dermatology'), isNull);
    });

    test('hasSameDayActiveAppointment blocks duplicate active but allows cancelled', () {
      final appts = <Appointment>[
        Appointment(
          id: 'a1',
          doctorId: 'doc_1',
          doctorName: 'Dr. Sarah',
          doctorSpecialty: 'Cardiology',
          hospital: 'Metro',
          patientName: 'Alex',
          patientPhone: '555-0100',
          date: '2026-12-10',
          time: '10:00 AM',
          reason: 'Checkup',
          status: 'Confirmed',
        ),
        Appointment(
          id: 'a2',
          doctorId: 'doc_2',
          doctorName: 'Dr. Raj',
          doctorSpecialty: 'Endocrinology',
          hospital: 'Metro',
          patientName: 'Alex',
          patientPhone: '555-0100',
          date: '2026-12-10',
          time: '11:00 AM',
          reason: 'Follow-up',
          status: 'Cancelled',
        ),
      ];

      expect(
        ChatBookingHelpers.hasSameDayActiveAppointment(appts, 'doc_1', '2026-12-10'),
        isTrue,
      );
      expect(
        ChatBookingHelpers.hasSameDayActiveAppointment(appts, 'doc_2', '2026-12-10'),
        isFalse,
      );
      expect(
        ChatBookingHelpers.hasSameDayActiveAppointment(appts, 'doc_1', '2026-12-11'),
        isFalse,
      );
    });
  });
}
