import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../services/api_service.dart';
import '../shared/widgets/app_card.dart';
import '../shared/widgets/clinical_disclaimer.dart';

class KnowledgeBaseScreen extends StatefulWidget {
  const KnowledgeBaseScreen({super.key});

  @override
  State<KnowledgeBaseScreen> createState() => _KnowledgeBaseScreenState();
}

class _KnowledgeBaseScreenState extends State<KnowledgeBaseScreen> {
  final _searchCtrl = TextEditingController();
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic> _panels = {};
  Map<String, dynamic> _parameters = {};
  List<dynamic> _rangeLimitations = [];
  List<dynamic> _authoritativeRefs = [];
  bool _isOfflineFallback = false;
  String _selectedPanel = 'all';

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() => setState(() {}));
    _loadKb();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadKb() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final kb = await ApiService.getKnowledgeBase();
    if (!mounted) return;
    if (kb != null && (kb['parameters'] as Map?)?.isNotEmpty == true) {
      setState(() {
        _panels = Map<String, dynamic>.from(kb['panels'] ?? {});
        _parameters = Map<String, dynamic>.from(kb['parameters'] ?? {});
        _rangeLimitations = List<dynamic>.from(kb['reference_range_limitations'] ?? []);
        _authoritativeRefs = List<dynamic>.from(kb['authoritative_references'] ?? []);
        _isOfflineFallback = false;
        _isLoading = false;
      });
    } else {
      final fallback = _offlineFallbackKb();
      setState(() {
        _panels = Map<String, dynamic>.from(fallback['panels'] ?? {});
        _parameters = Map<String, dynamic>.from(fallback['parameters'] ?? {});
        _rangeLimitations = List<dynamic>.from(fallback['reference_range_limitations'] ?? []);
        _authoritativeRefs = List<dynamic>.from(fallback['authoritative_references'] ?? []);
        _isOfflineFallback = true;
        _error = null;
        _isLoading = false;
      });
    }
  }

  Map<String, dynamic> _offlineFallbackKb() {
    return {
      "panels": {
        "cbc": {"name": "Complete Blood Count (CBC)", "clinical_overview": "Evaluates erythrocytes (oxygen transport), leukocytes (immune defense), and platelets (clotting).", "reference_source": "ADLM / WHO Hematology Criteria"},
        "thyroid": {"name": "Thyroid Function Panel", "clinical_overview": "Assesses pituitary-thyroid feedback (TSH) and circulating Free T4/T3 hormones.", "reference_source": "American Thyroid Association (ATA)"},
        "liver": {"name": "Liver Function Tests (LFT)", "clinical_overview": "Measures hepatic enzymes, bilirubin, and serum proteins reflecting liver health.", "reference_source": "AASLD Clinical Laboratory Standards"},
        "kidney": {"name": "Kidney Function Tests (KFT)", "clinical_overview": "Monitors glomerular filtration (eGFR), creatinine clearance, urea, and electrolytes.", "reference_source": "NKF KDOQI / KDIGO Guidelines"},
        "metabolic_lipid": {"name": "Metabolic & Lipid Panel", "clinical_overview": "Evaluates glycemic balance (glucose, HbA1c) and cardiovascular lipid fractions.", "reference_source": "ADA / ACC Clinical Standards"},
      },
      "parameters": {
        "hemoglobin": {"canonical_name": "Hemoglobin", "aliases": ["hb", "hgb"], "panel": "cbc", "unit": "g/dL", "standard_reference_interval": "12.0 - 17.5 g/dL", "clinical_definition": "Oxygen-carrying protein in red blood cells.", "elevation_interpretation": "Can reflect dehydration or adaptive erythrocytosis.", "decrease_interpretation": "Indicates lower oxygen-carrying capacity.", "biological_limitations": "Fluctuates with hydration status and biological sex."},
        "wbc_count": {"canonical_name": "WBC Count", "aliases": ["wbc", "leukocytes"], "panel": "cbc", "unit": "x10^3/µL", "standard_reference_interval": "4.5 - 11.0 x10^3/µL", "clinical_definition": "Immune defense white blood cells.", "elevation_interpretation": "Often reflects acute immune reactivity or stress.", "decrease_interpretation": "Transiently shifts with viral responses.", "biological_limitations": "Circadian variation and recent exercise raise counts."},
        "platelets": {"canonical_name": "Platelets", "aliases": ["plt", "thrombocytes"], "panel": "cbc", "unit": "x10^3/µL", "standard_reference_interval": "150 - 450 x10^3/µL", "clinical_definition": "Cellular fragments mediating blood clotting.", "biological_limitations": "Sample clumping can yield falsely lower counts."},
        "tsh": {"canonical_name": "TSH", "aliases": ["thyroid stimulating hormone"], "panel": "thyroid", "unit": "µIU/mL", "standard_reference_interval": "0.40 - 4.50 µIU/mL", "clinical_definition": "Pituitary hormone regulating thyroid hormone synthesis.", "biological_limitations": "Shows circadian rhythm; high-dose biotin supplements interfere with assays."},
        "alt": {"canonical_name": "ALT (SGPT)", "aliases": ["alt", "sgpt"], "panel": "liver", "unit": "U/L", "standard_reference_interval": "7 - 35 U/L", "clinical_definition": "Enzyme predominantly localized in liver cells.", "biological_limitations": "Vigorous exercise can transiently raise enzyme readings."},
        "creatinine": {"canonical_name": "Serum Creatinine", "aliases": ["creatinine"], "panel": "kidney", "unit": "mg/dL", "standard_reference_interval": "0.60 - 1.30 mg/dL", "clinical_definition": "Metabolic waste filtered by the kidneys.", "biological_limitations": "Influenced by muscle mass, hydration, and high-protein meals."},
        "egfr": {"canonical_name": "eGFR", "aliases": ["glomerular filtration rate"], "panel": "kidney", "unit": "mL/min/1.73m²", "standard_reference_interval": ">= 90 mL/min/1.73m²", "clinical_definition": "Calculated estimate of renal filtration capacity.", "biological_limitations": "Acute dehydration lowers calculated eGFR transiently."},
        "fasting_glucose": {"canonical_name": "Fasting Blood Glucose", "aliases": ["glucose", "fbs"], "panel": "metabolic_lipid", "unit": "mg/dL", "standard_reference_interval": "70 - 99 mg/dL", "clinical_definition": "Circulating blood sugar after an 8-12 hour fast.", "biological_limitations": "Recent food, stress, or illness significantly alters readings."},
        "hba1c": {"canonical_name": "HbA1c", "aliases": ["a1c", "glycated hemoglobin"], "panel": "metabolic_lipid", "unit": "%", "standard_reference_interval": "4.0 - 5.6 %", "clinical_definition": "Average blood glucose exposure over the past 2-3 months.", "biological_limitations": "Conditions altering red cell turnover affect accuracy."},
        "ldl": {"canonical_name": "LDL Cholesterol", "aliases": ["ldl", "ldl-c"], "panel": "metabolic_lipid", "unit": "mg/dL", "standard_reference_interval": "< 100 mg/dL", "clinical_definition": "Low-density lipoprotein transporting cholesterol to tissues.", "biological_limitations": "Calculated values require fasting triglycerides."},
      },
      "reference_range_limitations": [
        {"title": "95% Population Distribution", "explanation": "Reference intervals reflect the central 95% of healthy individuals; ~5% of healthy people fall slightly outside."},
        {"title": "Pre-Analytical Variables", "explanation": "Fasting duration, hydration, exercise, circadian timing, and supplements like biotin affect results."},
      ],
      "authoritative_references": [
        {"organization": "ADLM", "resource": "Association for Diagnostics & Laboratory Medicine Reference Standards"},
        {"organization": "NKF / ATA / ADA", "resource": "Clinical Practice Guidelines for Renal, Thyroid & Metabolic Biomarkers"},
      ],
    };
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchCtrl.text.trim().toLowerCase();

    final filteredParams = _parameters.entries.where((entry) {
      final p = Map<String, dynamic>.from(entry.value as Map);
      if (_selectedPanel != 'all' && p['panel'] != _selectedPanel) {
        return false;
      }
      if (query.isEmpty) return true;
      final name = (p['canonical_name'] ?? entry.key).toString().toLowerCase();
      final aliases = (p['aliases'] as List<dynamic>? ?? []).join(' ').toLowerCase();
      final desc = (p['clinical_definition'] ?? p['clinical_significance'] ?? p['description'] ?? '').toString().toLowerCase();
      return name.contains(query) || aliases.contains(query) || desc.contains(query);
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                  child: const Icon(Icons.menu_book_rounded, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("Medical Knowledge Base", style: AppTypography.h3),
                      SizedBox(height: 2),
                      Text(
                        "ADLM, Tietz, WHO & ATA Clinical Reference Standards",
                        style: AppTypography.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.refresh_rounded, color: AppColors.primaryDark),
                  tooltip: "Refresh Knowledge Base",
                  onPressed: _loadKb,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const ClinicalDisclaimerBanner(),
          const SizedBox(height: 16),
          TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: "Search biomarkers (e.g. Hemoglobin, TSH, Creatinine)...",
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () => _searchCtrl.clear(),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          if (_panels.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _panelChip('all', 'All Panels'),
                  ..._panels.entries.map((e) {
                    final panelMap = Map<String, dynamic>.from(e.value as Map);
                    return _panelChip(e.key, panelMap['name']?.toString() ?? e.key.toUpperCase());
                  }),
                ],
              ),
            ),
          const SizedBox(height: 16),
          if (_isLoading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            )
          else if (_error != null)
            AppCard(
              variant: CardVariant.standard,
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  const Icon(Icons.cloud_off_rounded, size: 32, color: AppColors.warning),
                  const SizedBox(height: 10),
                  Text(_error!, style: AppTypography.bodySmall, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: _loadKb,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text("Retry Connection"),
                  ),
                ],
              ),
            )
          else ...[
            if (_selectedPanel != 'all' && _panels.containsKey(_selectedPanel))
              _buildPanelOverviewCard(Map<String, dynamic>.from(_panels[_selectedPanel] as Map)),
            if (filteredParams.isEmpty)
              AppCard(
                variant: CardVariant.standard,
                padding: const EdgeInsets.all(24),
                child: const Text(
                  "No clinical indicators match your search.",
                  style: AppTypography.bodySmall,
                  textAlign: TextAlign.center,
                ),
              )
            else
              ...filteredParams.map((entry) {
                final p = Map<String, dynamic>.from(entry.value as Map);
                return _buildParameterCard(p);
              }),
            if (_isOfflineFallback)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  "Showing core offline Knowledge Base while server sync is unavailable. Tap Refresh for all biomarkers.",
                  style: AppTypography.caption.copyWith(color: AppColors.warning),
                  textAlign: TextAlign.center,
                ),
              ),
            if (_rangeLimitations.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text("Reference Range Principles & Limitations", style: AppTypography.sectionHeader),
              const SizedBox(height: 8),
              ..._rangeLimitations.map((item) {
                final m = Map<String, dynamic>.from(item as Map);
                return AppCard(
                  variant: CardVariant.tonal,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m['title']?.toString() ?? '', style: AppTypography.bodyMedium),
                      const SizedBox(height: 4),
                      Text(m['explanation']?.toString() ?? '', style: AppTypography.caption),
                    ],
                  ),
                );
              }),
            ],
            if (_authoritativeRefs.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text("Authoritative Clinical Sources", style: AppTypography.sectionHeader),
              const SizedBox(height: 8),
              ..._authoritativeRefs.map((item) {
                final m = Map<String, dynamic>.from(item as Map);
                return AppCard(
                  variant: CardVariant.standard,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    "${m['organization'] ?? 'Clinical Standard'}: ${m['resource'] ?? m['title'] ?? ''}",
                    style: AppTypography.caption,
                  ),
                );
              }),
            ],
          ],
        ],
      ),
    );
  }

  Widget _panelChip(String key, String label) {
    final selected = _selectedPanel == key;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => setState(() => _selectedPanel = key),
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

  Widget _buildPanelOverviewCard(Map<String, dynamic> panel) {
    return AppCard(
      variant: CardVariant.tonal,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(panel['name']?.toString() ?? '', style: AppTypography.h3),
          const SizedBox(height: 6),
          Text(panel['clinical_overview']?.toString() ?? '', style: AppTypography.bodySmall),
          if (panel['reference_source'] != null) ...[
            const SizedBox(height: 10),
            Text(
              "Source: ${panel['reference_source']}",
              style: AppTypography.caption.copyWith(color: AppColors.primaryDark, fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildParameterCard(Map<String, dynamic> p) {
    final name = p['canonical_name']?.toString() ?? 'Biomarker';
    final ref = p['standard_reference_interval']?.toString() ?? 'Varies by lab';
    final unit = p['unit']?.toString() ?? '';
    final significance = (p['clinical_definition'] ?? p['clinical_significance'] ?? p['description'] ?? '').toString();
    final elevated = (p['elevation_interpretation'] ?? '').toString();
    final decreased = (p['decrease_interpretation'] ?? '').toString();
    final limitations = (p['biological_limitations'] ?? '').toString();
    final discussion = (p['doctor_discussion_points'] ?? '').toString();
    final citation = (p['citation'] ?? '').toString();

    return AppCard(
      variant: CardVariant.standard,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(child: Text(name, style: AppTypography.h3)),
              if (unit.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSecondary,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    unit,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.primaryDark),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
            ),
            child: Text(
              "Reference Interval: $ref",
              style: AppTypography.caption.copyWith(fontWeight: FontWeight.w600, color: AppColors.primaryDark),
            ),
          ),
          if (significance.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(significance, style: AppTypography.bodySmall),
          ],
          if (elevated.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text("When Elevated: $elevated", style: AppTypography.caption),
          ],
          if (decreased.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text("When Decreased: $decreased", style: AppTypography.caption),
          ],
          if (limitations.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              "Biological Limitations: $limitations",
              style: AppTypography.caption.copyWith(color: AppColors.textSecondary),
            ),
          ],
          if (discussion.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              "Doctor Discussion: $discussion",
              style: AppTypography.caption.copyWith(color: AppColors.primaryDark),
            ),
          ],
          if (citation.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              "Citation: $citation",
              style: AppTypography.caption.copyWith(fontStyle: FontStyle.italic, color: AppColors.primary),
            ),
          ],
        ],
      ),
    );
  }
}
