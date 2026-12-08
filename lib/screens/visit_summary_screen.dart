import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../models/report_model.dart';
import '../services/api_service.dart';
import '../shared/widgets/app_card.dart';
import 'report_detail_screen.dart';

/// Unified "Visit Folder" view for a past/completed appointment:
/// shows visit metadata, a combined summary of all physician remarks & Rx
/// prescriptions for THAT specific visit, and every commented document in order.
class VisitSummaryScreen extends StatefulWidget {
  final Appointment appointment;
  final List<MedicalReport> vaultReports;

  const VisitSummaryScreen({
    super.key,
    required this.appointment,
    required this.vaultReports,
  });

  @override
  State<VisitSummaryScreen> createState() => _VisitSummaryScreenState();
}

class _VisitSummaryScreenState extends State<VisitSummaryScreen> {
  late List<MedicalReport> _reports;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _reports = List<MedicalReport>.from(widget.vaultReports);
    _syncLatestReports();
  }

  Future<void> _syncLatestReports() async {
    final uid = ApiService.currentUser?.uid;
    if (uid == null || uid.isEmpty) return;
    setState(() => _isRefreshing = true);
    final res = await ApiService.getReportsResult(patientUid: uid);
    if (!mounted) return;
    if (res.isOk && res.data != null) {
      final merged = List<MedicalReport>.from(_reports);
      final idxByKey = <String, int>{};
      for (int i = 0; i < merged.length; i++) {
        final r = merged[i];
        idxByKey[r.token.isNotEmpty ? r.token : r.id] = i;
      }
      for (final remote in res.data!) {
        final key = remote.token.isNotEmpty ? remote.token : remote.id;
        final idx = idxByKey[key];
        if (idx == null) {
          idxByKey[key] = merged.length;
          merged.add(remote);
        } else {
          merged[idx] = remote;
        }
      }
      setState(() {
        _reports = merged;
        _isRefreshing = false;
      });
    } else {
      setState(() => _isRefreshing = false);
    }
  }

  bool _matchesDoctor(String noteDoctorName, String apptDoctorName) {
    final a = noteDoctorName.trim().toLowerCase().replaceFirst(RegExp(r'^dr\.?\s*'), '');
    final b = apptDoctorName.trim().toLowerCase().replaceFirst(RegExp(r'^dr\.?\s*'), '');
    if (a.isEmpty || b.isEmpty) return false;
    return a == b || a.contains(b) || b.contains(a);
  }

  bool _noteBelongsToThisVisit(DoctorNote n) {
    if (n.appointmentId.isNotEmpty) {
      return n.appointmentId == widget.appointment.id;
    }
    // Legacy notes without appointmentId: scope to same doctor AND same visit date
    final noteDate = n.createdAt.split('T').first;
    return _matchesDoctor(n.doctorName, widget.appointment.doctorName) &&
        noteDate == widget.appointment.date;
  }

  @override
  Widget build(BuildContext context) {
    final appointment = widget.appointment;
    final matchedEntries = <({MedicalReport report, List<DoctorNote> notes, String firstNoteAt})>[];

    for (final r in _reports) {
      final docNotes = r.doctorNotes.where(_noteBelongsToThisVisit).toList()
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
        actions: [
          if (_isRefreshing)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                ),
              ),
            )
          else
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: "Refresh visit notes & Rx",
              onPressed: _syncLatestReports,
            ),
        ],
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

                // Combined Prescriptions (Rx) Summary for this visit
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
                          Text("Prescriptions (Rx) for This Visit", style: AppTypography.h3),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (allRx.isEmpty)
                        const Text("No prescriptions recorded for this visit.", style: AppTypography.bodySmall)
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

                // Combined Remarks Summary for this visit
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
                          Text("Physician Remarks for This Visit", style: AppTypography.h3),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (allRemarks.isEmpty)
                        const Text("No physician remarks recorded for this visit.", style: AppTypography.bodySmall)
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
                          "No reports have remarks from this visit yet. Tap Refresh above if your doctor just signed.",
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
