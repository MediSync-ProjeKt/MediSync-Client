part of '../patient_portal_screen.dart';

extension _PatientVaultTab on _PatientPortalScreenState {
  // ------------------ Tab 1: Personal Medical Vault (Medical Profile + Locked Folder) ------------------

  List<MedicalReport> get _filteredVaultReports {
    final query = _vaultSearchCtrl.text.trim().toLowerCase();
    return _vaultReports.where((r) {
      if (_selectedFilterCategory == 'Flagged') {
        final hasFlagged = r.parameters.any((p) => p.status.toLowerCase() != 'normal');
        if (!hasFlagged) return false;
      } else if (_selectedFilterCategory != 'All') {
        if (r.reportType != _selectedFilterCategory) return false;
      }

      if (query.isEmpty) return true;
      final matchesMeta = r.reportTitle.toLowerCase().contains(query) ||
          r.filename.toLowerCase().contains(query) ||
          r.token.toLowerCase().contains(query) ||
          r.reportType.toLowerCase().contains(query);
      final matchesParam = r.parameters.any((p) => p.name.toLowerCase().contains(query));
      return matchesMeta || matchesParam;
    }).toList();
  }

  Widget _buildVaultTab() {
    final filteredReports = _filteredVaultReports;
    final mrn = ApiService.currentUser?.mrn ?? "Assigned on Pairing";

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 92),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Vault Header Card
          AppCard(
            variant: CardVariant.sage,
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
                  child: const Icon(Icons.health_and_safety_outlined, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text("Personal Medical Vault", style: AppTypography.h3),
                      const SizedBox(height: 2),
                      Text(
                        "${_patientNameCtrl.text} • $mrn",
                        style: AppTypography.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border, width: 1),
                  ),
                  child: Text(
                    "${_medicalProfileMetrics.length} Metrics",
                    style: AppTypography.badge.copyWith(color: AppColors.primaryDark),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          if (_isAnalyzing)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  children: [
                    CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2.5),
                    SizedBox(height: 12),
                    Text("Classifying & interpreting medical indicators on-device...", style: AppTypography.bodySmall),
                  ],
                ),
              ),
            ),

          // 1. Synced Interpreted Patient Medical Profile (Accessible Anywhere)
          _buildInterpretedMedicalProfileCard(),
          const SizedBox(height: 16),

          // 2. Real Longitudinal Chart (only if >= 2 real readings exist)
          _buildRealTrendCardIfAvailable(),

          // 3. Locked Documents Folder (Available Documents stored strictly on-device)
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      _isFolderUnlocked ? Icons.folder_open_rounded : Icons.folder_rounded,
                      color: AppColors.primary,
                      size: 24,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text("Available Documents (Locked Folder)", style: AppTypography.h3),
                          Text(
                            _isFolderUnlocked
                                ? "Unlocked on this device • ${_vaultReports.length} document(s)"
                                : "Protected on-device • Unlock to view or upload documents",
                            style: AppTypography.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (_isFolderUnlocked) ...[
                      IconButton(
                        icon: const Icon(Icons.lock_outline_rounded, color: AppColors.textSecondary),
                        tooltip: "Lock Folder",
                        onPressed: () => _refresh(() => _isFolderUnlocked = false),
                      ),
                      const SizedBox(width: 4),
                      Tooltip(
                        message: "Upload Medical Report",
                        child: Material(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: _isAnalyzing ? null : _handleAddDocumentTap,
                            child: const SizedBox(
                              width: 44,
                              height: 44,
                              child: Icon(Icons.add_rounded, color: Colors.white, size: 28),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                if (!_hasFolderPassword)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.enhanced_encryption_outlined, size: 34, color: AppColors.primary),
                        const SizedBox(height: 8),
                        const Text("Set Your Locked Folder Password", style: AppTypography.bodyMedium),
                        const SizedBox(height: 4),
                        const Text(
                          "Your uploaded reports stay on this device inside a password-protected folder.",
                          style: AppTypography.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton.icon(
                          onPressed: _showSetFolderPasswordDialog,
                          icon: const Icon(Icons.lock_person_outlined, size: 18),
                          label: const Text("Set Folder Password"),
                        ),
                      ],
                    ),
                  )
                else if (!_isFolderUnlocked)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.lock_rounded, size: 36, color: AppColors.primaryDark),
                        const SizedBox(height: 8),
                        const Text("Documents Folder is Locked", style: AppTypography.bodyMedium),
                        const SizedBox(height: 4),
                        const Text(
                          "Enter your folder password to view or add on-device medical documents.",
                          style: AppTypography.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            ElevatedButton.icon(
                              onPressed: _showUnlockFolderDialog,
                              icon: const Icon(Icons.lock_open_rounded, size: 18),
                              label: const Text("Unlock Folder"),
                            ),
                            TextButton(
                              onPressed: _showResetFolderPasswordDialog,
                              child: const Text("Forgot Password?"),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                else ...[
                  TextField(
                    controller: _vaultSearchCtrl,
                    decoration: InputDecoration(
                      hintText: "Search documents, biomarkers, or tokens...",
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      suffixIcon: _vaultSearchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              onPressed: () => _vaultSearchCtrl.clear(),
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _filterChip('All'),
                        _filterChip('Flagged'),
                        ..._PatientPortalScreenState._reportCategories.map(_filterChip),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_isLoadingReports)
                    const Center(child: CircularProgressIndicator(color: AppColors.primary))
                  else if (filteredReports.isEmpty)
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _handleAddDocumentTap,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          children: [
                            const Icon(Icons.add_circle_outline_rounded, size: 36, color: AppColors.primary),
                            const SizedBox(height: 8),
                            Text(
                              _vaultReports.isEmpty
                                  ? "No documents yet. Tap + to add a medical report."
                                  : "No documents match your filter.",
                              style: AppTypography.bodySmall,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    ..._buildOrganizedReportList(filteredReports),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInterpretedMedicalProfileCard() {
    final entries = _medicalProfileMetrics.values
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    return AppCard(
      variant: CardVariant.standard,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.analytics_outlined, color: AppColors.primary, size: 22),
              const SizedBox(width: 8),
              const Expanded(
                child: Text("Interpreted Medical Profile", style: AppTypography.h3),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSecondary,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  "Synced Anywhere",
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            "Clinical values interpreted from your uploaded reports (accessible from any device on login).",
            style: AppTypography.bodySmall,
          ),
          if (_medicalProfileClassifications.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _medicalProfileClassifications.entries.map((e) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(
                    "${e.key}: ${e.value}",
                    style: AppTypography.caption.copyWith(fontWeight: FontWeight.w600, color: AppColors.primaryDark),
                  ),
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 14),
          if (entries.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: const Text(
                "No medical profile data yet. Upload your first medical report using + to build your interpreted health profile.",
                style: AppTypography.bodySmall,
                textAlign: TextAlign.center,
              ),
            )
          else
            ...entries.map((m) {
              final status = m['status']?.toString() ?? 'Normal';
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m['name']?.toString() ?? '', style: AppTypography.bodyMedium),
                          const SizedBox(height: 2),
                          Text(
                            "Ref: ${m['reference_range'] ?? 'N/A'} • ${m['category'] ?? ''}",
                            style: AppTypography.caption,
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(m['value']?.toString() ?? '', style: AppTypography.h3),
                        const SizedBox(height: 4),
                        StatusBadge(status: status),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildRealTrendCardIfAvailable() {
    for (final raw in _medicalProfileMetrics.values) {
      final m = Map<String, dynamic>.from(raw as Map);
      final hist = (m['history'] as List<dynamic>? ?? []);
      if (hist.length >= 2) {
        final points = <HealthDataPoint>[];
        for (final h in hist) {
          final hm = Map<String, dynamic>.from(h as Map);
          final valStr = hm['value']?.toString() ?? '';
          final numMatch = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(valStr);
          final numVal = numMatch != null ? double.tryParse(numMatch.group(1)!) : null;
          if (numVal != null) {
            points.add(HealthDataPoint(
              date: hm['date']?.toString() ?? '',
              value: numVal,
              displayValue: valStr,
              isOutOfRange: (hm['status']?.toString().toLowerCase() ?? 'normal') != 'normal',
            ));
          }
        }
        if (points.length >= 2) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: AppCard(
              variant: CardVariant.standard,
              padding: const EdgeInsets.all(20),
              child: HealthTrendChart(
                title: "${m['name']} Trend",
                unit: "",
                minReference: 0,
                maxReference: 999,
                referenceRangeLabel: m['reference_range']?.toString() ?? '',
                points: points,
              ),
            ),
          );
        }
      }
    }
    return const SizedBox.shrink();
  }

  Widget _filterChip(String label) {
    final selected = _selectedFilterCategory == label;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => _refresh(() => _selectedFilterCategory = label),
        selectedColor: AppColors.surfaceSecondary,
        backgroundColor: AppColors.surfaceSubtle,
        checkmarkColor: AppColors.primaryDark,
        side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
        labelStyle: AppTypography.caption.copyWith(
          color: selected ? AppColors.primaryDark : AppColors.textSecondary,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
  }

  List<Widget> _buildOrganizedReportList(List<MedicalReport> reports) {
    if (_selectedFilterCategory == 'All' && _vaultSearchCtrl.text.trim().isEmpty) {
      final Map<String, List<MedicalReport>> grouped = {};
      for (final r in reports) {
        final key = r.reportType.isNotEmpty ? r.reportType : 'Laboratory Pathology';
        grouped.putIfAbsent(key, () => []).add(r);
      }
      final widgets = <Widget>[];
      grouped.forEach((category, items) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 8),
            child: Row(
              children: [
                const Icon(Icons.folder_open_rounded, size: 16, color: AppColors.primary),
                const SizedBox(width: 6),
                Text(
                  "$category (${items.length})",
                  style: AppTypography.sectionHeader.copyWith(color: AppColors.primaryDark),
                ),
              ],
            ),
          ),
        );
        widgets.add(
          ResponsiveTwoColumnGrid(
            children: items.map(_buildReportListTile).toList(),
          ),
        );
      });
      return widgets;
    }

    return [
      ResponsiveTwoColumnGrid(
        children: reports.map(_buildReportListTile).toList(),
      ),
    ];
  }

  Widget _buildReportListTile(MedicalReport r) {
    final isSel = r.id == _selectedReport?.id;
    final flaggedCount = r.parameters.where((p) => p.status.toLowerCase() != 'normal').length;
    final dateLabel = r.createdAt.split('T').first;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: isSel ? AppColors.surfaceSecondary.withValues(alpha: 0.35) : AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isSel ? AppColors.primary : AppColors.border, width: isSel ? 1.5 : 1),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: isSel ? AppColors.primary : AppColors.surfaceSubtle,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(Icons.description_outlined, color: isSel ? Colors.white : AppColors.primary, size: 20),
        ),
        title: Text(r.reportTitle, style: AppTypography.bodyMedium),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text("${r.reportType} • $dateLabel", style: AppTypography.caption),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: flaggedCount > 0 ? AppColors.warningLight : AppColors.successLight,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  flaggedCount > 0 ? "$flaggedCount Flagged" : "All Normal",
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: flaggedCount > 0 ? AppColors.warning : AppColors.success,
                  ),
                ),
              ),
              if (r.doctorNotes.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    "Doctor Rx (${r.doctorNotes.length})",
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryDark,
                    ),
                  ),
                ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSecondary,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  "On-Device",
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.primaryDark),
                ),
              ),
            ],
          ),
        ),
        trailing: const Icon(Icons.open_in_new_rounded, size: 16, color: AppColors.primary),
        onTap: () => _openReportDetail(r),
      ),
    );
  }

}
