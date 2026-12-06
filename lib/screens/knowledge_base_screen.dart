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
    if (kb != null) {
      setState(() {
        _panels = Map<String, dynamic>.from(kb['panels'] ?? {});
        _parameters = Map<String, dynamic>.from(kb['parameters'] ?? {});
        _isLoading = false;
      });
    } else {
      setState(() {
        _error = "Could not load Medical Knowledge Base from ${ApiService.baseUrl}. The server may be waking up.";
        _isLoading = false;
      });
    }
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
      final desc = (p['clinical_significance'] ?? p['description'] ?? '').toString().toLowerCase();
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
