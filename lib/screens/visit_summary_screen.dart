import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../models/report_model.dart';
import '../shared/widgets/app_card.dart';
import 'report_detail_screen.dart';

/// Unified "Visit Folder" view for a past/completed appointment:
/// shows visit metadata, a combined summary of all physician remarks & Rx
/// prescriptions, and every commented document in chronological order.
class VisitSummaryScreen extends StatelessWidget {
  final Appointment appointment;
  final List<MedicalReport> vaultReports;

  const VisitSummaryScreen({
    super.key,
    required this.appointment,
    required this.vaultReports,
  });

  bool _matchesDoctor(String noteDoctorName, String apptDoctorName) {
    final a = noteDoctorName.trim().toLowerCase().replaceFirst(RegExp(r'^dr\.?\s*'), '');
    final b = apptDoctorName.trim().toLowerCase().replaceFirst(RegExp(r'^dr\.?\s*'), '');
    if (a.isEmpty || b.isEmpty) return false;
    return a == b || a.contains(b) || b.contains(a);
  }

  @override
  Widget build(BuildContext context) {
    // Collect reports that have remarks/Rx from this appointment's doctor, ordered by note timestamp
    final matchedEntries = <({MedicalReport report, List<DoctorNote> notes, String firstNoteAt})>[];

    for (final r in vaultReports) {
      final docNotes = r.doctorNotes
          .where((n) => _matchesDoctor(n.doctorName, appointment.doctorName))
          .toList()
        ..sort((x, y) => x.createdAt.compareTo(y.createdAt));
      if (docNotes.isNotEmpty) {
        matchedEntries.add((
          report: r,
          notes: docNotes,
          firstNoteAt: docNotes.first.createdAt,
        ));
      }
    }

    matchedEntries.sort((a, b) => a.firstNoteAt.compareTo(b.firstNoteAt));

    final allRemarks = <({String reportTitle, DoctorNote note})>[];
    final allRx = <({String reportTitle, DoctorNote note})>[];
    for (final entry in matchedEntries) {
      for (final n in entry.notes) {
        if (n.notes.trim().isNotEmpty) {
          allRemarks.add((reportTitle: entry.report.reportTitle, note: n));
        }
        if (n.prescription.trim().isNotEmpty) {
          allRx.add((reportTitle: entry.report.reportTitle, note: n));
        }
      }
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: const Text("Visit Folder & Summary", style: AppTypography.h3),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Visit Metadata Header
                AppCard(
                  variant: CardVariant.sage,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.folder_special_outlined, color: Colors.white, size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(appointment.doctorName, style: AppTypography.h2),
                                Text(
                                  "${appointment.doctorSpecialty} • ${appointment.hospital}",
                                  style: AppTypography.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: appointment.status == 'Cancelled'
                                  ? AppColors.criticalLight
                                  : AppColors.successLight,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              appointment.status,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: appointment.status == 'Cancelled'
                                    ? AppColors.critical
                                    : AppColors.success,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 22),
                      Wrap(
                        spacing: 16,
                        runSpacing: 6,
                        children: [
                          Text("Date: ${appointment.date}", style: AppTypography.bodyMedium),
                          Text("Time: ${appointment.time}", style: AppTypography.bodyMedium),
                        ],
                      ),
                      if (appointment.reason.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text("Visit Reason: ${appointment.reason}", style: AppTypography.bodySmall),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Combined Prescriptions (Rx) Summary
                AppCard(
                  variant: CardVariant.standard,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.medication_outlined, size: 20, color: AppColors.primary),
                          SizedBox(width: 8),
                          Text("All Prescriptions (Rx) Summary", style: AppTypography.h3),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (allRx.isEmpty)
                        const Text("No prescriptions recorded for this consultation.", style: AppTypography.bodySmall)
                      else
                        ...allRx.asMap().entries.map((e) {
                          final idx = e.key + 1;
                          final item = e.value;
                          return Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceSecondary.withValues(alpha: 0.4),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "$idx. Rx: ${item.note.prescription}",
                                  style: AppTypography.bodyMedium.copyWith(
                                    color: AppColors.primaryDark,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  "From: ${item.reportTitle} • ${item.note.createdAt.split('T').first}",
                                  style: AppTypography.caption,
                                ),
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Combined Remarks Summary
                AppCard(
                  variant: CardVariant.standard,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.notes_rounded, size: 20, color: AppColors.primary),
                          SizedBox(width: 8),
                          Text("Summary of Physician Remarks", style: AppTypography.h3),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (allRemarks.isEmpty)
                        const Text("No physician remarks recorded for this consultation.", style: AppTypography.bodySmall)
                      else
                        ...allRemarks.asMap().entries.map((e) {
                          final idx = e.key + 1;
                          final item = e.value;
                          return Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceSubtle,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text("$idx. ${item.note.notes}", style: AppTypography.body),
                                const SizedBox(height: 4),
                                Text(
                                  "${item.reportTitle} • ${item.note.createdAt.split('T').first}",
                                  style: AppTypography.caption,
                                ),
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Reviewed Documents in Order
                AppCard(
                  variant: CardVariant.standard,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.folder_copy_outlined, size: 20, color: AppColors.primary),
                          const SizedBox(width: 8),
                          Text(
                            "Reviewed Documents (${matchedEntries.length})",
                            style: AppTypography.h3,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (matchedEntries.isEmpty)
                        const Text(
                          "No reports have remarks from this doctor yet. Sync your Vault to fetch updates.",
                          style: AppTypography.bodySmall,
                        )
                      else
                        ...matchedEntries.asMap().entries.map((e) {
                          final order = e.key + 1;
                          final entry = e.value;
                          final r = entry.report;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Material(
                              color: AppColors.surfaceSubtle,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: const BorderSide(color: AppColors.border),
                              ),
                              child: ListTile(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                leading: CircleAvatar(
                                  radius: 16,
                                  backgroundColor: AppColors.primary,
                                  child: Text(
                                    "$order",
                                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                                  ),
                                ),
                                title: Text(r.reportTitle, style: AppTypography.bodyMedium),
                                subtitle: Text(
                                  "${r.reportType} • ${entry.notes.length} remark(s)",
                                  style: AppTypography.caption,
                                ),
                                trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.primary),
                                onTap: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => ReportDetailScreen(report: r),
                                    ),
                                  );
                                },
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
