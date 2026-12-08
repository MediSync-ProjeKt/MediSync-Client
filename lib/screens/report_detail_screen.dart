import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../models/report_model.dart';
import '../services/api_service.dart';
import '../shared/widgets/app_card.dart';
import '../shared/widgets/clinical_disclaimer.dart';
import '../shared/widgets/metric_tile.dart';
import '../shared/widgets/share_qr_dialog.dart';

class ReportDetailScreen extends StatelessWidget {
  final MedicalReport report;
  final VoidCallback? onArchive;
  final ValueChanged<String>? onAskAi;

  const ReportDetailScreen({
    super.key,
    required this.report,
    this.onArchive,
    this.onAskAi,
  });

  bool get _isImage {
    final lower = report.filename.toLowerCase();
    return lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.jpeg');
  }

  @override
  Widget build(BuildContext context) {
    final flaggedParams = report.parameters.where((p) => p.status.toLowerCase() != 'normal').toList();
    final normalParams = report.parameters.where((p) => p.status.toLowerCase() == 'normal').toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Text(report.reportTitle, style: AppTypography.h3, overflow: TextOverflow.ellipsis),
        actions: [
          if (onArchive != null)
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded, color: AppColors.textSecondary),
              tooltip: 'Remove from Vault',
              onPressed: () {
                onArchive!();
                Navigator.pop(context);
              },
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Privacy & Local Processing Banner
                AppCard(
                  variant: CardVariant.sage,
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_user_outlined, color: AppColors.primaryDark, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          report.isOnDeviceOnly
                              ? "Processed & stored locally on-device (${report.filename}). Never uploaded to cloud."
                              : "${report.source} • ${report.filename}",
                          style: AppTypography.caption.copyWith(
                            color: AppColors.primaryDark,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const ClinicalDisclaimerBanner(),
                const SizedBox(height: 16),

                // Original Document Preview (Image or Extracted Text)
                if (_isImage && report.localBytes != null) ...[
                  AppCard(
                    variant: CardVariant.standard,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text("Uploaded Document Preview", style: AppTypography.sectionHeader),
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.memory(
                            report.localBytes!,
                            fit: BoxFit.contain,
                            width: double.infinity,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ] else if (report.rawText != null && report.rawText!.trim().isNotEmpty) ...[
                  AppCard(
                    variant: CardVariant.standard,
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.article_outlined, size: 18, color: AppColors.primary),
                            const SizedBox(width: 8),
                            Text(
                              report.isOnDeviceOnly ? "Document Content (On-Device)" : "Extracted Document Content",
                              style: AppTypography.sectionHeader,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSubtle,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: SelectableText(
                            report.rawText!,
                            style: AppTypography.caption.copyWith(fontFamily: 'monospace', height: 1.45),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Summary & Biomarkers
                AppCard(
                  variant: CardVariant.standard,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSecondary,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          report.reportType,
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.primaryDark),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(report.reportTitle, style: AppTypography.h2),
                      const SizedBox(height: 4),
                      Text("Recorded ${report.createdAt.split('T').first}", style: AppTypography.caption),
                      const SizedBox(height: 12),
                      Text(report.summaryOverview, style: AppTypography.body),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          _statPill("Indicators", "${report.parameters.length}", AppColors.surfaceSubtle, AppColors.textPrimary),
                          const SizedBox(width: 8),
                          _statPill(
                            "Flagged",
                            "${flaggedParams.length}",
                            flaggedParams.isNotEmpty ? AppColors.warningLight : AppColors.surfaceSubtle,
                            flaggedParams.isNotEmpty ? AppColors.warning : AppColors.textSecondary,
                          ),
                          const SizedBox(width: 8),
                          _statPill("Normal", "${normalParams.length}", AppColors.successLight, AppColors.success),
                        ],
                      ),
                      if (flaggedParams.isNotEmpty) ...[
                        const Divider(height: 28),
                        Text(
                          "Flagged / Out-of-Range Indicators (${flaggedParams.length})",
                          style: AppTypography.sectionHeader.copyWith(color: AppColors.warning),
                        ),
                        const SizedBox(height: 10),
                        ...flaggedParams.map((p) => MetricTile(parameter: p)),
                      ],
                      if (normalParams.isNotEmpty) ...[
                        const Divider(height: 28),
                        Text(
                          "Within Reference Range (${normalParams.length})",
                          style: AppTypography.sectionHeader,
                        ),
                        const SizedBox(height: 10),
                        ...normalParams.map((p) => MetricTile(parameter: p)),
                      ],
                      if (report.generalObservations.isNotEmpty) ...[
                        const Divider(height: 28),
                        const Text("RAG & Clinical Observations", style: AppTypography.sectionHeader),
                        const SizedBox(height: 8),
                        ...report.generalObservations.map((obs) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text("• ", style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.primary)),
                                  Expanded(child: Text(obs, style: AppTypography.bodySmall)),
                                ],
                              ),
                            )),
                      ],
                      if (report.questionsForDoctor.isNotEmpty) ...[
                        const Divider(height: 28),
                        const Text("Suggested Questions for Your Doctor", style: AppTypography.sectionHeader),
                        const SizedBox(height: 8),
                        ...report.questionsForDoctor.map((q) => Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceSubtle,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Row(
                                children: [
                                  Expanded(child: Text(q, style: AppTypography.bodySmall)),
                                  if (onAskAi != null)
                                    TextButton(
                                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                      onPressed: () {
                                        Navigator.pop(context);
                                        onAskAi!(q);
                                      },
                                      child: const Text("Ask AI", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                    ),
                                ],
                              ),
                            )),
                      ],
                      if (report.doctorNotes.isNotEmpty) ...[
                        const Divider(height: 28),
                        const Text("Attending Physician Notes & Prescriptions", style: AppTypography.sectionHeader),
                        const SizedBox(height: 10),
                        ...report.doctorNotes.map((n) => Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceSecondary.withValues(alpha: 0.3),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(n.doctorName, style: AppTypography.bodyMedium.copyWith(color: AppColors.primaryDark)),
                                      Text(n.createdAt.split('T').first, style: AppTypography.caption),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(n.notes, style: AppTypography.bodySmall),
                                  if (n.prescription.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: AppColors.surface,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: AppColors.border),
                                      ),
                                      child: Text("Rx: ${n.prescription}", style: AppTypography.caption.copyWith(fontWeight: FontWeight.w600)),
                                    ),
                                  ],
                                ],
                              ),
                            )),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Share This Report (Generates real-time 15-min single-report JWT & QR)
                AppCard(
                  variant: CardVariant.tonal,
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.qr_code_2_rounded, color: Colors.white, size: 22),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text("Share This Report", style: AppTypography.h3),
                            SizedBox(height: 2),
                            Text(
                              "Generate a real-time 15-minute QR & JWT pass for any doctor to view only this report.",
                              style: AppTypography.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      ElevatedButton.icon(
                        icon: const Icon(Icons.share_rounded, size: 16),
                        label: const Text("Share This Report"),
                        onPressed: () async {
                          final res = await ApiService.createReportShareToken(report.id);
                          if (!context.mounted) return;
                          if (!res.isOk || res.data == null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(res.error ?? "Unable to generate share pass"),
                                backgroundColor: AppColors.critical,
                              ),
                            );
                            return;
                          }
                          final token = res.data!['share_token']?.toString() ?? '';
                          final payload = res.data!['qr_payload']?.toString() ?? token;
                          await showShareQrDialog(
                            context,
                            title: "Share This Report",
                            subtitle: "Valid for 15 minutes • Grants access to this report & patient name only",
                            qrPayload: payload,
                            shareToken: token,
                          );
                        },
                      ),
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

  Widget _statPill(String label, String value, Color bg, Color fg) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppTypography.caption.copyWith(fontSize: 10), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text(value, style: AppTypography.h3.copyWith(color: fg)),
          ],
        ),
      ),
    );
  }
}
