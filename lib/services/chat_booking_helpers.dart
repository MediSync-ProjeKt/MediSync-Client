import '../models/report_model.dart';

/// Pure helpers for conversational appointment booking & cancellation in the AI Assistant.
abstract class ChatBookingHelpers {
  static bool isBookingIntent(String input) {
    final lower = input.trim().toLowerCase();
    // Do not intercept specialist-recommendation questions ("Which doctor should I book/visit?")
    final isRecommendationQuestion = lower.contains('which doctor') ||
        lower.contains('which specialist') ||
        lower.contains('what doctor') ||
        lower.contains('what specialist') ||
        lower.contains('who should') ||
        lower.contains('recommend') ||
        lower.contains('suggest') ||
        lower.contains('should i book') ||
        lower.contains('should i visit') ||
        lower.contains('should i see');
    if (isRecommendationQuestion) return false;

    final hasBookVerb = lower.contains('book') ||
        lower.contains('schedule') ||
        lower.contains('make an appointment') ||
        lower.contains('reserve');
    final hasApptNoun = lower.contains('appointment') ||
        lower.contains('visit') ||
        lower.contains('consultation') ||
        lower.contains('doctor');
    return hasBookVerb && hasApptNoun && !lower.contains('cancel');
  }

  static bool isCancelIntent(String input) {
    final lower = input.trim().toLowerCase();
    return lower.contains('cancel') &&
        (lower.contains('appointment') ||
            lower.contains('visit') ||
            lower.contains('booking') ||
            lower.contains('my '));
  }

  static List<String> upcomingDatesForDoctor(Doctor doc, {DateTime? fromDate}) {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final dates = <String>[];
    final now = fromDate ?? DateTime.now();
    for (int i = 0; i < 21 && dates.length < 5; i++) {
      final d = now.add(Duration(days: i));
      final wd = weekdays[d.weekday - 1];
      final iso =
          "${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}";
      if (doc.availableDays.contains(wd) && !doc.offDates.contains(iso)) {
        dates.add(iso);
      }
    }
    if (dates.isEmpty) {
      dates.add(
        "${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}",
      );
    }
    return dates;
  }

  static Doctor? matchDoctorByQuery(List<Doctor> doctors, String query) {
    final lower = query.trim().toLowerCase();
    if (lower.isEmpty) return null;
    for (final d in doctors) {
      if (d.name.toLowerCase().contains(lower) ||
          d.specialty.toLowerCase().contains(lower)) {
        return d;
      }
    }
    return null;
  }

  static bool hasSameDayActiveAppointment(
    List<Appointment> appointments,
    String doctorId,
    String dateIso,
  ) {
    return appointments.any(
      (a) => a.doctorId == doctorId && a.date == dateIso && a.status != 'Cancelled',
    );
  }
}
